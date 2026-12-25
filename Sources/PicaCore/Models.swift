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

public enum CategoryGroup: String, Codable, CaseIterable, Identifiable, Sendable {
  case essentials
  case discretionary
  case income
  case savings

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .essentials: return "Essentials"
    case .discretionary: return "Discretionary"
    case .income: return "Income"
    case .savings: return "Savings"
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
  public var categoryHintColumn: String?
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
    categoryHintColumn: String? = nil,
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
    self.categoryHintColumn = categoryHintColumn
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
  public var categoryId: String?
  public var kind: TransactionKind
  public var transferPairId: String?
  public var dedupeKey: String
  public var notes: String?
  public var isReviewed: Bool

  public init(
    id: String = UUID().uuidString,
    accountId: String,
    importBatchId: String,
    postedDate: String,
    amountCents: Int64,
    rawDescription: String,
    cleanMerchant: String,
    categoryId: String? = nil,
    kind: TransactionKind,
    transferPairId: String? = nil,
    dedupeKey: String,
    notes: String? = nil,
    isReviewed: Bool = false
  ) {
    self.id = id
    self.accountId = accountId
    self.importBatchId = importBatchId
    self.postedDate = postedDate
    self.amountCents = amountCents
    self.rawDescription = rawDescription
    self.cleanMerchant = cleanMerchant
    self.categoryId = categoryId
    self.kind = kind
    self.transferPairId = transferPairId
    self.dedupeKey = dedupeKey
    self.notes = notes
    self.isReviewed = isReviewed
  }

  public var yearMonth: String {
    String(postedDate.prefix(7))
  }
}

public struct Category: Identifiable, Codable, Equatable, Sendable {
  public var id: String
  public var name: String
  public var group: CategoryGroup
  public var colorHex: String
  public var monthlyBudgetCents: Int64?
  public var isSystem: Bool

  public init(
    id: String = UUID().uuidString,
    name: String,
    group: CategoryGroup,
    colorHex: String,
    monthlyBudgetCents: Int64? = nil,
    isSystem: Bool = false
  ) {
    self.id = id
    self.name = name
    self.group = group
    self.colorHex = colorHex
    self.monthlyBudgetCents = monthlyBudgetCents
    self.isSystem = isSystem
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
  public var setCategoryId: String?
  public var setKind: TransactionKind?

  public init(
    id: String = UUID().uuidString,
    priority: Int = 100,
    matchType: RuleMatchType = .contains,
    pattern: String,
    accountFilter: String? = nil,
    amountSignFilter: AmountSignFilter? = nil,
    setMerchant: String? = nil,
    setCategoryId: String? = nil,
    setKind: TransactionKind? = nil
  ) {
    self.id = id
    self.priority = priority
    self.matchType = matchType
    self.pattern = pattern
    self.accountFilter = accountFilter
    self.amountSignFilter = amountSignFilter
    self.setMerchant = setMerchant
    self.setCategoryId = setCategoryId
    self.setKind = setKind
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
  public var categoryId: String?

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

public struct CategorySpend: Identifiable, Equatable, Sendable {
  public var id: String { category?.id ?? "__uncategorized__" }
  public var category: Category?
  public var amountCents: Int64
  public var transactionCount: Int
  public var share: Double

  public var displayName: String { category?.name ?? "Uncategorized" }
  public var colorHex: String { category?.colorHex ?? "#8E8E93" }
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

public enum DefaultCategories {
  public static let all: [Category] = [
    Category(id: "cat-housing", name: "Housing", group: .essentials, colorHex: "#4F6D7A", isSystem: true),
    Category(id: "cat-groceries", name: "Groceries", group: .essentials, colorHex: "#3A7D5C", isSystem: true),
    Category(id: "cat-utilities", name: "Utilities & Internet", group: .essentials, colorHex: "#5B8FA8", isSystem: true),
    Category(id: "cat-transport", name: "Transport & Gas", group: .essentials, colorHex: "#7A6F9B", isSystem: true),
    Category(id: "cat-health", name: "Health & Medical", group: .essentials, colorHex: "#C06C84", isSystem: true),
    Category(id: "cat-dining", name: "Dining & Coffee", group: .discretionary, colorHex: "#D97736", isSystem: true),
    Category(id: "cat-shopping", name: "Shopping", group: .discretionary, colorHex: "#C85A32", isSystem: true),
    Category(id: "cat-subscriptions", name: "Subscriptions", group: .discretionary, colorHex: "#6D597A", isSystem: true),
    Category(id: "cat-entertainment", name: "Entertainment", group: .discretionary, colorHex: "#E09F3E", isSystem: true),
    Category(id: "cat-travel", name: "Travel", group: .discretionary, colorHex: "#2A9D8F", isSystem: true),
    Category(id: "cat-fees", name: "Fees & Interest", group: .discretionary, colorHex: "#B54848", isSystem: true),
    Category(id: "cat-income-salary", name: "Paycheck", group: .income, colorHex: "#2D8A68", isSystem: true),
    Category(id: "cat-income-other", name: "Other Income", group: .income, colorHex: "#52B788", isSystem: true),
    Category(id: "cat-savings", name: "Savings & Investing", group: .savings, colorHex: "#3D5A80", isSystem: true),
  ]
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

  public static func parseISODate(_ iso: String) -> Date? {
    let f = DateFormatter()
    f.locale = posixLocale
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = "yyyy-MM-dd"
    f.isLenient = false
    return f.date(from: String(iso.prefix(10)))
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
    guard let a = parseISODate(isoA), let b = parseISODate(isoB) else { return nil }
    return utcCalendar.dateComponents([.day], from: a, to: b).day
  }

  public static func addDays(_ iso: String, _ days: Int) -> String {
    guard let d = parseISODate(iso),
          let next = utcCalendar.date(byAdding: .day, value: days, to: d) else {
      return iso
    }
    return formatISO(next)
  }

  public static func monthLabel(_ yearMonth: String) -> String {
    let f = DateFormatter()
    f.locale = posixLocale
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = "yyyy-MM"
    guard let date = f.date(from: yearMonth) else { return yearMonth }

    let out = DateFormatter()
    out.locale = Locale.current
    out.timeZone = TimeZone(secondsFromGMT: 0)
    out.dateFormat = "MMM yy"
    return out.string(from: date)
  }

  public static func shortDateLabel(_ iso: String) -> String {
    guard let date = parseISODate(iso) else { return iso }
    let out = DateFormatter()
    out.locale = Locale.current
    out.timeZone = TimeZone(secondsFromGMT: 0)
    out.dateFormat = "MMM d, yyyy"
    return out.string(from: date)
  }
}
