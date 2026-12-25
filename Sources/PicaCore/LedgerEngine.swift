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
        kind: normalizedCents < 0 ? .expense : .income,
        dedupeKey: key
      )

      // Apply user rules (first match wins per field).
      tx = applyRules(to: tx, rules: rules)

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
    var kindLocked = false
    var spendClassLocked = false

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
      if !kindLocked, let k = rule.setKind {
        tx.kind = k
        kindLocked = true
      }
      if !spendClassLocked, let sc = rule.setSpendClass {
        tx.spendClassOverride = sc
        spendClassLocked = true
      }
      if merchantLocked && kindLocked && spendClassLocked {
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
      candidate.spendClassOverride = nil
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
        nextExpectedDate: DateHelpers.addDays(last.postedDate, expectedDays)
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

  private static let merchantPalette: [String] = [
    "#C85A32", "#4F6D7A", "#3A7D5C", "#5B8FA8", "#7A6F9B",
    "#D97736", "#2A9D8F", "#C06C84", "#6D597A", "#E09F3E",
    "#3D5A80", "#B54848",
  ]

  public static func merchantBreakdown(
    transactions: [Transaction],
    yearMonth: String? = nil,
    maxMerchants: Int = 11
  ) -> [MerchantSpend] {
    let filtered = transactions.filter { tx in
      let isExpense = tx.kind == .expense && tx.amountCents < 0
      let isRefund = tx.kind == .refund && tx.amountCents != 0
      guard isExpense || isRefund else { return false }
      if let yearMonth, !yearMonth.isEmpty {
        return tx.yearMonth == yearMonth
      }
      return true
    }

    var totals: [String: (display: String, cents: Int64, count: Int)] = [:]

    for tx in filtered {
      let key = tx.cleanMerchant.lowercased()
      var entry = totals[key, default: (tx.cleanMerchant, 0, 0)]
      if tx.kind == .expense {
        entry.cents += abs(tx.amountCents)
        entry.count += 1
      } else if tx.kind == .refund {
        entry.cents -= abs(tx.amountCents)
      }
      totals[key] = entry
    }

    let positive = totals.values.filter { $0.cents > 0 }
    let grandTotal = positive.reduce(Int64(0)) { $0 + $1.cents }
    let sorted = positive.sorted { $0.cents > $1.cents }
    if sorted.count <= maxMerchants {
      return sorted.enumerated().map { idx, value in
        MerchantSpend(
          merchant: value.display,
          amountCents: value.cents,
          transactionCount: value.count,
          share: grandTotal > 0 ? Double(value.cents) / Double(grandTotal) : 0,
          colorHex: merchantPalette[idx % merchantPalette.count]
        )
      }
    }

    let top = sorted.prefix(maxMerchants)
    let rest = sorted.dropFirst(maxMerchants)
    var items = top.enumerated().map { idx, value in
      MerchantSpend(
        merchant: value.display,
        amountCents: value.cents,
        transactionCount: value.count,
        share: grandTotal > 0 ? Double(value.cents) / Double(grandTotal) : 0,
        colorHex: merchantPalette[idx % merchantPalette.count]
      )
    }
    let otherCents = rest.reduce(Int64(0)) { $0 + $1.cents }
    let otherCount = rest.reduce(0) { $0 + $1.count }
    if otherCents > 0 {
      items.append(MerchantSpend(
        merchant: "Other Merchants",
        amountCents: otherCents,
        transactionCount: otherCount,
        share: grandTotal > 0 ? Double(otherCents) / Double(grandTotal) : 0,
        colorHex: "#8E8E93"
      ))
    }
    return items
  }

  public static func availableMonths(transactions: [Transaction]) -> [String] {
    Array(Set(transactions.map { $0.yearMonth })).sorted(by: >)
  }

  // MARK: - V2 Trend & Flow Analytics

  /// Auto-links high-confidence equal-and-opposite internal transfers across accounts
  /// so trend lines and flow views stay clean without manual triage homework.
  @discardableResult
  public static func autoLinkHighConfidenceTransfers(
    store: SQLiteStore,
    maxDaysApart: Int = 3,
    minConfidence: Double = 0.85
  ) throws -> Int {
    let transactions = try store.fetchTransactions()
    let candidates = detectTransferCandidates(transactions: transactions, maxDaysApart: maxDaysApart)
      .filter { $0.confidence >= minConfidence }

    var usedIds = Set<String>()
    var linked = 0
    for c in candidates {
      guard !usedIds.contains(c.outflowTx.id), !usedIds.contains(c.inflowTx.id) else { continue }
      try store.linkTransferPair(outflowId: c.outflowTx.id, inflowId: c.inflowTx.id)
      usedIds.insert(c.outflowTx.id)
      usedIds.insert(c.inflowTx.id)
      linked += 1
    }
    return linked
  }

  /// Monthly cash flow enriched with trailing 3-month rolling averages and MoM net deltas.
  public static func monthlyTrendSeries(
    transactions: [Transaction],
    rollingWindow: Int = 3
  ) -> [MonthlyTrendPoint] {
    let base = monthlyCashFlow(transactions: transactions)
    let w = max(1, rollingWindow)
    var results: [MonthlyTrendPoint] = []

    for (idx, pt) in base.enumerated() {
      let start = max(0, idx - w + 1)
      let slice = base[start...idx]
      let count = Int64(slice.count)
      let rIncome = slice.reduce(Int64(0)) { $0 + $1.incomeCents } / count
      let rExpense = slice.reduce(Int64(0)) { $0 + $1.expenseCents } / count
      let rNet = rIncome - rExpense
      let prevNet = idx > 0 ? base[idx - 1].netCents : nil
      let delta = prevNet.map { pt.netCents - $0 }
      let rate: Double? = pt.incomeCents > 0 ? Double(pt.netCents) / Double(pt.incomeCents) : nil

      results.append(MonthlyTrendPoint(
        yearMonth: pt.yearMonth,
        incomeCents: pt.incomeCents,
        expenseCents: pt.expenseCents,
        rollingIncomeCents: rIncome,
        rollingExpenseCents: rExpense,
        rollingNetCents: rNet,
        momNetDeltaCents: delta,
        savingsRate: rate
      ))
    }
    return results
  }

  /// Explains why a given month moved vs. the trailing baseline, highlighting the top spike drivers.
  public static func monthVariance(
    transactions: [Transaction],
    yearMonth: String,
    accounts: [Account],
    maxDrivers: Int = 5
  ) -> MonthVariance? {
    let trends = monthlyTrendSeries(transactions: transactions, rollingWindow: 3)
    guard let idx = trends.firstIndex(where: { $0.yearMonth == yearMonth }) else { return nil }
    let current = trends[idx]
    let priorSlice = idx > 0 ? Array(trends[max(0, idx - 3)..<idx]) : []
    let baselineNet: Int64? = priorSlice.isEmpty
      ? nil
      : priorSlice.reduce(Int64(0)) { $0 + $1.netCents } / Int64(priorSlice.count)
    let baselineExpense: Int64? = priorSlice.isEmpty
      ? nil
      : priorSlice.reduce(Int64(0)) { $0 + $1.expenseCents } / Int64(priorSlice.count)

    let accountMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
    let monthTx = transactions.filter {
      $0.yearMonth == yearMonth && $0.kind != .transfer && $0.kind != .ignored
    }
    let drivers = monthTx
      .sorted { abs($0.amountCents) > abs($1.amountCents) }
      .prefix(maxDrivers)
      .map { tx in
        SpikeDriver(
          transaction: tx,
          accountName: accountMap[tx.accountId]?.name ?? "Account"
        )
      }

    return MonthVariance(
      yearMonth: yearMonth,
      netCents: current.netCents,
      baselineNetCents: baselineNet,
      expenseCents: current.expenseCents,
      baselineExpenseCents: baselineExpense,
      topDrivers: Array(drivers)
    )
  }

  /// Builds a high-level money flow model (Sources -> Accounts -> Outflow Buckets + Internal Transfers).
  public static func moneyFlowSummary(
    transactions: [Transaction],
    accounts: [Account],
    yearMonth: String? = nil
  ) -> MoneyFlowSummary {
    let accountMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })

    let scoped = transactions.filter { tx in
      guard tx.kind != .ignored else { return false }
      if let yearMonth, !yearMonth.isEmpty {
        return tx.yearMonth == yearMonth
      }
      return true
    }

    var totalIn: Int64 = 0
    var totalOut: Int64 = 0
    var inflowByAcct: [String: Int64] = [:]
    var outflowByBucket: [String: (label: String, colorHex: String, cents: Int64, count: Int)] = [:]
    var txById: [String: Transaction] = [:]
    for tx in scoped { txById[tx.id] = tx }

    var transferVolume: Int64 = 0
    var pairBuckets: [String: (fromId: String, toId: String, cents: Int64, count: Int)] = [:]
    var seenPairs = Set<String>()

    for tx in scoped {
      if tx.kind == .transfer {
        if let partnerId = tx.transferPairId {
          let canonical = [tx.id, partnerId].sorted().joined(separator: "::")
          if !seenPairs.contains(canonical), tx.amountCents < 0, let partner = txById[partnerId] {
            seenPairs.insert(canonical)
            let mag = abs(tx.amountCents)
            transferVolume += mag
            let key = "\(tx.accountId)->\(partner.accountId)"
            var entry = pairBuckets[key, default: (tx.accountId, partner.accountId, 0, 0)]
            entry.cents += mag
            entry.count += 1
            pairBuckets[key] = entry
          }
        }
        continue
      }

      if tx.kind == .income && tx.amountCents > 0 {
        totalIn += tx.amountCents
        inflowByAcct[tx.accountId, default: 0] += tx.amountCents
      } else if tx.kind == .expense && tx.amountCents < 0 {
        let mag = abs(tx.amountCents)
        totalOut += mag
        let acct = accountMap[tx.accountId]
        let bucketKey = "acct:\(tx.accountId)"
        let label = acct.map { "\($0.name) Outflows" } ?? "Account Outflows"
        let hex = acct?.kind == .credit ? "#C85A32" : "#6D7A8A"
        var b = outflowByBucket[bucketKey, default: (label, hex, 0, 0)]
        b.cents += mag
        b.count += 1
        outflowByBucket[bucketKey] = b
      } else if tx.kind == .refund {
        let mag = abs(tx.amountCents)
        totalOut = max(0, totalOut - mag)
      }
    }

    let inflowNodes = inflowByAcct.map { acctId, cents in
      AccountFlowTotal(
        accountId: acctId,
        accountName: accountMap[acctId]?.name ?? "Account",
        accountKind: accountMap[acctId]?.kind ?? .checking,
        amountCents: cents
      )
    }.sorted { $0.amountCents > $1.amountCents }

    let outflowNodes = outflowByBucket.map { key, val in
      FlowBucket(
        id: key,
        label: val.label,
        colorHex: val.colorHex,
        amountCents: val.cents,
        transactionCount: val.count,
        share: totalOut > 0 ? Double(val.cents) / Double(totalOut) : 0
      )
    }.sorted { $0.amountCents > $1.amountCents }

    let transferFlows = pairBuckets.values.map { entry in
      AccountTransferFlow(
        fromAccountId: entry.fromId,
        fromAccountName: accountMap[entry.fromId]?.name ?? "Account",
        toAccountId: entry.toId,
        toAccountName: accountMap[entry.toId]?.name ?? "Account",
        amountCents: entry.cents,
        count: entry.count
      )
    }.sorted { $0.amountCents > $1.amountCents }

    return MoneyFlowSummary(
      yearMonth: yearMonth,
      totalInflowCents: totalIn,
      totalOutflowCents: totalOut,
      internalTransferVolumeCents: transferVolume,
      inflowByAccount: inflowNodes,
      outflowBuckets: outflowNodes,
      transferFlows: transferFlows
    )
  }
}

public struct MonthlyTrendPoint: Identifiable, Equatable, Sendable {
  public var id: String { yearMonth }
  public var yearMonth: String
  public var incomeCents: Int64
  public var expenseCents: Int64
  public var netCents: Int64 { incomeCents - expenseCents }
  public var rollingIncomeCents: Int64
  public var rollingExpenseCents: Int64
  public var rollingNetCents: Int64
  public var momNetDeltaCents: Int64?
  public var savingsRate: Double?
}

public struct SpikeDriver: Identifiable, Equatable, Sendable {
  public var id: String { transaction.id }
  public var transaction: Transaction
  public var accountName: String
}

public struct MonthVariance: Identifiable, Equatable, Sendable {
  public var id: String { yearMonth }
  public var yearMonth: String
  public var netCents: Int64
  public var baselineNetCents: Int64?
  public var expenseCents: Int64
  public var baselineExpenseCents: Int64?
  public var topDrivers: [SpikeDriver]

  public var netDeltaFromBaselineCents: Int64? {
    baselineNetCents.map { netCents - $0 }
  }

  public var expenseRatioToBaseline: Double? {
    guard let baselineExpenseCents, baselineExpenseCents > 0 else { return nil }
    return Double(expenseCents) / Double(baselineExpenseCents)
  }
}

public struct AccountFlowTotal: Identifiable, Equatable, Sendable {
  public var id: String { accountId }
  public var accountId: String
  public var accountName: String
  public var accountKind: AccountKind
  public var amountCents: Int64
}

public struct FlowBucket: Identifiable, Equatable, Sendable {
  public var id: String
  public var label: String
  public var colorHex: String
  public var amountCents: Int64
  public var transactionCount: Int
  public var share: Double
}

public struct AccountTransferFlow: Identifiable, Equatable, Sendable {
  public var id: String { "\(fromAccountId)->\(toAccountId)" }
  public var fromAccountId: String
  public var fromAccountName: String
  public var toAccountId: String
  public var toAccountName: String
  public var amountCents: Int64
  public var count: Int
}

public struct MoneyFlowSummary: Equatable, Sendable {
  public var yearMonth: String?
  public var totalInflowCents: Int64
  public var totalOutflowCents: Int64
  public var internalTransferVolumeCents: Int64
  public var inflowByAccount: [AccountFlowTotal]
  public var outflowBuckets: [FlowBucket]
  public var transferFlows: [AccountTransferFlow]

  public var netSavedCents: Int64 {
    totalInflowCents - totalOutflowCents
  }
}
