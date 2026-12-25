import AppKit
import Foundation
import PDFKit
import Vision

public enum StatementPDFError: Error, LocalizedError, Equatable {
  case unreadablePDF
  case noExtractableText

  public var errorDescription: String? {
    switch self {
    case .unreadablePDF:
      return "Could not open the PDF statement. It may be encrypted or damaged."
    case .noExtractableText:
      return "Could not extract readable text from this PDF statement."
    }
  }
}

public struct ExtractedBalanceCandidate: Identifiable, Equatable, Sendable {
  public var id: String
  public var label: String
  public var amountCents: Int64
  public var suggestedKind: AccountKind?
  /// True for combined/total roll-up rows so the UI can uncheck them by default and avoid double-counting.
  public var isAggregateTotal: Bool

  public init(
    id: String = UUID().uuidString,
    label: String,
    amountCents: Int64,
    suggestedKind: AccountKind? = nil,
    isAggregateTotal: Bool = false
  ) {
    self.id = id
    self.label = label
    self.amountCents = amountCents
    self.suggestedKind = suggestedKind
    self.isAggregateTotal = isAggregateTotal
  }
}

public struct StatementPDFPreview: Identifiable, Equatable, Sendable {
  public var id: String { fileSha256 }
  public var sourceFilename: String
  public var fileSha256: String
  public var pageCount: Int
  public var detectedInstitution: String?
  public var detectedAccountKind: AccountKind?
  /// Statement closing/period-end date in `YYYY-MM-DD` format.
  public var statementDate: String
  public var didDetectDate: Bool
  /// Positive for assets; negative for credit card balances owed when detected as `.credit`.
  public var endingBalanceCents: Int64?
  public var beginningBalanceCents: Int64?
  public var depositsCents: Int64?
  public var withdrawalsCents: Int64?
  public var candidates: [ExtractedBalanceCandidate]
  /// Local-only excerpt of the top lines for user verification; never logged.
  public var localPreviewExcerpt: String
}

private struct SpatialToken {
  let text: String
  /// Normalized Vision coordinates: x in 0...1 (left->right), y in 0...1 (top->bottom after flip).
  let minX: CGFloat
  let maxX: CGFloat
  let topY: CGFloat
  let bottomY: CGFloat
  var midY: CGFloat { (topY + bottomY) / 2 }
}

/// Zero-dependency local PDF statement parser built on Apple's `PDFKit` + on-device `Vision` OCR fallback.
/// Extracts point-in-time balance snapshots without sending data off-device or logging contents.
public enum StatementPDFParser {
  public static func isPDF(url: URL, data: Data? = nil) -> Bool {
    if url.pathExtension.lowercased() == "pdf" { return true }
    if let data, data.count >= 5 {
      let prefix = String(decoding: data.prefix(5), as: UTF8.self)
      return prefix == "%PDF-"
    }
    return false
  }

  public static func parse(data: Data, sourceFilename: String) throws -> StatementPDFPreview {
    guard let doc = PDFDocument(data: data), doc.pageCount > 0 else {
      throw StatementPDFError.unreadablePDF
    }

    let pagesToScan = min(doc.pageCount, 16)
    var pageTexts: [String] = []
    var spatialPages: [[SpatialToken]] = []

    for i in 0..<pagesToScan {
      guard let page = doc.page(at: i) else { continue }
      let rawText = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      if !rawText.isEmpty {
        pageTexts.append(rawText)
        spatialPages.append([])
      } else if let tokens = ocrPageTokens(page: page), !tokens.isEmpty {
        let reconstructed = reconstructLines(from: tokens)
        pageTexts.append(reconstructed.joined(separator: "\n"))
        spatialPages.append(tokens)
      }
    }

    let combined = pageTexts.joined(separator: "\n")
    guard !combined.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw StatementPDFError.noExtractableText
    }

    let lines = normalizeLines(combined)
    let sha = CSVParser.sha256Hex(of: data)
    let institution = detectInstitution(text: combined, filename: sourceFilename)
    let accountKind = detectAccountKind(text: combined, filename: sourceFilename, institution: institution)
    let (statementDate, didDetectDate) = detectStatementDate(lines: lines, filename: sourceFilename)

    // Gather structured candidates page-by-page (handles concatenated multi-account PDFs like SoFi!).
    var candidates: [ExtractedBalanceCandidate] = []
    var seenCandidateKeys = Set<String>()

    func addCandidate(label: String, cents: Int64, kind: AccountKind?, isTotal: Bool) {
      let clean = label.trimmingCharacters(in: CharacterSet(charactersIn: " :-•|\t"))
      guard !clean.isEmpty else { return }
      let key = "\(clean.lowercased())|\(cents)"
      guard !seenCandidateKeys.contains(key) else { return }
      // Also collapse duplicate exact (kind, cents) from repeated Transaction Details header on same account.
      if let kind, candidates.contains(where: { $0.suggestedKind == kind && $0.amountCents == cents && !$0.isAggregateTotal && !isTotal }) {
        return
      }
      seenCandidateKeys.insert(key)
      candidates.append(ExtractedBalanceCandidate(
        id: key,
        label: clean,
        amountCents: cents,
        suggestedKind: kind,
        isAggregateTotal: isTotal
      ))
    }

    for (idx, pText) in pageTexts.enumerated() {
      let pLines = normalizeLines(pText)
      let pLower = pText.lowercased()

      // Skip boilerplate disclosure pages that contain no account balance summary.
      if idx > 0 && pLower.hasPrefix("important information") && !pLower.contains("current balance") && !pLower.contains("ending balance") {
        continue
      }

      let tokens = spatialPages[idx]
      if !tokens.isEmpty {
        for cand in extractSpatialCandidates(tokens: tokens, pageLines: pLines, defaultKind: accountKind) {
          addCandidate(label: cand.label, cents: cand.amountCents, kind: cand.suggestedKind, isTotal: cand.isAggregateTotal)
        }
      }

      for cand in extractBalanceCandidates(lines: pLines, accountKind: accountKind, primaryEnding: nil) {
        addCandidate(label: cand.label, cents: cand.amountCents, kind: cand.suggestedKind, isTotal: cand.isAggregateTotal)
      }
    }

    let endingRaw = extractLabeledAmount(
      in: lines,
      labels: [
        "current balance",
        "ending balance",
        "ending account value",
        "ending value",
        "total account value",
        "new balance",
        "statement balance",
        "closing balance",
        "ending net asset value",
        "total ending balance",
        "total balance",
      ]
    )

    let beginningRaw = extractLabeledAmount(
      in: lines,
      labels: [
        "beginning balance",
        "beginning account value",
        "beginning value",
        "previous balance",
        "opening balance",
        "starting balance",
        "total beginning balance",
      ]
    )

    let depositsRaw = extractLabeledAmount(
      in: lines,
      labels: [
        "total deposits",
        "deposits and other additions",
        "deposits and additions",
        "deposits / credits",
        "deposits",
        "payments and credits",
        "total additions",
        "total credits",
      ]
    )

    let withdrawalsRaw = extractLabeledAmount(
      in: lines,
      labels: [
        "total withdrawals",
        "withdrawals and other subtractions",
        "withdrawals and subtractions",
        "withdrawals / debits",
        "withdrawals",
        "purchases and adjustments",
        "total subtractions",
        "total debits",
      ]
    )

    let endingNormalized: Int64? = endingRaw.map { cents in
      if accountKind == .credit && cents > 0 { return -cents }
      return cents
    }
    let beginningNormalized: Int64? = beginningRaw.map { cents in
      if accountKind == .credit && cents > 0 { return -cents }
      return cents
    }

    if candidates.isEmpty, let endingNormalized {
      let label = accountKind == .credit ? "Statement / New Balance" : "Ending Balance"
      addCandidate(label: label, cents: endingNormalized, kind: accountKind, isTotal: false)
    }

    let excerpt = lines.prefix(24).joined(separator: "\n")

    return StatementPDFPreview(
      sourceFilename: sourceFilename,
      fileSha256: sha,
      pageCount: doc.pageCount,
      detectedInstitution: institution,
      detectedAccountKind: accountKind,
      statementDate: statementDate,
      didDetectDate: didDetectDate,
      endingBalanceCents: candidates.first(where: { !$0.isAggregateTotal })?.amountCents ?? endingNormalized,
      beginningBalanceCents: beginningNormalized,
      depositsCents: depositsRaw.map { abs($0) },
      withdrawalsCents: withdrawalsRaw.map { -abs($0) },
      candidates: Array(candidates.prefix(10)),
      localPreviewExcerpt: excerpt
    )
  }

  // MARK: - On-device Vision OCR Fallback (zero deps, strictly offline)

  private static func ocrPageTokens(page: PDFPage) -> [SpatialToken]? {
    let cgImage: CGImage? = autoreleasepool {
      let bounds = page.bounds(for: .mediaBox)
      guard bounds.width > 0 && bounds.height > 0 else { return nil }
      let maxDim: CGFloat = 2200.0
      let scale: CGFloat = min(3.0, maxDim / max(bounds.width, bounds.height))
      let width = max(1, Int((bounds.width * scale).rounded()))
      let height = max(1, Int((bounds.height * scale).rounded()))

      guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let ctx = CGContext(
              data: nil,
              width: width,
              height: height,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
        return nil
      }

      // Solid white background so transparent PDFs stay crisp for OCR.
      ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
      ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
      ctx.scaleBy(x: scale, y: scale)
      ctx.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
      page.draw(with: .mediaBox, to: ctx)
      return ctx.makeImage()
    }

    guard let cgImage else { return nil }

    let request = VNRecognizeTextRequest()
    // `.fast` avoids the macOS `VNCRImageReaderDetector` stall in compiled binaries and runs ~5x faster.
    request.recognitionLevel = .fast
    request.usesLanguageCorrection = false

    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
    do {
      try handler.perform([request])
    } catch {
      return nil
    }

    guard let obs = request.results, !obs.isEmpty else { return nil }
    var tokens: [SpatialToken] = []
    tokens.reserveCapacity(obs.count)
    for item in obs {
      guard let top = item.topCandidates(1).first else { continue }
      let box = item.boundingBox
      tokens.append(SpatialToken(
        text: top.string.trimmingCharacters(in: .whitespacesAndNewlines),
        minX: box.minX,
        maxX: box.maxX,
        topY: 1.0 - box.maxY,
        bottomY: 1.0 - box.minY
      ))
    }
    return tokens.isEmpty ? nil : tokens
  }

  private static func reconstructLines(from tokens: [SpatialToken]) -> [String] {
    let sorted = tokens.sorted { a, b in
      if abs(a.midY - b.midY) > 0.012 {
        return a.midY < b.midY
      }
      return a.minX < b.minX
    }

    var rows: [[SpatialToken]] = []
    for tok in sorted {
      if var lastRow = rows.last, let ref = lastRow.first, abs(tok.midY - ref.midY) <= 0.012 {
        lastRow.append(tok)
        rows[rows.count - 1] = lastRow
      } else {
        rows.append([tok])
      }
    }

    return rows.map { row in
      row.sorted { $0.minX < $1.minX }.map(\.text).joined(separator: "  ")
    }
  }

  /// Uses exact OCR bounding boxes to read multi-column summary cards like SoFi's:
  /// `Checking Account - 9855` -> `Current Balance` -> `$9,496.02` directly beneath it.
  private static func extractSpatialCandidates(
    tokens: [SpatialToken],
    pageLines: [String],
    defaultKind: AccountKind?
  ) -> [ExtractedBalanceCandidate] {
    let balanceLabels = ["current balance", "ending balance", "new balance", "statement balance", "ending account value", "closing balance"]

    // Find section header (e.g., "Checking Account - 9855", "Savings Account - 3966") on the page.
    var headerTokens: [(label: String, kind: AccountKind, midY: CGFloat)] = []
    for tok in tokens {
      let lower = tok.text.lowercased()
      guard tok.text.count <= 48 else { continue }
      guard extractCurrencyAmount(from: tok.text) == nil else { continue }
      if let kind = inferAccountKind(from: lower),
         !lower.contains("statement period"),
         !lower.contains("member"),
         !lower.contains("sofi checking and savings"),
         !lower.contains("transaction") {
        let cleaned = tok.text
          .replacingOccurrences(of: #"\s+account\s+summary"#, with: "", options: [.regularExpression, .caseInsensitive])
          .replacingOccurrences(of: #"\s+summary"#, with: "", options: [.regularExpression, .caseInsensitive])
          .trimmingCharacters(in: .whitespacesAndNewlines)
        headerTokens.append((cleaned, kind, tok.midY))
      }
    }
    headerTokens.sort { $0.midY < $1.midY }

    var results: [ExtractedBalanceCandidate] = []
    for tok in tokens {
      let lower = tok.text.lowercased()
      guard balanceLabels.contains(where: { lower == $0 || lower.hasPrefix($0) }) else { continue }
      if lower.contains("beginning") || lower.contains("previous") { continue }

      // Look for the nearest currency token directly BELOW this label (same column X) or immediately to the RIGHT.
      let belowMatch = tokens
        .filter { cand in
          cand.midY > tok.midY + 0.005
            && cand.midY < tok.midY + 0.085
            && cand.minX >= tok.minX - 0.05
            && cand.minX <= tok.maxX + 0.08
            && extractCurrencyAmount(from: cand.text) != nil
        }
        .sorted { $0.midY < $1.midY }
        .first

      let rightMatch = tokens
        .filter { cand in
          abs(cand.midY - tok.midY) <= 0.015
            && cand.minX > tok.minX
            && extractCurrencyAmount(from: cand.text) != nil
        }
        .sorted { $0.minX < $1.minX }
        .first

      let amountToken = belowMatch ?? rightMatch
      guard let amountToken, let rawCents = extractCurrencyAmount(from: amountToken.text) else { continue }

      // Pick the closest preceding section header on this page.
      let header = headerTokens.last { $0.midY <= tok.midY + 0.005 }
      let isAggregate = lower.contains("total ") || lower.contains("combined")
      let resolvedKind = header?.kind ?? inferAccountKind(from: lower) ?? defaultKind
      let normalized = (resolvedKind == .credit && rawCents > 0) ? -rawCents : rawCents
      let label = isAggregate ? "Total Ending Balance" : (header?.label ?? (resolvedKind.map { "\($0.label) Ending Balance" } ?? "Ending Balance"))

      results.append(ExtractedBalanceCandidate(
        id: "spatial|\(label.lowercased())|\(normalized)",
        label: label,
        amountCents: normalized,
        suggestedKind: resolvedKind,
        isAggregateTotal: isAggregate
      ))
    }

    return results
  }

  // MARK: - Text Helpers

  private static func normalizeLines(_ raw: String) -> [String] {
    raw
      .replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
      .replacingOccurrences(of: "\u{00A0}", with: " ")
      .replacingOccurrences(of: "\u{2212}", with: "-")
      .replacingOccurrences(of: "\u{2013}", with: "-")
      .replacingOccurrences(of: "\u{2014}", with: "-")
      .components(separatedBy: "\n")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  private static func inferAccountKind(from text: String) -> AccountKind? {
    let l = text.lowercased()
    if l.contains("credit card") || l.contains("visa") || l.contains("mastercard") || l.contains("new balance") {
      return .credit
    }
    if l.contains("savings") || l.contains("vault") {
      return .savings
    }
    if l.contains("checking") {
      return .checking
    }
    if l.contains("brokerage") || l.contains("investment") || l.contains("ira") || l.contains("401(k)") {
      return .investment
    }
    return nil
  }

  private static func detectInstitution(text: String, filename: String) -> String? {
    let known: [(keyword: String, label: String)] = [
      ("sofi", "SoFi"),
      ("alliant", "Alliant"),
      ("fidelity", "Fidelity"),
      ("vanguard", "Vanguard"),
      ("charles schwab", "Schwab"),
      ("schwab", "Schwab"),
      ("bank of america", "Bank of America"),
      ("wells fargo", "Wells Fargo"),
      ("capital one", "Capital One"),
      ("american express", "Amex"),
      ("amex", "Amex"),
      ("citibank", "Citi"),
      ("discover", "Discover"),
      ("chase", "Chase"),
      ("ally bank", "Ally"),
      ("marcus", "Marcus"),
      ("wealthfront", "Wealthfront"),
      ("betterment", "Betterment"),
    ]

    // 1. Filename match wins first (avoids false hits from merchant/payee names like "Alliant CU Visa" inside SoFi transactions).
    let lowerFilename = filename.lowercased()
    for entry in known where lowerFilename.contains(entry.keyword) {
      return entry.label
    }

    // 2. Check the statement header (before "Transaction Details") so transaction rows never hijack the bank name.
    let lowerFull = text.lowercased()
    let headerText: Substring
    if let txStart = lowerFull.range(of: "transaction details") {
      headerText = lowerFull[..<txStart.lowerBound]
    } else {
      headerText = lowerFull.prefix(900)
    }

    // Pick the bank that appears earliest in the header (or with the most occurrences in the header).
    var best: (label: String, rangeStart: String.Index)?
    for entry in known {
      if let r = headerText.range(of: entry.keyword) {
        if let current = best {
          if r.lowerBound < current.rangeStart {
            best = (entry.label, r.lowerBound)
          }
        } else {
          best = (entry.label, r.lowerBound)
        }
      }
    }
    if let best { return best.label }

    // 3. Wider fallback only if header had nothing.
    let fallback = lowerFull.prefix(2400)
    for entry in known where fallback.contains(entry.keyword) {
      return entry.label
    }
    return nil
  }

  private static func detectAccountKind(text: String, filename: String, institution: String?) -> AccountKind? {
    let hay = "\(filename)\n\(text.prefix(2400))".lowercased()
    if hay.contains("credit card")
      || hay.contains("new balance")
      || hay.contains("minimum payment")
      || hay.contains("payment due date")
      || hay.contains("credit limit")
      || filename.lowercased().contains("cc") {
      return .credit
    }
    if hay.contains("brokerage")
      || hay.contains("investment account")
      || hay.contains("portfolio value")
      || hay.contains("individual - tod")
      || hay.contains("roth ira")
      || hay.contains("traditional ira")
      || hay.contains("401(k)")
      || institution == "Fidelity"
      || institution == "Vanguard"
      || institution == "Schwab" {
      return .investment
    }
    if hay.contains("savings account") || filename.lowercased().contains("savings") {
      return .savings
    }
    if hay.contains("checking account") || filename.lowercased().contains("checking") {
      return .checking
    }
    return nil
  }

  private static func detectStatementDate(lines: [String], filename: String) -> (String, Bool) {
    let full = lines.prefix(120).joined(separator: "\n")

    // 1. Explicit date range: `MM/DD/YYYY - MM/DD/YYYY` or `Nov 1, 2026 - Nov 30, 2026` (tolerates tight OCR spacing like `Nov30,2026`)
    let rangePatterns = [
      #"(?:\d{1,2}/\d{1,2}/\d{2,4})\s*(?:-|to|through)\s*(\d{1,2}/\d{1,2}/\d{2,4})"#,
      #"(?:[A-Za-z]{3,9}\.?\s*\d{1,2},?\s*\d{4})\s*(?:-|to|through)\s*([A-Za-z]{3,9}\.?\s*\d{1,2},?\s*\d{4})"#,
    ]
    for pattern in rangePatterns {
      if let raw = firstCapture(pattern: pattern, in: full),
         let iso = parseFlexibleDate(raw) {
        return (iso, true)
      }
    }

    // 2. Explicit closing/statement/as-of date labels (take the LATEST match so `as of Nov 30, 2026` beats `as of Nov 1, 2026`).
    let labelPatterns = [
      #"(?:statement\s*closing\s*date|closing\s*date|statement\s*date|as\s*of\s*date|balance\s*as\s*of|as\s*of|ending\s*date)\s*:?\s*([A-Za-z]{3,9}\.?\s*\d{1,2},?\s*\d{4}|\d{1,2}/\d{1,2}/\d{2,4}|\d{4}-\d{2}-\d{2})"#,
    ]
    var labelDates: [String] = []
    for pattern in labelPatterns {
      guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
      let range = NSRange(full.startIndex..., in: full)
      for match in regex.matches(in: full, range: range) where match.numberOfRanges >= 2 {
        if let r = Range(match.range(at: 1), in: full),
           let iso = parseFlexibleDate(String(full[r])) {
          labelDates.append(iso)
        }
      }
    }
    if let latestLabelDate = labelDates.max() {
      return (latestLabelDate, true)
    }

    // 3. Filename date hints
    if let raw = firstCapture(pattern: #"(\d{4}-\d{2}-\d{2})"#, in: filename),
       let iso = DateHelpers.parseBankDate(raw, preferredFormat: "yyyy-MM-dd") {
      return (iso, true)
    }
    if let raw = firstCapture(pattern: #"(\d{4}\d{2}\d{2})"#, in: filename),
       let iso = DateHelpers.parseBankDate(raw, preferredFormat: "yyyyMMdd") {
      return (iso, true)
    }

    // 4. First standalone date in header lines
    for line in lines.prefix(25) {
      if let raw = firstCapture(pattern: #"([A-Za-z]{3,9}\s+\d{1,2},\s+\d{4}|\d{1,2}/\d{1,2}/\d{4})"#, in: line),
         let iso = parseFlexibleDate(raw) {
        return (iso, true)
      }
    }

    return (DateHelpers.todayISO(), false)
  }

  private static func parseFlexibleDate(_ raw: String) -> String? {
    // Normalize tight OCR spacing: `Nov30,2026` -> `Nov 30, 2026`, `Nov 30,2026` -> `Nov 30, 2026`.
    var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    cleaned = cleaned.replacingOccurrences(of: #"([A-Za-z])(\d)"#, with: "$1 $2", options: .regularExpression)
    cleaned = cleaned.replacingOccurrences(of: #",(\d)"#, with: ", $1", options: .regularExpression)
    cleaned = cleaned.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    if let d = DateHelpers.parseBankDate(cleaned, preferredFormat: nil) {
      return d
    }
    let extra = ["MMM d yyyy", "MMMM d yyyy", "M/d/yy", "MM/d/yy", "M/dd/yy"]
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.isLenient = false
    for fmt in extra {
      f.dateFormat = fmt
      if let date = f.date(from: cleaned) {
        let year = DateHelpers.utcCalendar.component(.year, from: date)
        if year >= 1990 && year <= 2100 {
          return DateHelpers.formatISO(date)
        }
      }
    }
    return nil
  }

  private static func extractLabeledAmount(in lines: [String], labels: [String]) -> Int64? {
    for label in labels {
      for (idx, line) in lines.enumerated() {
        let lower = line.lowercased()
        guard lower.contains(label) else { continue }

        if let labelRange = lower.range(of: label) {
          let tail = String(line[labelRange.upperBound...])
          // If multi-column summary labels appear on the same line (e.g. `Current Balance  Monthly Interest`), prefer FIRST amount.
          let preferFirst = lower.contains("interest") || lower.contains("yield") || lower.contains("apy")
          if let cents = extractCurrencyAmount(from: tail, preferFirst: preferFirst) {
            return cents
          }
        }

        if idx + 1 < lines.count {
          let nextLine = lines[idx + 1]
          let preferFirst = lower.contains("interest") || lower.contains("yield") || lower.contains("apy")
          if nextLine.count <= 48, let cents = extractCurrencyAmount(from: nextLine, preferFirst: preferFirst) {
            return cents
          }
        }
      }
    }
    return nil
  }

  private static func extractCurrencyAmount(from text: String, preferFirst: Bool = false) -> Int64? {
    let pattern = #"(?:\(\$?\s*[\d,]+(?:\.\d{2})?\)|[-+]?\$?\s*[\d,]+\.\d{2}|[-+]?\$\s*[\d,]+)"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
    let range = NSRange(text.startIndex..., in: text)
    let matches = regex.matches(in: text, range: range)
    let ordered = preferFirst ? matches : matches.reversed()
    for match in ordered {
      guard let r = Range(match.range, in: text) else { continue }
      let raw = String(text[r]).trimmingCharacters(in: .whitespaces)
      if let cents = MoneyFormatter.parseCents(raw) {
        return cents
      }
    }
    return nil
  }

  private static func extractBalanceCandidates(
    lines: [String],
    accountKind: AccountKind?,
    primaryEnding: Int64?
  ) -> [ExtractedBalanceCandidate] {
    var results: [ExtractedBalanceCandidate] = []
    var seenKeys = Set<String>()

    func appendCandidate(label: String, cents: Int64, kind: AccountKind?, isTotal: Bool) {
      let clean = label.trimmingCharacters(in: CharacterSet(charactersIn: " :-•|\t"))
      guard !clean.isEmpty else { return }
      let key = "\(clean.lowercased())|\(cents)"
      guard !seenKeys.contains(key) else { return }
      seenKeys.insert(key)
      results.append(ExtractedBalanceCandidate(
        id: key,
        label: clean,
        amountCents: cents,
        suggestedKind: kind,
        isAggregateTotal: isTotal
      ))
    }

    // Pass 1: Section-based ending / current balances
    var activeSectionLabel: String?
    var activeSectionKind: AccountKind?
    let endingMarkers = ["current balance", "ending balance", "new balance", "statement balance", "ending account value", "closing balance"]
    let sectionIgnore = ["beginning", "previous", "opening", "starting", "minimum payment", "average", "interest", "apy", "ytd"]

    for (idx, line) in lines.enumerated() {
      let lower = line.lowercased()
      let hasCurrency = extractCurrencyAmount(from: line) != nil
      if !hasCurrency && line.count <= 56 {
        if let kind = inferAccountKind(from: lower),
           !lower.contains("statement period"),
           !lower.contains("sofi checking and savings"),
           !lower.contains("page ") {
          activeSectionKind = kind
          activeSectionLabel = line
            .replacingOccurrences(of: #"\s+account\s+summary"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+summary"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
          continue
        }
      }

      guard let marker = endingMarkers.first(where: { lower.contains($0) }) else { continue }
      guard !sectionIgnore.contains(where: { lower.contains($0) && !lower.contains("current balance") }) else { continue }
      let preferFirst = lower.contains("interest") || lower.contains("yield") || lower.contains("apy")

      let foundCents: Int64?
      if let labelRange = lower.range(of: marker),
         let c = extractCurrencyAmount(from: String(line[labelRange.upperBound...]), preferFirst: preferFirst) {
        foundCents = c
      } else if idx + 1 < lines.count, lines[idx + 1].count <= 48 {
        foundCents = extractCurrencyAmount(from: lines[idx + 1], preferFirst: preferFirst)
      } else {
        foundCents = nil
      }

      guard let rawCents = foundCents else { continue }
      let isAggregate = lower.contains("total ") || lower.contains("combined") || lower.contains("all accounts")
      let resolvedKind = inferAccountKind(from: lower) ?? (isAggregate ? nil : activeSectionKind) ?? accountKind
      let normalized = (resolvedKind == .credit && rawCents > 0) ? -rawCents : rawCents

      let label: String
      if isAggregate {
        label = "Total Ending Balance"
      } else if let sec = activeSectionLabel, !sec.isEmpty {
        label = sec
      } else {
        label = resolvedKind.map { "\($0.label) Ending Balance" } ?? "Ending Balance"
      }
      appendCandidate(label: label, cents: normalized, kind: resolvedKind, isTotal: isAggregate)
    }

    // Pass 2: Inline summary-table rows
    let rowSkip = ["beginning", "previous", "opening", "starting", "minimum payment", "interest", "apy", "ytd", "deposit", "withdrawal", "fee", "dividend", "average", "to savings", "from checking"]
    for line in lines.prefix(160) {
      let lower = line.lowercased()
      guard line.count <= 96 else { continue }
      guard !rowSkip.contains(where: { lower.contains($0) }) else { continue }
      guard !endingMarkers.contains(where: { lower.contains($0) }) else { continue }
      guard let kind = inferAccountKind(from: lower) else { continue }
      guard let rawCents = extractCurrencyAmount(from: line) else { continue }

      let isAggregate = lower.contains("total ") || lower.contains("combined") || lower.contains("all accounts")
      let normalized = (kind == .credit && rawCents > 0) ? -rawCents : rawCents
      let cleanedLabel = line
        .replacingOccurrences(of: #"\(\$?\s*[\d,]+(?:\.\d{2})?\)|[-+]?\$?\s*[\d,]+\.\d{2}|[-+]?\$\s*[\d,]+"#, with: "", options: .regularExpression)
        .trimmingCharacters(in: CharacterSet(charactersIn: " :-•|\t"))
      guard !cleanedLabel.isEmpty, cleanedLabel.count <= 48 else { continue }

      let alreadyHasExact = results.contains { $0.suggestedKind == kind && $0.amountCents == normalized }
      if !alreadyHasExact {
        appendCandidate(label: cleanedLabel, cents: normalized, kind: kind, isTotal: isAggregate)
      }
    }

    if results.isEmpty, let primaryEnding {
      let label = accountKind == .credit ? "Statement / New Balance" : "Ending Balance"
      appendCandidate(label: label, cents: primaryEnding, kind: accountKind, isTotal: false)
    }

    return Array(results.prefix(8))
  }

  private static func firstCapture(pattern: String, in text: String) -> String? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
      return nil
    }
    let range = NSRange(text.startIndex..., in: text)
    guard let match = regex.firstMatch(in: text, range: range),
          match.numberOfRanges >= 2,
          let r = Range(match.range(at: 1), in: text) else {
      return nil
    }
    return String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
