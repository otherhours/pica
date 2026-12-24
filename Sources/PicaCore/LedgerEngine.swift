import CryptoKit
import Foundation

public enum LedgerEngine {
  // MARK: - Description normalization & merchant cleanup

  /// Normalizes bank text for stable deduplication keys.
  public static func normalizeForDedupe(_ raw: String) -> String {
    raw
      .lowercased()
      .components(separatedBy: CharacterSet.whitespacesAndNewlines)
      .filter { !$0.isEmpty }
      .joined(separator: " ")
  }

  /// Strips noisy bank prefixes (`POS DEBIT`, `TST*`, store numbers, dates) into a readable merchant name.
  public static func cleanMerchantName(_ raw: String) -> String {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.isEmpty { return "Unknown" }

    let prefixes = [
      #"^(pos\s+debit|debit\s+card\s+purchase|checkcard|purchase\s+authorized\s+on\s+\d{2}/\d{2})\s+"#,
      #"^(ach\s+(debit|credit|withdrawal|deposit)|recurring\s+card\s+purchase)\s+"#,
      #"^(sq\s*\*|tst\s*\*|py\s*\*|pp\s*\*|sp\s*\*|dd\s*\*|aplpay\s+)"#,
    ]
    for pattern in prefixes {
      if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
        s = regex.stringByReplacingMatches(
          in: s,
          range: NSRange(s.startIndex..., in: s),
          withTemplate: ""
        )
      }
    }

    // Strip trailing card numbers, store numbers, and noisy suffixes
    let trailingPatterns = [
      #"\s+#\d{2,}.*$"#,
      #"\s+\*+\d+.*$"#,
      #"\s+x{2,}\d+.*$"#,
      #"\s+\d{3}-\d{3}-\d{4}.*$"#,
      #"\s+\b[A-Z]{2}\s*$"#,
    ]
    for pattern in trailingPatterns {
      if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
        let updated = regex.stringByReplacingMatches(
          in: s,
          range: NSRange(s.startIndex..., in: s),
          withTemplate: ""
        )
        if !updated.trimmingCharacters(in: .whitespaces).isEmpty {
          s = updated
        }
      }
    }

    s = s.components(separatedBy: CharacterSet.whitespacesAndNewlines)
      .filter { !$0.isEmpty }
      .joined(separator: " ")

    // Convert ALL CAPS bank strings to friendlier Title Case while preserving short acronyms
    if s == s.uppercased() && s.count > 4 {
      s = s.split(separator: " ").map { token -> String in
        let str = String(token)
        if str.count <= 2 { return str }
        return str.prefix(1).uppercased() + str.dropFirst().lowercased()
      }.joined(separator: " ")
    }

    return s.isEmpty ? raw : s
  }

  // MARK: - Deduplication

  /// Keys by `(account | date | cents | normalizedDesc | occurrenceIndexInBatch)` so two identical
  /// same-day charges stay distinct inside one export, while overlapping re-imports collapse cleanly.
  public static func dedupeKey(
    accountId: String,
    postedDate: String,
    amountCents: Int64,
    rawDescription: String,
    occurrenceIndex: Int
  ) -> String {
    let payload = [
      accountId,
      postedDate,
      String(amountCents),
      normalizeForDedupe(rawDescription),
      String(occurrenceIndex),
    ].joined(separator: "|")
    let digest = SHA256.hash(data: Data(payload.utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
  }

  // MARK: - Preview & Import

  public static func previewCSV(
    data: Data,
    sourceFilename: String,
    accountKind: AccountKind,
    existingProfiles: [BankProfile],
    skipRows: Int = 0
  ) throws -> ImportPreviewResult {
    let sha = CSVParser.sha256Hex(of: data)
    let parsed = try CSVParser.parse(data: data, skipRows: skipRows)
    let fp = parsed.headerFingerprint
    let matched = existingProfiles.first { $0.headerFingerprint == fp }
    let suggested = matched ?? CSVParser.suggestProfile(
      headers: parsed.headers,
      sampleRows: Array(parsed.rows.prefix(15)),
      accountKind: accountKind,
      suggestedName: sourceFilename.replacingOccurrences(of: ".csv", with: "", options: .caseInsensitive)
    )
    return ImportPreviewResult(
      sourceFilename: sourceFilename,
      fileSha256: sha,
      headers: parsed.headers,
      sampleRows: Array(parsed.rows.prefix(6)),
      totalRowCount: parsed.rows.count,
      headerFingerprint: fp,
      matchedProfile: matched,
      suggestedProfile: suggested
    )
  }

  public static func importCSV(
    data: Data,
    sourceFilename: String,
    account: Account,
    profile: BankProfile,
    store: SQLiteStore
  ) throws -> ImportOutcome {
    let fileSha = CSVParser.sha256Hex(of: data)
    if let existingBatch = try store.hasImportedBatch(accountId: account.id, fileSha256: fileSha) {
      return ImportOutcome(
        batch: existingBatch,
        alreadyImportedFile: true,
        insertedCount: 0,
        duplicateCount: existingBatch.rowCount,
        skippedCount: existingBatch.skippedCount
      )
    }

    let parsed = try CSVParser.parse(data: data, skipRows: profile.skipRows)
    let headerIndex: [String: Int] = Dictionary(
      parsed.headers.enumerated().map { ($0.element, $0.offset) },
      uniquingKeysWith: { first, _ in first }
    )

    guard let dateIdx = headerIndex[profile.dateColumn] else {
      throw CSVError.invalidColumnMapping("Date column '\(profile.dateColumn)' not found.")
    }
    guard let descIdx = headerIndex[profile.descriptionColumn] else {
      throw CSVError.invalidColumnMapping("Description column '\(profile.descriptionColumn)' not found.")
    }

    let amountIdx = profile.amountColumn.flatMap { headerIndex[$0] }
    let debitIdx = profile.debitColumn.flatMap { headerIndex[$0] }
    let creditIdx = profile.creditColumn.flatMap { headerIndex[$0] }
    guard amountIdx != nil || (debitIdx != nil && creditIdx != nil) else {
      throw CSVError.invalidColumnMapping("Choose either an Amount column or both Debit and Credit columns.")
    }

    let existingKeys = try store.existingDedupeKeys()
    let rules = try store.fetchRules()
    let categories = try store.fetchCategories()
    let batchId = UUID().uuidString

    var occurrenceCounter: [String: Int] = [:]
    var prepared: [Transaction] = []
    var skipped = 0
    var duplicateCount = 0

    for row in parsed.rows {
      func cell(_ idx: Int?) -> String {
        guard let idx, idx >= 0, idx < row.count else { return "" }
        return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
      }

      guard let postedDate = DateHelpers.parseBankDate(cell(dateIdx), preferredFormat: profile.dateFormat) else {
        skipped += 1
        continue
      }

      let rawDesc = cell(descIdx)
      if rawDesc.isEmpty {
        skipped += 1
        continue
      }

      guard let normalizedCents = resolveAmountCents(
        row: row,
        amountIdx: amountIdx,
        debitIdx: debitIdx,
        creditIdx: creditIdx,
        signConvention: profile.signConvention
      ) else {
        skipped += 1
        continue
      }

      if normalizedCents == 0 {
        skipped += 1
        continue
      }

      let baseSig = "\(account.id)|\(postedDate)|\(normalizedCents)|\(normalizeForDedupe(rawDesc))"
      let occ = occurrenceCounter[baseSig, default: 0]
      occurrenceCounter[baseSig] = occ + 1

      let key = dedupeKey(
        accountId: account.id,
        postedDate: postedDate,
        amountCents: normalizedCents,
        rawDescription: rawDesc,
        occurrenceIndex: occ
      )

      if existingKeys.contains(key) {
        duplicateCount += 1
        continue
      }

      var tx = Transaction(
        accountId: account.id,
        importBatchId: batchId,
        postedDate: postedDate,
        amountCents: normalizedCents,
        rawDescription: rawDesc,
        cleanMerchant: cleanMerchantName(rawDesc),
        categoryId: nil,
        kind: normalizedCents < 0 ? .expense : .income,
        dedupeKey: key
      )

      // Apply user rules (first match wins per field), else fall back softly to built-in offline keywords?
      // Actually: apply only user rules first, and if no category matched, keep nil for fast triage OR
      // optionally match bank category hint column if it exactly matches a category name.
      tx = applyRules(to: tx, rules: rules)

      if tx.categoryId == nil, let hintCol = profile.categoryHintColumn, let hintIdx = headerIndex[hintCol] {
        let hint = cell(hintIdx).lowercased()
        if !hint.isEmpty {
          if let matchedCat = categories.first(where: { $0.name.lowercased() == hint }) {
            tx.categoryId = matchedCat.id
          }
        }
      }

      prepared.append(tx)
    }

    let batch = ImportBatch(
      id: batchId,
      accountId: account.id,
      sourceFilename: sourceFilename,
      fileSha256: fileSha,
      rowCount: parsed.rows.count,
      duplicateCount: duplicateCount,
      skippedCount: skipped
    )

    let inserted = try store.commitImportBatch(batch, transactions: prepared)
    return ImportOutcome(
      batch: batch,
      alreadyImportedFile: false,
      insertedCount: inserted,
      duplicateCount: duplicateCount,
      skippedCount: skipped
    )
  }

  private static func resolveAmountCents(
    row: [String],
    amountIdx: Int?,
    debitIdx: Int?,
    creditIdx: Int?,
    signConvention: SignConvention
  ) -> Int64? {
    func cell(_ idx: Int) -> String {
      idx < row.count ? row[idx].trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    if let dIdx = debitIdx, let cIdx = creditIdx {
      let debitRaw = cell(dIdx)
      let creditRaw = cell(cIdx)
      let debit = debitRaw.isEmpty ? nil : MoneyFormatter.parseCents(debitRaw)
      let credit = creditRaw.isEmpty ? nil : MoneyFormatter.parseCents(creditRaw)
      if debit == nil && credit == nil { return nil }
      // Outflows are always stored negative, inflows positive regardless of whether bank puts minus on Debit.
      let outflowMag = abs(debit ?? 0)
      let inflowMag = abs(credit ?? 0)
      if inflowMag > 0 && outflowMag == 0 { return inflowMag }
      if outflowMag > 0 && inflowMag == 0 { return -outflowMag }
      return inflowMag - outflowMag
    }

    guard let aIdx = amountIdx, let rawCents = MoneyFormatter.parseCents(cell(aIdx)) else {
      return nil
    }
    switch signConvention {
    case .positiveIsInflow:
      return rawCents
    case .positiveIsOutflow:
      return -rawCents
    }
  }

  // MARK: - Rule Engine

  public static func applyRules(to transaction: Transaction, rules: [Rule]) -> Transaction {
    var tx = transaction
    let sorted = rules.sorted {
      if $0.priority != $1.priority { return $0.priority < $1.priority }
      return $0.pattern.lowercased() < $1.pattern.lowercased()
    }

    var merchantLocked = false
    var categoryLocked = false
    var kindLocked = false

    for rule in sorted {
      if let acct = rule.accountFilter, !acct.isEmpty, acct != tx.accountId {
        continue
      }
      if let sign = rule.amountSignFilter {
        if sign == .outflow && tx.amountCents >= 0 { continue }
        if sign == .inflow && tx.amountCents <= 0 { continue }
      }
      guard matches(rule: rule, rawDescription: tx.rawDescription, cleanMerchant: tx.cleanMerchant) else {
        continue
      }

      if !merchantLocked, let m = rule.setMerchant, !m.isEmpty {
        tx.cleanMerchant = m
        merchantLocked = true
      }
      if !categoryLocked, let c = rule.setCategoryId, !c.isEmpty {
        tx.categoryId = c
        categoryLocked = true
      }
      if !kindLocked, let k = rule.setKind {
        tx.kind = k
        kindLocked = true
      }
      if merchantLocked && categoryLocked && kindLocked {
        break
      }
    }
    return tx
  }

  private static func matches(rule: Rule, rawDescription: String, cleanMerchant: String) -> Bool {
    let pattern = rule.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
    if pattern.isEmpty { return false }

    switch rule.matchType {
    case .contains:
      return rawDescription.localizedCaseInsensitiveContains(pattern)
        || cleanMerchant.localizedCaseInsensitiveContains(pattern)
    case .startsWith:
      let p = pattern.lowercased()
      return rawDescription.lowercased().hasPrefix(p)
        || cleanMerchant.lowercased().hasPrefix(p)
    case .regex:
      guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
        return false
      }
      let range = NSRange(rawDescription.startIndex..., in: rawDescription)
      return regex.firstMatch(in: rawDescription, range: range) != nil
    }
  }

  /// Re-runs all current rules against unreviewed transactions (or all non-transfer transactions if forced).
  public static func reapplyRules(
    transactions: [Transaction],
    rules: [Rule],
    includeReviewed: Bool = false
  ) -> [Transaction] {
    var updated: [Transaction] = []
    for tx in transactions {
      if tx.transferPairId != nil || tx.kind == .transfer { continue }
      if tx.isReviewed && !includeReviewed { continue }
      var candidate = tx
      candidate.cleanMerchant = cleanMerchantName(tx.rawDescription)
      candidate = applyRules(to: candidate, rules: rules)
      if candidate != tx {
        updated.append(candidate)
      }
    }
    return updated
  }

  // MARK: - Transfer Pair Detection

  public static func detectTransferCandidates(
    transactions: [Transaction],
    maxDaysApart: Int = 3
  ) -> [TransferCandidate] {
    let unlinked = transactions.filter {
      $0.transferPairId == nil && $0.kind != .transfer && $0.kind != .ignored
    }
    let outflows = unlinked.filter { $0.amountCents < 0 }
    let inflows = unlinked.filter { $0.amountCents > 0 }

    var usedInflows = Set<String>()
    var candidates: [TransferCandidate] = []

    let transferKeywords = ["transfer", "payment", "autopay", "zelle", "cc pymt", "thank you", "epayment", "online payment"]

    for out in outflows {
      let target = -out.amountCents
      let matching = inflows.compactMap { inf -> (Transaction, Int, Double)? in
        guard !usedInflows.contains(inf.id) else { return nil }
        guard inf.accountId != out.accountId else { return nil }
        guard inf.amountCents == target else { return nil }
        guard let diff = DateHelpers.daysBetween(out.postedDate, inf.postedDate) else { return nil }
        let absDays = abs(diff)
        guard absDays <= maxDaysApart else { return nil }

        var score = 0.75
        if absDays == 0 { score += 0.15 }
        else if absDays == 1 { score += 0.10 }
        let combined = "\(out.rawDescription) \(inf.rawDescription)".lowercased()
        if transferKeywords.contains(where: { combined.contains($0) }) {
          score += 0.10
        }
        return (inf, absDays, min(score, 0.99))
      }
      .sorted { lhs, rhs in
        if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
        return lhs.2 > rhs.2
      }

      if let best = matching.first {
        usedInflows.insert(best.0.id)
        candidates.append(TransferCandidate(
          outflowTx: out,
          inflowTx: best.0,
          daysApart: best.1,
          confidence: best.2
        ))
      }
    }

    return candidates.sorted {
      if $0.confidence != $1.confidence { return $0.confidence > $1.confidence }
      return $0.outflowTx.postedDate > $1.outflowTx.postedDate
    }
  }

  // MARK: - Recurring / Subscriptions Detection

  public static func detectRecurringSeries(transactions: [Transaction]) -> [RecurringSeries] {
    let expenses = transactions.filter { $0.kind == .expense && $0.amountCents < 0 }
    let grouped = Dictionary(grouping: expenses) { $0.cleanMerchant.lowercased() }

    var results: [RecurringSeries] = []
    for (_, group) in grouped where group.count >= 2 {
      let sorted = group.sorted { $0.postedDate < $1.postedDate }
      var intervals: [Int] = []
      for i in 1..<sorted.count {
        if let diff = DateHelpers.daysBetween(sorted[i - 1].postedDate, sorted[i].postedDate), diff > 0 {
          intervals.append(diff)
        }
      }
      guard !intervals.isEmpty else { continue }

      let avgInterval = Double(intervals.reduce(0, +)) / Double(intervals.count)
      let cadence: RecurringCadence?
      let expectedDays: Int
      switch avgInterval {
      case 5...9:
        cadence = .weekly
        expectedDays = 7
      case 12...17:
        cadence = .biweekly
        expectedDays = 14
      case 25...36:
        cadence = .monthly
        expectedDays = 30
      case 80...105:
        cadence = .quarterly
        expectedDays = 91
      case 350...380:
        cadence = .annual
        expectedDays = 365
      default:
        cadence = nil
        expectedDays = 0
      }

      guard let matchedCadence = cadence else { continue }

      // Ensure amount consistency within ±15% of average (filters out random coffee/grocery stops).
      let amounts = sorted.map { Double(abs($0.amountCents)) }
      let avgAmount = amounts.reduce(0, +) / Double(amounts.count)
      guard avgAmount > 0 else { continue }
      let allClose = amounts.allSatisfy { abs($0 - avgAmount) / avgAmount <= 0.15 }
      guard allClose else { continue }

      // Require >= 3 occurrences for weekly/biweekly so two lunch trips in a week don't false-positive.
      if (matchedCadence == .weekly || matchedCadence == .biweekly) && sorted.count < 3 {
        continue
      }

      let last = sorted.last!
      results.append(RecurringSeries(
        merchant: last.cleanMerchant,
        averageAmountCents: -Int64(avgAmount.rounded()),
        cadence: matchedCadence,
        occurrences: sorted.count,
        lastDate: last.postedDate,
        nextExpectedDate: DateHelpers.addDays(last.postedDate, expectedDays),
        categoryId: last.categoryId
      ))
    }

    return results.sorted { $0.estimatedMonthlyCents > $1.estimatedMonthlyCents }
  }

  // MARK: - Analytics / Charts

  public static func monthlyCashFlow(transactions: [Transaction]) -> [MonthlyCashFlowPoint] {
    var byMonth: [String: (income: Int64, expense: Int64)] = [:]

    for tx in transactions {
      guard tx.kind != .transfer && tx.kind != .ignored else { continue }
      let month = tx.yearMonth
      var bucket = byMonth[month, default: (0, 0)]
      switch tx.kind {
      case .income:
        bucket.income += max(0, tx.amountCents)
      case .expense:
        bucket.expense += abs(min(0, tx.amountCents))
      case .refund:
        bucket.expense = max(0, bucket.expense - abs(tx.amountCents))
      case .transfer, .ignored:
        break
      }
      byMonth[month] = bucket
    }

    return byMonth.keys.sorted().map { month in
      let vals = byMonth[month]!
      return MonthlyCashFlowPoint(
        yearMonth: month,
        incomeCents: vals.income,
        expenseCents: vals.expense
      )
    }
  }

  public static func categoryBreakdown(
    transactions: [Transaction],
    categories: [Category],
    yearMonth: String? = nil
  ) -> [CategorySpend] {
    let filtered = transactions.filter { tx in
      guard tx.kind == .expense && tx.amountCents < 0 else { return false }
      if let yearMonth, !yearMonth.isEmpty {
        return tx.yearMonth == yearMonth
      }
      return true
    }

    let categoryMap = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
    var totals: [String: (cents: Int64, count: Int)] = [:]
    var grandTotal: Int64 = 0

    for tx in filtered {
      let key = tx.categoryId ?? "__uncategorized__"
      var entry = totals[key, default: (0, 0)]
      let mag = abs(tx.amountCents)
      entry.cents += mag
      entry.count += 1
      totals[key] = entry
      grandTotal += mag
    }

    return totals.map { key, value in
      let cat = key == "__uncategorized__" ? nil : categoryMap[key]
      let share = grandTotal > 0 ? Double(value.cents) / Double(grandTotal) : 0
      return CategorySpend(
        category: cat,
        amountCents: value.cents,
        transactionCount: value.count,
        share: share
      )
    }
    .sorted { $0.amountCents > $1.amountCents }
  }

  public static func availableMonths(transactions: [Transaction]) -> [String] {
    Array(Set(transactions.map { $0.yearMonth })).sorted(by: >)
  }
}
