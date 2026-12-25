import Foundation

public enum SnapshotSourceKind: String, Codable, CaseIterable, Identifiable, Sendable {
  case manual
  case fidelityBalances = "fidelity_balances"
  case pdfStatement = "pdf_statement"

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .manual: return "Manual Check-in"
    case .fidelityBalances: return "Fidelity Balances CSV"
    case .pdfStatement: return "PDF Statement"
    }
  }
}

public struct AccountSnapshot: Identifiable, Codable, Equatable, Sendable {
  public var id: String
  public var accountId: String
  /// Calendar date in `YYYY-MM-DD` format (timezone-independent).
  public var asOfDate: String
  /// Positive for asset balances; negative for credit card balances owed.
  public var balanceCents: Int64
  public var cashCents: Int64?
  public var investmentCents: Int64?
  public var sourceFilename: String?
  public var sourceKind: SnapshotSourceKind
  public var createdAt: String

  public init(
    id: String = UUID().uuidString,
    accountId: String,
    asOfDate: String,
    balanceCents: Int64,
    cashCents: Int64? = nil,
    investmentCents: Int64? = nil,
    sourceFilename: String? = nil,
    sourceKind: SnapshotSourceKind = .manual,
    createdAt: String = DateHelpers.isoTimestampNow()
  ) {
    self.id = id
    self.accountId = accountId
    self.asOfDate = asOfDate
    self.balanceCents = balanceCents
    self.cashCents = cashCents
    self.investmentCents = investmentCents
    self.sourceFilename = sourceFilename
    self.sourceKind = sourceKind
    self.createdAt = createdAt
  }

  public var yearMonth: String {
    String(asOfDate.prefix(7))
  }
}

public struct BalanceSnapshotLine: Identifiable, Equatable, Sendable {
  public var id: String { label }
  public var label: String
  public var balanceCents: Int64
  public var dayChangeCents: Int64?
}

public struct BalanceSnapshotPreview: Equatable, Sendable {
  public var sourceFilename: String
  public var fileSha256: String
  /// Optional account identifier extracted from filename (e.g., `Balances_for_Account_<id>.csv`).
  public var accountHint: String?
  public var asOfDate: String
  public var totalBalanceCents: Int64
  public var cashCents: Int64?
  public var investmentCents: Int64?
  public var dayChangeCents: Int64?
  public var lines: [BalanceSnapshotLine]
}

public struct BalanceTrendPoint: Identifiable, Equatable, Sendable {
  public var id: String { asOfDate }
  public var asOfDate: String
  public var totalCents: Int64
  public var cashCents: Int64
  public var investmentCents: Int64
  public var debtCents: Int64
  public var perAccountCents: [String: Int64]
}

public struct AccountLatestBalance: Identifiable, Equatable, Sendable {
  public var id: String { account.id }
  public var account: Account
  public var latest: AccountSnapshot
  public var previous: AccountSnapshot?

  public var deltaCents: Int64? {
    guard let previous else { return nil }
    return latest.balanceCents - previous.balanceCents
  }
}

public struct AccountFlowPoint: Identifiable, Equatable, Sendable {
  public var id: String { "\(accountId)|\(yearMonth)" }
  public var accountId: String
  public var accountName: String
  public var yearMonth: String
  public var monthlyNetCents: Int64
  public var cumulativeNetCents: Int64
}

public enum BalanceSnapshotEngine {
  /// Detects Fidelity's point-in-time `Balances_for_Account_*.csv` key-value export format.
  public static func isFidelityBalancesCSV(headers: [String], rows: [[String]]) -> Bool {
    let normHeaders = headers.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
    guard normHeaders.count >= 2 else { return false }
    let hasBlankFirst = normHeaders[0].isEmpty
    let hasBalanceCol = normHeaders.contains("balance")
    let hasTotalRow = rows.contains { row in
      guard let first = row.first?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) else {
        return false
      }
      return first == "total account value"
    }
    return hasBlankFirst && hasBalanceCol && hasTotalRow
  }

  public static func isFidelityBalancesCSV(data: Data) -> Bool {
    guard let parsed = try? CSVParser.parse(data: data, skipRows: 0) else { return false }
    return isFidelityBalancesCSV(headers: parsed.headers, rows: parsed.rows)
  }

  public static func previewFidelityBalances(
    data: Data,
    sourceFilename: String
  ) throws -> BalanceSnapshotPreview {
    let sha = CSVParser.sha256Hex(of: data)
    let text = try CSVParser.decodeText(from: data)
    let parsed = try CSVParser.parse(string: text, skipRows: 0)

    guard isFidelityBalancesCSV(headers: parsed.headers, rows: parsed.rows) else {
      throw CSVError.invalidColumnMapping("File does not match Fidelity Balances CSV format.")
    }

    let normHeaders = parsed.headers.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
    let balanceIdx = normHeaders.firstIndex(of: "balance") ?? 1
    let dayChangeIdx = normHeaders.firstIndex(where: { $0.contains("day change") })

    var totalCents: Int64?
    var cashCents: Int64?
    var investmentCents: Int64?
    var dayChangeCents: Int64?
    var lines: [BalanceSnapshotLine] = []
    var footerDate: String?

    for row in parsed.rows {
      let label = row.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      if label.isEmpty { continue }

      let lower = label.lowercased()
      if lower.hasPrefix("date downloaded") {
        footerDate = parseFidelityDownloadedDate(label)
        continue
      }

      // Skip legal disclaimers / footnotes (long sentences or quoted paragraphs).
      if label.count > 72 || lower.contains("fidelity") || lower.contains("sipc") || lower.contains("spreadsheet") {
        continue
      }

      let rawBalance = balanceIdx < row.count ? row[balanceIdx].trimmingCharacters(in: .whitespacesAndNewlines) : ""
      guard !rawBalance.isEmpty, let parsedBalance = MoneyFormatter.parseCents(rawBalance) else {
        continue
      }

      let parsedChange: Int64? = dayChangeIdx.flatMap { idx in
        guard idx < row.count else { return nil }
        let raw = row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? nil : MoneyFormatter.parseCents(raw)
      }

      lines.append(BalanceSnapshotLine(
        label: label,
        balanceCents: parsedBalance,
        dayChangeCents: parsedChange
      ))

      if lower == "total account value" {
        totalCents = parsedBalance
        dayChangeCents = parsedChange
      } else if lower == "cash and credits" {
        cashCents = parsedBalance
      } else if lower == "value of your investments" {
        investmentCents = parsedBalance
      }
    }

    guard let resolvedTotal = totalCents else {
      throw CSVError.invalidColumnMapping("Could not find 'Total account value' in Fidelity Balances CSV.")
    }

    let asOfDate = footerDate ?? DateHelpers.todayISO()
    let accountHint = extractAccountHint(from: sourceFilename)

    return BalanceSnapshotPreview(
      sourceFilename: sourceFilename,
      fileSha256: sha,
      accountHint: accountHint,
      asOfDate: asOfDate,
      totalBalanceCents: resolvedTotal,
      cashCents: cashCents,
      investmentCents: investmentCents,
      dayChangeCents: dayChangeCents,
      lines: lines
    )
  }

  /// Extracts a short trailing account identifier from `Balances_for_Account_<id>.csv`.
  public static func extractAccountHint(from filename: String) -> String? {
    let stem = (filename as NSString).deletingPathExtension
    guard let regex = try? NSRegularExpression(
      pattern: #"Balances_for_Account_([A-Za-z0-9]+)"#,
      options: [.caseInsensitive]
    ) else { return nil }
    let range = NSRange(stem.startIndex..., in: stem)
    guard let match = regex.firstMatch(in: stem, range: range),
          let idRange = Range(match.range(at: 1), in: stem) else { return nil }
    return String(stem[idRange])
  }

  private static func parseFidelityDownloadedDate(_ line: String) -> String? {
    guard let regex = try? NSRegularExpression(pattern: #"(\d{1,2}/\d{1,2}/\d{4})"#) else {
      return nil
    }
    let range = NSRange(line.startIndex..., in: line)
    guard let match = regex.firstMatch(in: line, range: range),
          let dateRange = Range(match.range(at: 1), in: line) else { return nil }
    return DateHelpers.parseBankDate(String(line[dateRange]), preferredFormat: "M/d/yyyy")
  }

  /// Builds a date-ordered net worth & allocation curve by carrying forward each account's latest known balance.
  public static func buildTrendSeries(
    snapshots: [AccountSnapshot],
    accounts: [Account]
  ) -> [BalanceTrendPoint] {
    guard !snapshots.isEmpty else { return [] }
    let accountMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
    let validSnapshots = snapshots.filter { accountMap[$0.accountId] != nil }
    guard !validSnapshots.isEmpty else { return [] }

    let byDate = Dictionary(grouping: validSnapshots, by: \.asOfDate)
    let sortedDates = byDate.keys.sorted()

    var latestByAccount: [String: AccountSnapshot] = [:]
    var points: [BalanceTrendPoint] = []

    for date in sortedDates {
      for snap in byDate[date] ?? [] {
        latestByAccount[snap.accountId] = snap
      }

      var total: Int64 = 0
      var cash: Int64 = 0
      var investments: Int64 = 0
      var debt: Int64 = 0
      var perAccount: [String: Int64] = [:]

      for (acctId, snap) in latestByAccount {
        guard let acct = accountMap[acctId] else { continue }
        perAccount[acctId] = snap.balanceCents
        total += snap.balanceCents

        switch acct.kind {
        case .checking, .savings:
          cash += snap.balanceCents
        case .credit:
          debt += snap.balanceCents
        case .investment:
          if let c = snap.cashCents, let inv = snap.investmentCents {
            cash += c
            investments += inv
          } else {
            investments += snap.balanceCents
          }
        }
      }

      points.append(BalanceTrendPoint(
        asOfDate: date,
        totalCents: total,
        cashCents: cash,
        investmentCents: investments,
        debtCents: debt,
        perAccountCents: perAccount
      ))
    }

    return points
  }

  public static func latestBalances(
    snapshots: [AccountSnapshot],
    accounts: [Account]
  ) -> [AccountLatestBalance] {
    let grouped = Dictionary(grouping: snapshots, by: \.accountId)
    return accounts.compactMap { account in
      guard let list = grouped[account.id]?.sorted(by: {
        if $0.asOfDate != $1.asOfDate { return $0.asOfDate > $1.asOfDate }
        return $0.createdAt > $1.createdAt
      }), let latest = list.first else {
        return nil
      }
      let previous = list.count > 1 ? list[1] : nil
      return AccountLatestBalance(account: account, latest: latest, previous: previous)
    }
    .sorted { $0.latest.balanceCents > $1.latest.balanceCents }
  }

  /// Computes cumulative monthly net cash flow per account so users can see
  /// cross-account balance movement even before entering starting balances.
  public static func cumulativeFlowSeries(
    transactions: [Transaction],
    accounts: [Account]
  ) -> [AccountFlowPoint] {
    let months = Array(Set(transactions.map(\.yearMonth))).sorted()
    guard !months.isEmpty else { return [] }

    var monthlyNetByAccount: [String: [String: Int64]] = [:]
    for tx in transactions where tx.kind != .ignored {
      monthlyNetByAccount[tx.accountId, default: [:]][tx.yearMonth, default: 0] += tx.amountCents
    }

    var points: [AccountFlowPoint] = []
    for account in accounts {
      guard let map = monthlyNetByAccount[account.id], !map.isEmpty else { continue }
      var running: Int64 = 0
      for month in months {
        let delta = map[month] ?? 0
        running += delta
        points.append(AccountFlowPoint(
          accountId: account.id,
          accountName: account.name,
          yearMonth: month,
          monthlyNetCents: delta,
          cumulativeNetCents: running
        ))
      }
    }
    return points
  }
}
