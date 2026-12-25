import Foundation

/// High-level spending lens separating volatile card/discretionary burn from constant bank bills.
public enum SpendingLens: String, Codable, CaseIterable, Identifiable, Sendable {
  case creditCards
  case discretionary
  case allSpend

  public var id: String { rawValue }

  public var label: String {
    switch self {
    case .creditCards: return "Credit Cards"
    case .discretionary: return "Discretionary"
    case .allSpend: return "All Spend"
    }
  }

  public var subtitle: String {
    switch self {
    case .creditCards: return "Combined credit card net spend (refunds netted)"
    case .discretionary: return "Variable spend across all accounts (fixed bills excluded)"
    case .allSpend: return "Fixed bills and discretionary spend combined"
    }
  }
}

/// Account scoping helper supporting individual accounts and multi-account kind groups.
public enum AccountScope: Equatable, Hashable, Sendable {
  case all
  case creditCards
  case bankAccounts
  case account(String)

  public static let creditCardsToken = "__group:credit_cards__"
  public static let bankAccountsToken = "__group:bank_accounts__"

  public init(rawToken: String) {
    switch rawToken {
    case "":
      self = .all
    case Self.creditCardsToken:
      self = .creditCards
    case Self.bankAccountsToken:
      self = .bankAccounts
    default:
      self = .account(rawToken)
    }
  }

  public var rawToken: String {
    switch self {
    case .all: return ""
    case .creditCards: return Self.creditCardsToken
    case .bankAccounts: return Self.bankAccountsToken
    case .account(let id): return id
    }
  }

  public func matches(accountId: String, accountMap: [String: Account]) -> Bool {
    switch self {
    case .all:
      return true
    case .creditCards:
      return accountMap[accountId]?.kind == .credit
    case .bankAccounts:
      guard let kind = accountMap[accountId]?.kind else { return false }
      return kind == .checking || kind == .savings
    case .account(let id):
      return accountId == id
    }
  }

  public func matches(account: Account) -> Bool {
    switch self {
    case .all:
      return true
    case .creditCards:
      return account.kind == .credit
    case .bankAccounts:
      return account.kind == .checking || account.kind == .savings
    case .account(let id):
      return account.id == id
    }
  }
}

public struct MonthlyDiscretionaryPoint: Identifiable, Equatable, Sendable {
  public var id: String { yearMonth }
  public var yearMonth: String
  /// Primary spend metric for the active lens, in exact integer cents.
  public var focusCents: Int64
  /// Variable / non-fixed net spend in the scoped accounts.
  public var discretionaryCents: Int64
  /// Constant / recurring net spend in the scoped accounts.
  public var fixedCents: Int64
  /// Total refund cents netted against spending in this month.
  public var refundCents: Int64
  /// Combined net spend (`discretionaryCents + fixedCents`).
  public var totalCents: Int64
  /// Expense charge count contributing to `focusCents`.
  public var transactionCount: Int
  public var averageChargeCents: Int64
  /// Trailing 3-month rolling average of `focusCents`.
  public var rolling3MCents: Int64
  /// Signed delta against the typical (median) monthly baseline.
  public var deltaFromTypicalCents: Int64?
  public var percentFromTypical: Double?
  /// True when a month is materially elevated (`>= +20%` and `>= $100` above typical).
  public var isSpike: Bool
  /// True when a month is materially quiet (`<= -15%` and `<= -$100` below typical).
  public var isQuiet: Bool
}

public struct DiscretionarySummary: Equatable, Sendable {
  public var lens: SpendingLens
  public var points: [MonthlyDiscretionaryPoint]
  /// Median monthly `focusCents` across complete baseline months.
  public var typicalMonthlyCents: Int64
  /// Mean monthly `focusCents` across complete baseline months.
  public var averageMonthlyCents: Int64
  public var minMonth: MonthlyDiscretionaryPoint?
  public var maxMonth: MonthlyDiscretionaryPoint?
  public var totalFocusCents: Int64
  public var totalFixedCents: Int64
  public var totalDiscretionaryCents: Int64
  public var totalRefundCents: Int64
  public var totalTransactionCount: Int
  public var spikeMonthCount: Int
  public var autoFixedMerchantKeys: Set<String>

  public var latestMonth: MonthlyDiscretionaryPoint? {
    points.last
  }

  public static func empty(lens: SpendingLens = .creditCards) -> DiscretionarySummary {
    DiscretionarySummary(
      lens: lens,
      points: [],
      typicalMonthlyCents: 0,
      averageMonthlyCents: 0,
      minMonth: nil,
      maxMonth: nil,
      totalFocusCents: 0,
      totalFixedCents: 0,
      totalDiscretionaryCents: 0,
      totalRefundCents: 0,
      totalTransactionCount: 0,
      spikeMonthCount: 0,
      autoFixedMerchantKeys: []
    )
  }
}

public struct PaceDayPoint: Identifiable, Equatable, Sendable {
  public var id: Int { day }
  public var day: Int
  /// Cumulative spend through `day` for the target month (`nil` for future days in an in-progress month).
  public var actualCents: Int64?
  /// Median cumulative spend through `day` across prior baseline months.
  public var typicalCents: Int64?
  /// 25th-percentile cumulative spend across prior baseline months.
  public var lowBandCents: Int64?
  /// 75th-percentile cumulative spend across prior baseline months.
  public var highBandCents: Int64?
}

public struct MonthPaceSeries: Equatable, Sendable {
  public var yearMonth: String
  public var asOfDay: Int
  public var daysInMonth: Int
  public var isInProgress: Bool
  public var actualToDateCents: Int64
  public var typicalToDateCents: Int64?
  public var typicalFullMonthCents: Int64?
  public var paceDeltaCents: Int64?
  public var paceDeltaPercent: Double?
  public var baselineMonthCount: Int
  public var points: [PaceDayPoint]
}

public struct MerchantAnomaly: Identifiable, Equatable, Sendable {
  public var id: String { merchant.lowercased() }
  public var merchant: String
  public var monthCents: Int64
  public var typicalMonthlyCents: Int64
  public var deltaCents: Int64
  public var transactionCount: Int
  public var priorActiveMonths: Int
  public var isOneOff: Bool
}

public struct DiscretionaryCharge: Identifiable, Equatable, Sendable {
  public var id: String { transaction.id }
  public var transaction: Transaction
  public var accountName: String
  public var isFixed: Bool
}

public struct DiscretionaryMonthDrivers: Equatable, Sendable {
  public var yearMonth: String
  public var focusCents: Int64
  public var typicalMonthlyCents: Int64?
  public var deltaFromTypicalCents: Int64?
  public var merchantAnomalies: [MerchantAnomaly]
  public var largestCharges: [DiscretionaryCharge]
}

public enum DiscretionaryAnalytics {
  /// Resolves whether a transaction is Fixed or Discretionary using explicit overrides first,
  /// falling back to auto-detected recurring bill merchants.
  public static func effectiveSpendClass(
    for tx: Transaction,
    autoFixedMerchants: Set<String>
  ) -> SpendClass {
    if let override = tx.spendClassOverride {
      return override
    }
    return autoFixedMerchants.contains(tx.cleanMerchant.lowercased()) ? .fixed : .discretionary
  }

  /// Computes auto-detected fixed merchant keys (lowercased) from the full transaction history.
  public static func autoFixedMerchantKeys(from allTransactions: [Transaction]) -> Set<String> {
    let series = LedgerEngine.detectRecurringSeries(transactions: allTransactions)
    return Set(series.map { $0.merchant.lowercased() })
  }

  /// Resolves the effective SpendClass for a detected recurring series, honoring any unanimous override.
  public static func effectiveSpendClass(
    forSeries merchant: String,
    transactions: [Transaction]
  ) -> SpendClass {
    let key = merchant.lowercased()
    let matching = transactions.filter {
      $0.kind == .expense && $0.cleanMerchant.lowercased() == key
    }
    let overrides = Set(matching.compactMap(\.spendClassOverride))
    if overrides.count == 1, let only = overrides.first {
      return only
    }
    return .fixed
  }

  /// Returns transactions in the lens's account scope (excluding income, transfers, and ignored rows).
  public static func scopedSpendingTransactions(
    transactions: [Transaction],
    accounts: [Account],
    lens: SpendingLens,
    yearMonth: String? = nil,
    autoFixedMerchants: Set<String>
  ) -> (allInAccountScope: [Transaction], focusTransactions: [Transaction]) {
    let accountMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })

    let accountScoped = transactions.filter { tx in
      let isExpense = tx.kind == .expense && tx.amountCents < 0
      let isRefund = tx.kind == .refund && tx.amountCents != 0
      guard isExpense || isRefund else { return false }

      if let yearMonth, !yearMonth.isEmpty, tx.yearMonth != yearMonth {
        return false
      }

      if lens == .creditCards {
        guard accountMap[tx.accountId]?.kind == .credit else { return false }
      }
      return true
    }

    let focus: [Transaction]
    switch lens {
    case .creditCards, .allSpend:
      focus = accountScoped
    case .discretionary:
      focus = accountScoped.filter {
        effectiveSpendClass(for: $0, autoFixedMerchants: autoFixedMerchants) == .discretionary
      }
    }

    return (accountScoped, focus)
  }

  /// Builds the full monthly discretionary/credit-card burn summary with median baseline & spike detection.
  public static func buildSummary(
    transactions: [Transaction],
    allHistoryForRecurring: [Transaction]? = nil,
    precomputedAutoFixed: Set<String>? = nil,
    accounts: [Account],
    lens: SpendingLens,
    referenceDateISO: String = DateHelpers.todayISO()
  ) -> DiscretionarySummary {
    let autoFixed = precomputedAutoFixed ?? autoFixedMerchantKeys(from: allHistoryForRecurring ?? transactions)
    let scoped = scopedSpendingTransactions(
      transactions: transactions,
      accounts: accounts,
      lens: lens,
      yearMonth: nil,
      autoFixedMerchants: autoFixed
    )

    struct MonthBucket {
      var fixedExpense: Int64 = 0
      var fixedRefund: Int64 = 0
      var discExpense: Int64 = 0
      var discRefund: Int64 = 0
      var focusTxCount: Int = 0
    }

    var buckets: [String: MonthBucket] = [:]

    for tx in scoped.allInAccountScope {
      let ym = tx.yearMonth
      var b = buckets[ym, default: MonthBucket()]
      let sc = effectiveSpendClass(for: tx, autoFixedMerchants: autoFixed)
      let mag = abs(tx.amountCents)
      if tx.kind == .expense {
        if sc == .fixed {
          b.fixedExpense += mag
        } else {
          b.discExpense += mag
        }
        switch lens {
        case .creditCards, .allSpend:
          b.focusTxCount += 1
        case .discretionary:
          if sc == .discretionary {
            b.focusTxCount += 1
          }
        }
      } else if tx.kind == .refund {
        if sc == .fixed {
          b.fixedRefund += mag
        } else {
          b.discRefund += mag
        }
      }
      buckets[ym] = b
    }

    let sortedMonths = buckets.keys.sorted()

    // Raw per-month figures before baseline comparison
    struct RawMonth {
      let ym: String
      let focus: Int64
      let disc: Int64
      let fixed: Int64
      let refund: Int64
      let total: Int64
      let count: Int
    }

    let rawMonths: [RawMonth] = sortedMonths.map { ym in
      let b = buckets[ym]!
      let netFixed = max(Int64(0), b.fixedExpense - b.fixedRefund)
      let netDisc = max(Int64(0), b.discExpense - b.discRefund)
      let totalRefund: Int64
      let focus: Int64
      switch lens {
      case .creditCards, .allSpend:
        totalRefund = b.fixedRefund + b.discRefund
        focus = max(Int64(0), (b.fixedExpense + b.discExpense) - totalRefund)
      case .discretionary:
        totalRefund = b.discRefund
        focus = netDisc
      }
      let total = max(Int64(0), (b.fixedExpense + b.discExpense) - (b.fixedRefund + b.discRefund))
      return RawMonth(
        ym: ym,
        focus: focus,
        disc: netDisc,
        fixed: netFixed,
        refund: totalRefund,
        total: total,
        count: b.focusTxCount
      )
    }

    // Determine complete baseline months (exclude in-progress current month if >= 2 prior months exist)
    let currentYM = String(referenceDateISO.prefix(7))
    let positiveMonths = rawMonths.filter { $0.focus > 0 }
    let completeBaselineMonths: [RawMonth]
    if let last = positiveMonths.last, last.ym == currentYM, positiveMonths.count >= 3 {
      completeBaselineMonths = Array(positiveMonths.dropLast())
    } else {
      completeBaselineMonths = positiveMonths
    }

    let baselineValues = completeBaselineMonths.map(\.focus).sorted()
    let typicalCents = medianCents(baselineValues)
    let avgCents: Int64 = baselineValues.isEmpty
      ? 0
      : baselineValues.reduce(Int64(0), +) / Int64(baselineValues.count)

    var points: [MonthlyDiscretionaryPoint] = []
    for (idx, raw) in rawMonths.enumerated() {
      let start = max(0, idx - 2)
      let window = rawMonths[start...idx]
      let rolling3M = window.reduce(Int64(0)) { $0 + $1.focus } / Int64(window.count)

      let delta: Int64? = typicalCents > 0 ? (raw.focus - typicalCents) : nil
      let pct: Double? = (typicalCents > 0 && delta != nil)
        ? Double(delta!) / Double(typicalCents)
        : nil

      let isSpike: Bool
      let isQuiet: Bool
      if let d = delta, let p = pct, completeBaselineMonths.count >= 2 {
        isSpike = p >= 0.20 && d >= 10_000
        isQuiet = p <= -0.15 && d <= -10_000
      } else {
        isSpike = false
        isQuiet = false
      }

      points.append(MonthlyDiscretionaryPoint(
        yearMonth: raw.ym,
        focusCents: raw.focus,
        discretionaryCents: raw.disc,
        fixedCents: raw.fixed,
        refundCents: raw.refund,
        totalCents: raw.total,
        transactionCount: raw.count,
        averageChargeCents: raw.count > 0 ? raw.focus / Int64(raw.count) : 0,
        rolling3MCents: rolling3M,
        deltaFromTypicalCents: delta,
        percentFromTypical: pct,
        isSpike: isSpike,
        isQuiet: isQuiet
      ))
    }

    let rangePool = points.filter { pt in
      if let last = points.last, last.yearMonth == currentYM, points.count >= 3, pt.yearMonth == currentYM {
        return false
      }
      return pt.focusCents > 0
    }
    let minPt = rangePool.min(by: { $0.focusCents < $1.focusCents })
    let maxPt = rangePool.max(by: { $0.focusCents < $1.focusCents })

    return DiscretionarySummary(
      lens: lens,
      points: points,
      typicalMonthlyCents: typicalCents,
      averageMonthlyCents: avgCents,
      minMonth: minPt,
      maxMonth: maxPt,
      totalFocusCents: points.reduce(0) { $0 + $1.focusCents },
      totalFixedCents: points.reduce(0) { $0 + $1.fixedCents },
      totalDiscretionaryCents: points.reduce(0) { $0 + $1.discretionaryCents },
      totalRefundCents: points.reduce(0) { $0 + $1.refundCents },
      totalTransactionCount: points.reduce(0) { $0 + $1.transactionCount },
      spikeMonthCount: points.filter(\.isSpike).count,
      autoFixedMerchantKeys: autoFixed
    )
  }

  /// Computes cumulative Day 1...31 spend pace for `targetMonth` compared against prior baseline months.
  public static func buildMonthPace(
    transactions: [Transaction],
    allHistoryForRecurring: [Transaction]? = nil,
    precomputedAutoFixed: Set<String>? = nil,
    accounts: [Account],
    lens: SpendingLens,
    targetMonth: String,
    referenceDateISO: String = DateHelpers.todayISO()
  ) -> MonthPaceSeries? {
    let autoFixed = precomputedAutoFixed ?? autoFixedMerchantKeys(from: allHistoryForRecurring ?? transactions)
    let scoped = scopedSpendingTransactions(
      transactions: transactions,
      accounts: accounts,
      lens: lens,
      yearMonth: nil,
      autoFixedMerchants: autoFixed
    )

    let focusTxs = scoped.focusTransactions
    let byMonth = Dictionary(grouping: focusTxs) { $0.yearMonth }
    guard let targetTxs = byMonth[targetMonth], !targetTxs.isEmpty else {
      return nil
    }

    let totalDays = daysInYearMonth(targetMonth)
    let currentYM = String(referenceDateISO.prefix(7))
    let isInProgress = targetMonth == currentYM
    let lastTxDay = targetTxs.compactMap { DateHelpers.dayOfMonth($0.postedDate) }.max() ?? 1
    let refDay = DateHelpers.dayOfMonth(referenceDateISO) ?? lastTxDay
    let asOfDay: Int = isInProgress
      ? min(totalDays, max(lastTxDay, refDay))
      : totalDays

    // Daily net deltas for target month
    var targetDaily = Array(repeating: Int64(0), count: totalDays + 1)
    for tx in targetTxs {
      guard let day = DateHelpers.dayOfMonth(tx.postedDate) else { continue }
      let clamped = min(day, totalDays)
      if tx.kind == .expense {
        targetDaily[clamped] += abs(tx.amountCents)
      } else if tx.kind == .refund {
        targetDaily[clamped] -= abs(tx.amountCents)
      }
    }

    var targetCumulative = Array(repeating: Int64(0), count: totalDays + 1)
    var running: Int64 = 0
    for d in 1...totalDays {
      running = max(Int64(0), running + targetDaily[d])
      targetCumulative[d] = running
    }

    // Baseline months: prefer months strictly before targetMonth; fallback to all other months
    let priorMonths = byMonth.keys.filter { $0 < targetMonth }.sorted()
    let baselineKeys: [String]
    if !priorMonths.isEmpty {
      baselineKeys = priorMonths
    } else {
      baselineKeys = byMonth.keys.filter { $0 != targetMonth && $0 != currentYM }.sorted()
    }

    var baselineCurves: [[Int64]] = []
    for ym in baselineKeys {
      guard let txs = byMonth[ym], !txs.isEmpty else { continue }
      var daily = Array(repeating: Int64(0), count: 32)
      for tx in txs {
        guard let day = DateHelpers.dayOfMonth(tx.postedDate) else { continue }
        if tx.kind == .expense {
          daily[day] += abs(tx.amountCents)
        } else if tx.kind == .refund {
          daily[day] -= abs(tx.amountCents)
        }
      }
      var cum = Array(repeating: Int64(0), count: totalDays + 1)
      var acc: Int64 = 0
      for d in 1...totalDays {
        acc = max(Int64(0), acc + daily[d])
        cum[d] = acc
      }
      if acc > 0 {
        baselineCurves.append(cum)
      }
    }

    var points: [PaceDayPoint] = []
    for d in 1...totalDays {
      let actual: Int64? = d <= asOfDay ? targetCumulative[d] : nil
      let typical: Int64?
      let lowBand: Int64?
      let highBand: Int64?

      if !baselineCurves.isEmpty {
        let vals = baselineCurves.map { $0[d] }.sorted()
        typical = medianCents(vals)
        lowBand = percentileCents(vals, p: 0.25)
        highBand = percentileCents(vals, p: 0.75)
      } else {
        typical = nil
        lowBand = nil
        highBand = nil
      }

      points.append(PaceDayPoint(
        day: d,
        actualCents: actual,
        typicalCents: typical,
        lowBandCents: lowBand,
        highBandCents: highBand
      ))
    }

    let actualToDate = targetCumulative[asOfDay]
    let typicalToDate = points[asOfDay - 1].typicalCents
    let typicalFull = points.last?.typicalCents
    let paceDelta = typicalToDate.map { actualToDate - $0 }
    let pacePct: Double? = {
      guard let typ = typicalToDate, typ > 0, let d = paceDelta else { return nil }
      return Double(d) / Double(typ)
    }()

    return MonthPaceSeries(
      yearMonth: targetMonth,
      asOfDay: asOfDay,
      daysInMonth: totalDays,
      isInProgress: isInProgress,
      actualToDateCents: actualToDate,
      typicalToDateCents: typicalToDate,
      typicalFullMonthCents: typicalFull,
      paceDeltaCents: paceDelta,
      paceDeltaPercent: pacePct,
      baselineMonthCount: baselineCurves.count,
      points: points
    )
  }

  /// Explains why `targetMonth` was high or low via merchants-above-typical and largest single charges.
  public static func monthDrivers(
    transactions: [Transaction],
    allHistoryForRecurring: [Transaction]? = nil,
    precomputedAutoFixed: Set<String>? = nil,
    precomputedSummary: DiscretionarySummary? = nil,
    accounts: [Account],
    lens: SpendingLens,
    targetMonth: String,
    maxItems: Int = 8,
    referenceDateISO: String = DateHelpers.todayISO()
  ) -> DiscretionaryMonthDrivers? {
    let autoFixed = precomputedAutoFixed
      ?? precomputedSummary?.autoFixedMerchantKeys
      ?? autoFixedMerchantKeys(from: allHistoryForRecurring ?? transactions)
    let summary = precomputedSummary ?? buildSummary(
      transactions: transactions,
      precomputedAutoFixed: autoFixed,
      accounts: accounts,
      lens: lens,
      referenceDateISO: referenceDateISO
    )

    guard let monthPt = summary.points.first(where: { $0.yearMonth == targetMonth }) else {
      return nil
    }

    let scoped = scopedSpendingTransactions(
      transactions: transactions,
      accounts: accounts,
      lens: lens,
      yearMonth: nil,
      autoFixedMerchants: autoFixed
    )

    let focusTxs = scoped.focusTransactions
    let targetTxs = focusTxs.filter { $0.yearMonth == targetMonth }
    let priorTxs = focusTxs.filter { $0.yearMonth != targetMonth }
    let priorMonthCount = Set(priorTxs.map(\.yearMonth)).count

    // Aggregate target month by merchant
    var targetByMerchant: [String: (display: String, cents: Int64, count: Int)] = [:]
    for tx in targetTxs {
      let key = tx.cleanMerchant.lowercased()
      var e = targetByMerchant[key, default: (tx.cleanMerchant, 0, 0)]
      if tx.kind == .expense {
        e.cents += abs(tx.amountCents)
        e.count += 1
      } else if tx.kind == .refund {
        e.cents -= abs(tx.amountCents)
      }
      targetByMerchant[key] = e
    }

    // Aggregate prior months by merchant
    var priorByMerchant: [String: (totalCents: Int64, activeMonths: Set<String>)] = [:]
    for tx in priorTxs {
      let key = tx.cleanMerchant.lowercased()
      var e = priorByMerchant[key, default: (0, [])]
      if tx.kind == .expense {
        e.totalCents += abs(tx.amountCents)
        e.activeMonths.insert(tx.yearMonth)
      } else if tx.kind == .refund {
        e.totalCents -= abs(tx.amountCents)
      }
      priorByMerchant[key] = e
    }

    let anomalies: [MerchantAnomaly] = targetByMerchant.compactMap { key, val in
      guard val.cents > 0 else { return nil }
      let prior = priorByMerchant[key]
      let priorTotal = max(Int64(0), prior?.totalCents ?? 0)
      let priorActive = prior?.activeMonths.count ?? 0
      let typicalForMerchant: Int64 = priorMonthCount > 0
        ? priorTotal / Int64(priorMonthCount)
        : 0
      let delta = val.cents - typicalForMerchant
      return MerchantAnomaly(
        merchant: val.display,
        monthCents: val.cents,
        typicalMonthlyCents: typicalForMerchant,
        deltaCents: delta,
        transactionCount: val.count,
        priorActiveMonths: priorActive,
        isOneOff: priorMonthCount >= 2 && priorActive == 0
      )
    }
    .sorted { lhs, rhs in
      if lhs.deltaCents != rhs.deltaCents { return lhs.deltaCents > rhs.deltaCents }
      return lhs.monthCents > rhs.monthCents
    }

    let accountMap = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
    let largestCharges: [DiscretionaryCharge] = targetTxs
      .filter { $0.kind == .expense && $0.amountCents < 0 }
      .sorted { abs($0.amountCents) > abs($1.amountCents) }
      .prefix(maxItems)
      .map { tx in
        DiscretionaryCharge(
          transaction: tx,
          accountName: accountMap[tx.accountId]?.name ?? "Account",
          isFixed: effectiveSpendClass(for: tx, autoFixedMerchants: autoFixed) == .fixed
        )
      }

    return DiscretionaryMonthDrivers(
      yearMonth: targetMonth,
      focusCents: monthPt.focusCents,
      typicalMonthlyCents: summary.typicalMonthlyCents > 0 ? summary.typicalMonthlyCents : nil,
      deltaFromTypicalCents: monthPt.deltaFromTypicalCents,
      merchantAnomalies: Array(anomalies.prefix(maxItems)),
      largestCharges: largestCharges
    )
  }

  /// Merchant breakdown scoped to the active `SpendingLens` and optional `yearMonth`, with refunds netted.
  public static func merchantBreakdown(
    transactions: [Transaction],
    allHistoryForRecurring: [Transaction]? = nil,
    precomputedAutoFixed: Set<String>? = nil,
    accounts: [Account],
    lens: SpendingLens,
    yearMonth: String? = nil,
    maxMerchants: Int = 11
  ) -> [MerchantSpend] {
    let autoFixed = precomputedAutoFixed ?? autoFixedMerchantKeys(from: allHistoryForRecurring ?? transactions)
    let scoped = scopedSpendingTransactions(
      transactions: transactions,
      accounts: accounts,
      lens: lens,
      yearMonth: yearMonth,
      autoFixedMerchants: autoFixed
    )
    return LedgerEngine.merchantBreakdown(
      transactions: scoped.focusTransactions,
      yearMonth: yearMonth,
      maxMerchants: maxMerchants
    )
  }

  // MARK: - Math & Calendar Helpers

  public static func medianCents(_ sortedValues: [Int64]) -> Int64 {
    guard !sortedValues.isEmpty else { return 0 }
    let n = sortedValues.count
    if n % 2 == 1 {
      return sortedValues[n / 2]
    }
    return (sortedValues[n / 2 - 1] + sortedValues[n / 2]) / 2
  }

  public static func percentileCents(_ sortedValues: [Int64], p: Double) -> Int64 {
    guard !sortedValues.isEmpty else { return 0 }
    if sortedValues.count == 1 { return sortedValues[0] }
    let clamped = min(1.0, max(0.0, p))
    let pos = clamped * Double(sortedValues.count - 1)
    let lo = Int(floor(pos))
    let hi = Int(ceil(pos))
    if lo == hi { return sortedValues[lo] }
    let frac = pos - Double(lo)
    let interp = Double(sortedValues[lo]) + frac * Double(sortedValues[hi] - sortedValues[lo])
    return Int64(interp.rounded())
  }

  public static func daysInYearMonth(_ yearMonth: String) -> Int {
    let parts = yearMonth.split(separator: "-")
    guard parts.count == 2, let year = Int(parts[0]), let month = Int(parts[1]) else {
      return 30
    }
    var comps = DateComponents()
    comps.year = year
    comps.month = month
    comps.day = 1
    guard let date = DateHelpers.utcCalendar.date(from: comps),
          let range = DateHelpers.utcCalendar.range(of: .day, in: .month, for: date) else {
      return 30
    }
    return range.count
  }
}
