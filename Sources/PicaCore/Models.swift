import Foundation

public enum AccountKind: String, Codable, CaseIterable, Identifiable, Sendable {
  case checking
  case savings
  case credit
  case investment

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .checking: return "Checking"
    case .savings: return "Savings"
    case .credit: return "Credit Card"
    case .investment: return "Investment"
    }
  }
}

public enum SignConvention: String, Codable, CaseIterable, Identifiable, Sendable {
  /// Positive amounts are money coming in (deposits, refunds, payroll); negative are outflows.
  case positiveIsInflow
  /// Positive amounts are charges/outflows (common on some credit card CSV exports); negative are payments/credits.
  case positiveIsOutflow

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .positiveIsInflow: return "Positive = Inflow (+deposit / −spend)"
    case .positiveIsOutflow: return "Positive = Charge (+spend / −payment)"
    }
  }
}

public enum TransactionKind: String, Codable, CaseIterable, Identifiable, Sendable {
  case expense
  case income
  case transfer
  case refund
  case ignored

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .expense: return "Expense"
    case .income: return "Income"
    case .transfer: return "Transfer"
    case .refund: return "Refund"
    case .ignored: return "Ignored"
    }
  }
}

public enum SpendClass: String, Codable, CaseIterable, Identifiable, Sendable {
  case fixed
  case discretionary

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .fixed: return "Fixed"
    case .discretionary: return "Discretionary"
    }
  }
}


public enum RuleMatchType: String, Codable, CaseIterable, Identifiable, Sendable {
  case contains
  case startsWith
  case regex

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .contains: return "Contains"
    case .startsWith: return "Starts with"
    case .regex: return "Regex"
    }
  }
}

public enum AmountSignFilter: String, Codable, CaseIterable, Identifiable, Sendable {
  case outflow
  case inflow

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .outflow: return "Outflow only"
    case .inflow: return "Inflow only"
    }
  }
}

public struct Account: Identifiable, Codable, Equatable, Sendable {
  public var id: String
  public var name: String
  public var kind: AccountKind
  public var institution: String
  public var signConvention: SignConvention
  public var profileId: String?
  public var createdAt: String

  public init(
    id: String = UUID().uuidString,
    name: String,
    kind: AccountKind,
    institution: String = "",
    signConvention: SignConvention = .positiveIsInflow,
    profileId: String? = nil,
    createdAt: String = DateHelpers.isoTimestampNow()
  ) {
    self.id = id
    self.name = name
    self.kind = kind
    self.institution = institution
    self.signConvention = signConvention
    self.profileId = profileId
    self.createdAt = createdAt
  }
}

public struct BankProfile: Identifiable, Codable, Equatable, Sendable {
  public var id: String
  public var name: String
  public var headerFingerprint: String
  public var dateColumn: String
  public var dateFormat: String
  public var descriptionColumn: String
  public var amountColumn: String?
  public var debitColumn: String?
  public var creditColumn: String?
  public var signConvention: SignConvention
  public var skipRows: Int

  public init(
    id: String = UUID().uuidString,
    name: String,
    headerFingerprint: String,
    dateColumn: String,
    dateFormat: String = "MM/dd/yyyy",
    descriptionColumn: String,
    amountColumn: String? = nil,
    debitColumn: String? = nil,
    creditColumn: String? = nil,
    signConvention: SignConvention = .positiveIsInflow,
    skipRows: Int = 0
  ) {
    self.id = id
    self.name = name
    self.headerFingerprint = headerFingerprint
    self.dateColumn = dateColumn
    self.dateFormat = dateFormat
    self.descriptionColumn = descriptionColumn
    self.amountColumn = amountColumn
    self.debitColumn = debitColumn
    self.creditColumn = creditColumn
    self.signConvention = signConvention
    self.skipRows = skipRows
  }
}

public struct ImportBatch: Identifiable, Codable, Equatable, Sendable {
  public var id: String
  public var accountId: String
  public var sourceFilename: String
  public var fileSha256: String
  public var importedAt: String
  public var rowCount: Int
  public var duplicateCount: Int
  public var skippedCount: Int

  public init(
    id: String = UUID().uuidString,
    accountId: String,
    sourceFilename: String,
    fileSha256: String,
    importedAt: String = DateHelpers.isoTimestampNow(),
    rowCount: Int,
    duplicateCount: Int,
    skippedCount: Int
  ) {
    self.id = id
    self.accountId = accountId
    self.sourceFilename = sourceFilename
    self.fileSha256 = fileSha256
    self.importedAt = importedAt
    self.rowCount = rowCount
    self.duplicateCount = duplicateCount
    self.skippedCount = skippedCount
  }
}

public struct Transaction: Identifiable, Codable, Equatable, Sendable {
  public var id: String
  public var accountId: String
  public var importBatchId: String
  /// Calendar posting date in `YYYY-MM-DD` format (timezone-independent).
  public var postedDate: String
  /// Integer cents normalized so positive = inflow, negative = outflow.
  public var amountCents: Int64
  /// Immutable bank text as originally exported.
  public var rawDescription: String
  /// Rule-derived or user-cleaned merchant display name.
  public var cleanMerchant: String
  public var kind: TransactionKind
  public var transferPairId: String?
  public var dedupeKey: String
  public var notes: String?
  public var isReviewed: Bool
  /// Optional user/rule override for Fixed vs. Discretionary spending classification (`nil` = automatic).
  public var spendClassOverride: SpendClass?

  public init(
    id: String = UUID().uuidString,
    accountId: String,
    importBatchId: String,
    postedDate: String,
    amountCents: Int64,
    rawDescription: String,
    cleanMerchant: String,
    kind: TransactionKind,
    transferPairId: String? = nil,
    dedupeKey: String,
    notes: String? = nil,
    isReviewed: Bool = false,
    spendClassOverride: SpendClass? = nil
  ) {
    self.id = id
    self.accountId = accountId
    self.importBatchId = importBatchId
    self.postedDate = postedDate
    self.amountCents = amountCents
    self.rawDescription = rawDescription
    self.cleanMerchant = cleanMerchant
    self.kind = kind
    self.transferPairId = transferPairId
    self.dedupeKey = dedupeKey
    self.notes = notes
    self.isReviewed = isReviewed
    self.spendClassOverride = spendClassOverride
  }

  public var yearMonth: String {
    String(postedDate.prefix(7))
  }
}

public struct Rule: Identifiable, Codable, Equatable, Sendable {
  public var id: String
  public var priority: Int
  public var matchType: RuleMatchType
  public var pattern: String
  public var accountFilter: String?
  public var amountSignFilter: AmountSignFilter?
  public var setMerchant: String?
  public var setKind: TransactionKind?
  public var setSpendClass: SpendClass?

  public init(
    id: String = UUID().uuidString,
    priority: Int = 100,
    matchType: RuleMatchType = .contains,
    pattern: String,
    accountFilter: String? = nil,
    amountSignFilter: AmountSignFilter? = nil,
    setMerchant: String? = nil,
    setKind: TransactionKind? = nil,
    setSpendClass: SpendClass? = nil
  ) {
    self.id = id
    self.priority = priority
    self.matchType = matchType
    self.pattern = pattern
    self.accountFilter = accountFilter
    self.amountSignFilter = amountSignFilter
    self.setMerchant = setMerchant
    self.setKind = setKind
    self.setSpendClass = setSpendClass
  }
}

public enum RecurringCadence: String, Codable, Equatable, Sendable {
  case weekly
  case biweekly
  case monthly
  case quarterly
  case annual

  public var label: String {
    switch self {
    case .weekly: return "Weekly"
    case .biweekly: return "Biweekly"
    case .monthly: return "Monthly"
    case .quarterly: return "Quarterly"
    case .annual: return "Annual"
    }
  }

  public var monthlyFactor: Double {
    switch self {
    case .weekly: return 52.0 / 12.0
    case .biweekly: return 26.0 / 12.0
    case .monthly: return 1.0
    case .quarterly: return 1.0 / 3.0
    case .annual: return 1.0 / 12.0
    }
  }
}

public struct RecurringSeries: Identifiable, Equatable, Sendable {
  public var id: String { "\(merchant.lowercased())|\(cadence.rawValue)" }
  public var merchant: String
  public var averageAmountCents: Int64
  public var cadence: RecurringCadence
  public var occurrences: Int
  public var lastDate: String
  public var nextExpectedDate: String

  public var estimatedMonthlyCents: Int64 {
    Int64((Double(abs(averageAmountCents)) * cadence.monthlyFactor).rounded())
  }
}

public struct TransferCandidate: Identifiable, Equatable, Sendable {
  public var id: String { "\(outflowTx.id)::\(inflowTx.id)" }
  public var outflowTx: Transaction
  public var inflowTx: Transaction
  public var daysApart: Int
  public var confidence: Double
}

public struct MonthlyCashFlowPoint: Identifiable, Equatable, Sendable {
  public var id: String { yearMonth }
  public var yearMonth: String
  public var incomeCents: Int64
  public var expenseCents: Int64
  public var netCents: Int64 { incomeCents - expenseCents }
}

public struct MerchantSpend: Identifiable, Equatable, Sendable {
  public var id: String { merchant.lowercased() }
  public var merchant: String
  public var amountCents: Int64
  public var transactionCount: Int
  public var share: Double
  public var colorHex: String

  public init(
    merchant: String,
    amountCents: Int64,
    transactionCount: Int,
    share: Double,
    colorHex: String
  ) {
    self.merchant = merchant
    self.amountCents = amountCents
    self.transactionCount = transactionCount
    self.share = share
    self.colorHex = colorHex
  }
}

public struct ImportPreviewResult: Equatable, Sendable {
  public var sourceFilename: String
  public var fileSha256: String
  public var headers: [String]
  public var sampleRows: [[String]]
  public var totalRowCount: Int
  public var headerFingerprint: String
  public var matchedProfile: BankProfile?
  public var suggestedProfile: BankProfile
}

public struct ImportOutcome: Equatable, Sendable {
  public var batch: ImportBatch
  public var alreadyImportedFile: Bool
  public var insertedCount: Int
  public var duplicateCount: Int
  public var skippedCount: Int
}


public enum MoneyFormatter {
  private static let currencyFormatter: NumberFormatter = {
    let f = NumberFormatter()
    f.numberStyle = .currency
    f.currencyCode = "USD"
    f.minimumFractionDigits = 2
    f.maximumFractionDigits = 2
    return f
  }()

  private static let wholeCurrencyFormatter: NumberFormatter = {
    let f = NumberFormatter()
    f.numberStyle = .currency
    f.currencyCode = "USD"
    f.minimumFractionDigits = 0
    f.maximumFractionDigits = 0
    return f
  }()

  public static func format(
    cents: Int64,
    showPlus: Bool = false,
    wholeDollars: Bool = false,
    redacted: Bool = false
  ) -> String {
    if redacted {
      return "••••"
    }
    let absValue = Double(abs(cents)) / 100.0
    let formatter = wholeDollars ? wholeCurrencyFormatter : currencyFormatter
    let formatted = formatter.string(from: NSNumber(value: absValue)) ?? "$0.00"
    if cents < 0 {
      return "−\(formatted)"
    } else if cents > 0 && showPlus {
      return "+\(formatted)"
    }
    return formatted
  }

  /// Parses messy bank amount strings (`$1,234.56`, `($42.10)`, `−12.3`, `45.00-`, `+100`) into exact integer cents.
  public static func parseCents(_ raw: String) -> Int64? {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.isEmpty { return nil }

    var isNegative = false
    if s.hasPrefix("(") && s.hasSuffix(")") {
      isNegative = true
      s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
    }

    s = s.replacingOccurrences(of: "\u{2212}", with: "-") // unicode minus
    s = s.replacingOccurrences(of: "\u{2013}", with: "-") // en dash

    if s.hasSuffix("-") {
      isNegative = true
      s.removeLast()
    }
    if s.hasPrefix("-") {
      isNegative = true
      s.removeFirst()
    } else if s.hasPrefix("+") {
      s.removeFirst()
    }

    // Strip currency symbols and spaces
    s = s.replacingOccurrences(of: "$", with: "")
    s = s.replacingOccurrences(of: "€", with: "")
    s = s.replacingOccurrences(of: "£", with: "")
    s = s.replacingOccurrences(of: " ", with: "")
    s = s.replacingOccurrences(of: "\u{00A0}", with: "")

    // Handle thousands commas (and European comma decimal if no dot is present and last comma has 1-2 trailing digits)
    if s.contains(",") && !s.contains(".") {
      let parts = s.split(separator: ",")
      if parts.count == 2 && parts[1].count <= 2 {
        s = "\(parts[0]).\(parts[1])"
      } else {
        s = s.replacingOccurrences(of: ",", with: "")
      }
    } else {
      s = s.replacingOccurrences(of: ",", with: "")
    }

    if s.isEmpty { return nil }
    guard let decimal = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")) else {
      return nil
    }

    var scaled = decimal * 100
    var rounded = Decimal()
    NSDecimalRound(&rounded, &scaled, 0, .plain)
    let cents = NSDecimalNumber(decimal: rounded).int64Value
    return isNegative ? -abs(cents) : cents
  }
}

public enum DateHelpers {
  public static let utcCalendar: Calendar = {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    return cal
  }()

  private static let posixLocale = Locale(identifier: "en_US_POSIX")

  public static let supportedDateFormats: [String] = [
    "yyyy-MM-dd",
    "MM/dd/yyyy",
    "M/d/yyyy",
    "MM/dd/yy",
    "MM-dd-yyyy",
    "yyyy/MM/dd",
    "dd/MM/yyyy",
    "MMM d, yyyy",
    "MMMM d, yyyy",
    "MMMM d, yyyy h:mm a",
    "yyyyMMdd",
  ]

  public static func isoTimestampNow() -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f.string(from: Date())
  }

  public static func todayISO() -> String {
    formatISO(Date())
  }

  public static func formatISO(_ date: Date) -> String {
    let c = utcCalendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
  }

  private static let shortMonthNames = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun",
    "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
  ]

  /// Fast exact Gregorian civil-to-days-since-1970-01-01 (Howard Hinnant algorithm).
  private static func daysFromCivil(year: Int, month: Int, day: Int) -> Int {
    let y = year - (month <= 2 ? 1 : 0)
    let era = (y >= 0 ? y : y - 399) / 400
    let yoe = y - era * 400
    let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
    return era * 146_097 + doe - 719_468
  }

  private static func isLeapYear(_ year: Int) -> Bool {
    (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
  }

  private static func maxDaysInMonth(year: Int, month: Int) -> Int {
    switch month {
    case 1, 3, 5, 7, 8, 10, 12: return 31
    case 4, 6, 9, 11: return 30
    case 2: return isLeapYear(year) ? 29 : 28
    default: return 0
    }
  }

  private static func parseISOComponents(_ iso: String) -> (year: Int, month: Int, day: Int)? {
    let utf8 = Array(iso.utf8)
    guard utf8.count >= 10, utf8[4] == 45, utf8[7] == 45 else { return nil }
    func digits(_ start: Int, _ count: Int) -> Int? {
      var acc = 0
      for i in start..<(start + count) {
        let b = utf8[i]
        guard b >= 48 && b <= 57 else { return nil }
        acc = acc * 10 + Int(b - 48)
      }
      return acc
    }
    guard let y = digits(0, 4), let m = digits(5, 2), let d = digits(8, 2) else { return nil }
    guard (1...12).contains(m), d >= 1, d <= maxDaysInMonth(year: y, month: m) else { return nil }
    return (y, m, d)
  }

  public static func parseISODate(_ iso: String) -> Date? {
    guard let c = parseISOComponents(iso) else { return nil }
    let days = daysFromCivil(year: c.year, month: c.month, day: c.day)
    return Date(timeIntervalSince1970: TimeInterval(days) * 86_400)
  }

  public static func stripTimezoneLabel(_ raw: String) -> String {
    guard let regex = try? NSRegularExpression(pattern: #"\s*\([A-Z]{2,5}\)\s*$"#) else {
      return raw
    }
    return regex.stringByReplacingMatches(
      in: raw,
      range: NSRange(raw.startIndex..., in: raw),
      withTemplate: ""
    ).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public static func parseBankDate(_ raw: String, preferredFormat: String?) -> String? {
    let cleaned = stripTimezoneLabel(raw.trimmingCharacters(in: .whitespacesAndNewlines))
    if cleaned.isEmpty { return nil }

    let candidates: [String]
    if let preferred = preferredFormat, !preferred.isEmpty {
      candidates = [preferred] + supportedDateFormats.filter { $0 != preferred }
    } else {
      candidates = supportedDateFormats
    }

    let formatter = DateFormatter()
    formatter.locale = posixLocale
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.isLenient = false

    for fmt in candidates {
      formatter.dateFormat = fmt
      if let d = formatter.date(from: cleaned) {
        let year = utcCalendar.component(.year, from: d)
        if year >= 1990 && year <= 2100 {
          return formatISO(d)
        }
      }
    }

    // Handle ISO timestamps with time component (`2026-12-01T14:22:00Z` or `2026-12-01 14:22:00`)
    if cleaned.count >= 10 {
      let prefix = String(cleaned.prefix(10))
      formatter.dateFormat = "yyyy-MM-dd"
      if let d = formatter.date(from: prefix) {
        return formatISO(d)
      }
    }

    return nil
  }

  public static func detectDateFormat(from samples: [String]) -> String {
    let nonEmpty = samples
      .map { stripTimezoneLabel($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
      .filter { !$0.isEmpty }
    let formatter = DateFormatter()
    formatter.locale = posixLocale
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.isLenient = false

    for fmt in supportedDateFormats {
      formatter.dateFormat = fmt
      let matches = nonEmpty.filter { formatter.date(from: $0) != nil }.count
      if !nonEmpty.isEmpty && matches == nonEmpty.count {
        return fmt
      }
    }
    return "MM/dd/yyyy"
  }

  public static func daysBetween(_ isoA: String, _ isoB: String) -> Int? {
    guard let a = parseISOComponents(isoA), let b = parseISOComponents(isoB) else { return nil }
    return daysFromCivil(year: b.year, month: b.month, day: b.day)
      - daysFromCivil(year: a.year, month: a.month, day: a.day)
  }

  public static func addDays(_ iso: String, _ days: Int) -> String {
    guard let d = parseISODate(iso),
          let next = utcCalendar.date(byAdding: .day, value: days, to: d) else {
      return iso
    }
    return formatISO(next)
  }

  public static func monthLabel(_ yearMonth: String) -> String {
    let utf8 = Array(yearMonth.utf8)
    guard utf8.count >= 7, utf8[4] == 45 else { return yearMonth }
    func digits(_ start: Int, _ count: Int) -> Int? {
      var acc = 0
      for i in start..<(start + count) {
        let b = utf8[i]
        guard b >= 48 && b <= 57 else { return nil }
        acc = acc * 10 + Int(b - 48)
      }
      return acc
    }
    guard let year = digits(0, 4), let month = digits(5, 2), (1...12).contains(month) else {
      return yearMonth
    }
    let shortYear = String(format: "%02d", year % 100)
    return "\(shortMonthNames[month - 1]) \(shortYear)"
  }

  public static func shortDateLabel(_ iso: String) -> String {
    guard let c = parseISOComponents(iso) else { return iso }
    return "\(shortMonthNames[c.month - 1]) \(c.day), \(c.year)"
  }

  /// Extracts calendar day-of-month (`1...31`) directly from a `YYYY-MM-DD` string.
  public static func dayOfMonth(_ iso: String) -> Int? {
    let parts = iso.prefix(10).split(separator: "-")
    guard parts.count == 3, let day = Int(parts[2]), (1...31).contains(day) else {
      return nil
    }
    return day
  }
}
