import Charts
import PicaCore
import SwiftUI

private enum SpendingChartMode: String, CaseIterable, Identifiable {
  case monthly = "Monthly"
  case fixedVsVariable = "Fixed vs. Variable"
  case pace = "Month Pace"

  var id: String { rawValue }
}

private enum DriverTab: String, CaseIterable, Identifiable {
  case overTypical = "Over Typical"
  case largestCharges = "Biggest Charges"

  var id: String { rawValue }
}

private enum MerchantDisplayMode: String, CaseIterable, Identifiable {
  case list = "List"
  case donut = "Donut"

  var id: String { rawValue }
}

private struct SpendingCacheKey: Equatable {
  let dataRevision: Int
  let accountFilter: String
  let selectedYear: String
  let selectedMonth: String
  let lens: SpendingLens
}

private struct SpendingDerivedData {
  let summary: DiscretionarySummary
  let pointsByMonth: [String: MonthlyDiscretionaryPoint]
  let lockedMonthKey: String?
  let lockedMonthPoint: MonthlyDiscretionaryPoint?
  let pace: MonthPaceSeries?
  let paceByDay: [Int: PaceDayPoint]
  let drivers: DiscretionaryMonthDrivers?
  let merchants: [MerchantSpend]
  let merchantsById: [String: MerchantSpend]
  let totalMerchantSpent: Int64
  let maxMerchantAmount: Int64

  static let empty = SpendingDerivedData(
    summary: .empty(),
    pointsByMonth: [:],
    lockedMonthKey: nil,
    lockedMonthPoint: nil,
    pace: nil,
    paceByDay: [:],
    drivers: nil,
    merchants: [],
    merchantsById: [:],
    totalMerchantSpent: 0,
    maxMerchantAmount: 1
  )
}

struct SpendingView: View {
  @Bindable var state: AppState
  @State private var chartMode: SpendingChartMode = .monthly
  @State private var driverTab: DriverTab = .overTypical
  @State private var merchantDisplay: MerchantDisplayMode = .list
  @State private var hoveredMonth: String?
  @State private var hoveredPaceDay: Int?
  @State private var hoveredMerchantId: String?
  @State private var derived: SpendingDerivedData = .empty

  @Namespace private var lensTabNS
  @Namespace private var chartTabNS
  @Namespace private var driverTabNS
  @Namespace private var merchantTabNS
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var cacheKey: SpendingCacheKey {
    SpendingCacheKey(
      dataRevision: state.dataRevision,
      accountFilter: state.accountFilter,
      selectedYear: state.selectedYear,
      selectedMonth: state.selectedMonth,
      lens: state.resolvedSpendingLens
    )
  }

  private var summary: DiscretionarySummary {
    derived.summary
  }

  private var availableLenses: [SpendingLens] {
    state.hasCreditCardAccounts
      ? [.creditCards, .discretionary, .allSpend]
      : [.discretionary, .allSpend]
  }

  private var lensBinding: Binding<SpendingLens> {
    Binding(
      get: { state.resolvedSpendingLens },
      set: { newLens in
        withAnimation(editorialMotion(.spring(duration: 0.24, bounce: 0.14), reduceMotion: reduceMotion)) {
          hoveredMonth = nil
          hoveredPaceDay = nil
          hoveredMerchantId = nil
          state.selectSpendingLens(newLens)
        }
      }
    )
  }

  /// O(1) lookup for hero preview (hovered bar -> locked/selected month -> latest month).
  private var activeMonthPoint: MonthlyDiscretionaryPoint? {
    if let hoveredMonth, let pt = derived.pointsByMonth[hoveredMonth] {
      return pt
    }
    return derived.lockedMonthPoint
  }

  private var activeMerchant: MerchantSpend? {
    guard let hoveredMerchantId else { return nil }
    return derived.merchantsById[hoveredMerchantId]
  }

  private var heroGlowColor: Color {
    if let locked = derived.lockedMonthPoint {
      if locked.isSpike { return AppTheme.expenseColor }
      if locked.isQuiet { return AppTheme.incomeColor }
    }
    return state.resolvedSpendingLens == .allSpend ? AppTheme.neutralAccent : AppTheme.expenseColor
  }

  var body: some View {
    ZStack {
      EditorialCanvas(
        primaryGlow: heroGlowColor,
        secondaryGlow: AppTheme.neutralAccent,
        glowX: 0.26
      )

      ScrollView {
        VStack(alignment: .leading, spacing: 28) {
          heroSection

          if summary.points.isEmpty {
            emptyState
          } else {
            chartSection
            lowerEditorialColumns
          }
        }
        .padding(.horizontal, 36)
        .padding(.top, 26)
        .padding(.bottom, 52)
        .frame(maxWidth: 1120, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
      }
      .scrollEdgeEffectStyle(.soft, for: .top)
    }
    .onAppear(perform: recomputeDerived)
    .onChange(of: cacheKey) { _, _ in recomputeDerived() }
  }

  private func recomputeDerived() {
    let lens = state.resolvedSpendingLens
    let filtered = state.accountFilteredTransactions
    let accounts = state.accounts
    let autoFixed = state.autoFixedMerchantKeys

    let summary = DiscretionaryAnalytics.buildSummary(
      transactions: filtered,
      precomputedAutoFixed: autoFixed,
      accounts: accounts,
      lens: lens
    )
    let pointsByMonth = Dictionary(uniqueKeysWithValues: summary.points.map { ($0.yearMonth, $0) })

    let lockedPoint: MonthlyDiscretionaryPoint?
    if !state.selectedMonth.isEmpty, let matched = pointsByMonth[state.selectedMonth] {
      lockedPoint = matched
    } else {
      lockedPoint = summary.latestMonth
    }
    let lockedKey = lockedPoint?.yearMonth

    let pace: MonthPaceSeries? = lockedKey.flatMap { ym in
      DiscretionaryAnalytics.buildMonthPace(
        transactions: filtered,
        precomputedAutoFixed: autoFixed,
        accounts: accounts,
        lens: lens,
        targetMonth: ym
      )
    }
    let paceByDay = Dictionary(uniqueKeysWithValues: (pace?.points ?? []).map { ($0.day, $0) })

    let drivers: DiscretionaryMonthDrivers? = lockedKey.flatMap { ym in
      DiscretionaryAnalytics.monthDrivers(
        transactions: filtered,
        precomputedAutoFixed: autoFixed,
        precomputedSummary: summary,
        accounts: accounts,
        lens: lens,
        targetMonth: ym
      )
    }

    let merchants = DiscretionaryAnalytics.merchantBreakdown(
      transactions: filtered,
      precomputedAutoFixed: autoFixed,
      accounts: accounts,
      lens: lens,
      yearMonth: state.selectedMonth.isEmpty ? nil : state.selectedMonth
    )
    let merchantsById = Dictionary(uniqueKeysWithValues: merchants.map { ($0.id, $0) })

    derived = SpendingDerivedData(
      summary: summary,
      pointsByMonth: pointsByMonth,
      lockedMonthKey: lockedKey,
      lockedMonthPoint: lockedPoint,
      pace: pace,
      paceByDay: paceByDay,
      drivers: drivers,
      merchants: merchants,
      merchantsById: merchantsById,
      totalMerchantSpent: merchants.reduce(0) { $0 + $1.amountCents },
      maxMerchantAmount: merchants.map(\.amountCents).max() ?? 1
    )

    if let hm = hoveredMonth, pointsByMonth[hm] == nil {
      hoveredMonth = nil
    }
    if let hMid = hoveredMerchantId, merchantsById[hMid] == nil {
      hoveredMerchantId = nil
    }
  }

  // MARK: - Hero Band

  private var heroSection: some View {
    VStack(alignment: .leading, spacing: 11) {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
          heroPrimaryFigure
          Spacer(minLength: 12)
          lensSwitcher
        }

        VStack(alignment: .leading, spacing: 12) {
          lensSwitcher
          heroPrimaryFigure
        }
      }

      heroMetaLine
    }
  }

  private var lensSwitcher: some View {
    EditorialSlidingTabs(
      options: availableLenses,
      selection: lensBinding,
      label: { $0.label },
      namespace: lensTabNS,
      idPrefix: "spendingLens"
    )
  }

  private var heroPrimaryFigure: some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      SplitMoneyText(
        cents: activeMonthPoint?.focusCents ?? summary.typicalMonthlyCents,
        redacted: state.privacyMode,
        wholeSize: EditorialType.heroWhole,
        fractionSize: EditorialType.heroFraction,
        color: heroAmountColor,
        tracking: -1.8
      )

      if let pt = activeMonthPoint {
        HStack(spacing: 8) {
          Text(DateHelpers.monthLabel(pt.yearMonth))
            .font(EditorialType.body.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(EditorialPalette.subtleFill))
            .overlay(Capsule().strokeBorder(EditorialPalette.hairline, lineWidth: 0.7))

          if let deltaBadge = deltaBadgeModel(for: pt) {
            Text(deltaBadge.label)
              .font(EditorialType.body.weight(.semibold))
              .monospacedDigit()
              .foregroundStyle(deltaBadge.foreground)
              .padding(.horizontal, 11)
              .padding(.vertical, 4)
              .background(Capsule().fill(deltaBadge.background))
          }
        }
      }
    }
  }

  private var heroAmountColor: Color {
    if state.privacyMode { return EditorialPalette.mutedText }
    if let pt = activeMonthPoint, pt.isSpike {
      return EditorialPalette.terracottaText
    }
    return .primary
  }

  private struct DeltaBadge {
    let label: String
    let foreground: Color
    let background: Color
  }

  private func deltaBadgeModel(for pt: MonthlyDiscretionaryPoint) -> DeltaBadge? {
    if state.privacyMode {
      return DeltaBadge(
        label: "vs typical ••%",
        foreground: EditorialPalette.mutedText,
        background: EditorialPalette.subtleFill
      )
    }
    guard summary.points.count >= 2,
          let delta = pt.deltaFromTypicalCents,
          let pct = pt.percentFromTypical else {
      return nil
    }
    let pctInt = Int((pct * 100).rounded())
    let pctStr = pctInt > 0 ? "+\(pctInt)%" : "\(pctInt)%"
    let amtStr = MoneyFormatter.format(cents: delta, showPlus: true, wholeDollars: true)

    if pt.isSpike {
      return DeltaBadge(
        label: "\(amtStr) (\(pctStr)) vs typical",
        foreground: EditorialPalette.terracottaText,
        background: AppTheme.expenseColor.opacity(0.18)
      )
    }
    if pt.isQuiet {
      return DeltaBadge(
        label: "\(amtStr) (\(pctStr)) vs typical",
        foreground: EditorialPalette.emeraldText,
        background: AppTheme.incomeColor.opacity(0.16)
      )
    }
    if abs(pctInt) <= 5 {
      return DeltaBadge(
        label: "On typical pace",
        foreground: EditorialPalette.mutedText,
        background: EditorialPalette.subtleFill
      )
    }
    return DeltaBadge(
      label: "\(amtStr) (\(pctStr)) vs typical",
      foreground: delta > 0 ? EditorialPalette.terracottaText : EditorialPalette.emeraldText,
      background: (delta > 0 ? AppTheme.expenseColor : AppTheme.incomeColor).opacity(0.12)
    )
  }

  private var heroMetaLine: some View {
    HStack(spacing: 12) {
      if summary.typicalMonthlyCents > 0 {
        Text("Typical \(MoneyFormatter.format(cents: summary.typicalMonthlyCents, wholeDollars: true, redacted: state.privacyMode))/mo")
          .monospacedDigit()
      }

      if let lo = summary.minMonth, let hi = summary.maxMonth, lo.yearMonth != hi.yearMonth {
        EditorialDot()
        Text("Range \(MoneyFormatter.format(cents: lo.focusCents, wholeDollars: true, redacted: state.privacyMode))–\(MoneyFormatter.format(cents: hi.focusCents, wholeDollars: true, redacted: state.privacyMode))")
          .monospacedDigit()
      }

      if let pt = activeMonthPoint {
        EditorialDot()
        Text("\(pt.transactionCount.formatted()) charge\(pt.transactionCount == 1 ? "" : "s") (avg \(MoneyFormatter.format(cents: pt.averageChargeCents, wholeDollars: true, redacted: state.privacyMode)))")
          .monospacedDigit()

        if pt.refundCents > 0 {
          EditorialDot()
          Text("\(MoneyFormatter.format(cents: pt.refundCents, wholeDollars: true, redacted: state.privacyMode)) refunded")
            .foregroundStyle(EditorialPalette.emeraldText)
            .monospacedDigit()
        }
      }

      if !state.selectedMonth.isEmpty {
        EditorialDot()
        EditorialFilterChip(
          label: DateHelpers.monthLabel(state.selectedMonth),
          accent: AppTheme.expenseColor,
          accentText: EditorialPalette.terracottaText
        ) {
          withAnimation(editorialMotion(.easeOut(duration: 0.16), reduceMotion: reduceMotion)) {
            state.selectedMonth = ""
          }
        }
      }
    }
    .font(EditorialType.body)
    .foregroundStyle(EditorialPalette.mutedText)
    .lineLimit(1)
  }

  // MARK: - Chart Section

  private var chartSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .center, spacing: 12) {
          chartHeaderText
          Spacer(minLength: 12)
          chartModeTabs
        }
        VStack(alignment: .leading, spacing: 10) {
          chartHeaderText
          chartModeTabs
        }
      }

      switch chartMode {
      case .monthly:
        monthlyBurnChart
      case .fixedVsVariable:
        fixedVsVariableChart
      case .pace:
        monthPaceChart
      }
    }
    .padding(.top, 2)
  }

  private var chartHeaderText: some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      Text(chartTitle)
        .font(EditorialType.sectionTitle)
        .foregroundStyle(.primary)
      Text(chartSubtitle)
        .font(EditorialType.meta)
        .foregroundStyle(EditorialPalette.mutedText)
        .lineLimit(1)
    }
  }

  private var chartTitle: String {
    switch chartMode {
    case .monthly:
      switch state.resolvedSpendingLens {
      case .creditCards: return "Monthly Credit Card Burn"
      case .discretionary: return "Monthly Discretionary Burn"
      case .allSpend: return "Monthly Total Spend"
      }
    case .fixedVsVariable:
      return "Fixed Bills vs. Variable Spend"
    case .pace:
      if let ym = derived.lockedMonthKey {
        return "\(DateHelpers.monthLabel(ym)) Pace vs. Typical"
      }
      return "Month Pace"
    }
  }

  private var chartSubtitle: String {
    switch chartMode {
    case .monthly:
      return summary.points.count >= 2
        ? "Dashed line = typical median · click a bar to lock month"
        : "Click a bar to inspect"
    case .fixedVsVariable:
      return "Slate = recurring/fixed · terracotta = variable discretionary"
    case .pace:
      if let pace = derived.pace {
        if let delta = pace.paceDeltaCents, let typ = pace.typicalToDateCents, typ > 0 {
          if state.privacyMode {
            return "Day \(pace.asOfDay) pace vs. \(pace.baselineMonthCount) prior month\(pace.baselineMonthCount == 1 ? "" : "s")"
          }
          let signStr = MoneyFormatter.format(cents: delta, showPlus: true, wholeDollars: true)
          let pct = Int(((pace.paceDeltaPercent ?? 0) * 100).rounded())
          let pctStr = pct > 0 ? "+\(pct)%" : "\(pct)%"
          return "Day \(pace.asOfDay): \(signStr) (\(pctStr)) vs. typical \(MoneyFormatter.format(cents: typ, wholeDollars: true))"
        }
        return "Cumulative spend by day of month"
      }
      return "Cumulative spend by day of month"
    }
  }

  private var chartModeTabs: some View {
    EditorialSlidingTabs(
      options: SpendingChartMode.allCases,
      selection: $chartMode,
      label: { $0.rawValue },
      namespace: chartTabNS,
      idPrefix: "spendingChartMode"
    )
  }

  // MARK: - Chart 1: Monthly Burn with Median Baseline

  private var monthlyBurnChart: some View {
    Chart {
      if summary.typicalMonthlyCents > 0 && summary.points.count >= 2 {
        RuleMark(y: .value("Typical", Double(summary.typicalMonthlyCents) / 100.0))
          .lineStyle(StrokeStyle(lineWidth: 1.25, dash: [5, 4]))
          .foregroundStyle(EditorialPalette.mutedText.opacity(0.65))
          .annotation(position: .top, alignment: .trailing) {
            Text("Typical \(MoneyFormatter.format(cents: summary.typicalMonthlyCents, wholeDollars: true, redacted: state.privacyMode))")
              .font(EditorialType.meta)
              .foregroundStyle(EditorialPalette.mutedText)
              .monospacedDigit()
              .padding(.horizontal, 6)
              .padding(.vertical, 2)
              .background(Capsule().fill(EditorialPalette.canvasBase.opacity(0.85)))
          }
      }

      ForEach(summary.points) { point in
        let isFocused = isMonthBarFocused(point.yearMonth)
        BarMark(
          x: .value("Month", point.yearMonth),
          y: .value("Spend", Double(point.focusCents) / 100.0)
        )
        .foregroundStyle(point.isQuiet ? EditorialPalette.orderBarGradient : EditorialPalette.expenseBarGradient)
        .opacity(isFocused ? (point.isSpike ? 1.0 : 0.84) : 0.24)
        .clipShape(
          UnevenRoundedRectangle(
            topLeadingRadius: 6,
            bottomLeadingRadius: 1,
            bottomTrailingRadius: 1,
            topTrailingRadius: 6,
            style: .continuous
          )
        )

        if point.isSpike {
          PointMark(
            x: .value("Month", point.yearMonth),
            y: .value("Spend", Double(point.focusCents) / 100.0)
          )
          .symbolSize(42)
          .foregroundStyle(EditorialPalette.terracottaBright)
          .offset(y: -8)
          .opacity(isFocused ? 1.0 : 0.25)
        }

        if summary.points.count >= 3 {
          LineMark(
            x: .value("Month", point.yearMonth),
            y: .value("3M Avg", Double(point.rolling3MCents) / 100.0)
          )
          .interpolationMethod(.catmullRom)
          .lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round))
          .foregroundStyle(EditorialPalette.slateBright.opacity(0.85))
        }
      }

      if let hoveredMonth {
        RuleMark(x: .value("Hovered", hoveredMonth))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
          .foregroundStyle(EditorialPalette.mutedText.opacity(0.35))
      }
    }
    .chartXAxis { monthXAxis }
    .chartYAxis { dollarYAxis }
    .chartOverlay { interactiveMonthOverlay($0) }
    .frame(height: 256)
    .accessibilityLabel("Monthly spending volatility bar chart with typical median baseline.")
  }

  // MARK: - Chart 2: Fixed vs. Variable Stacked Bar

  private var fixedVsVariableChart: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 16) {
        HStack(spacing: 6) {
          Circle().fill(EditorialPalette.slateBright).frame(width: 7, height: 7)
          Text("Fixed / Recurring")
          if let pt = activeMonthPoint {
            Text(MoneyFormatter.format(cents: pt.fixedCents, wholeDollars: true, redacted: state.privacyMode))
              .foregroundStyle(.primary)
              .monospacedDigit()
          }
        }
        HStack(spacing: 6) {
          Circle().fill(EditorialPalette.terracottaBright).frame(width: 7, height: 7)
          Text("Variable / Discretionary")
          if let pt = activeMonthPoint {
            Text(MoneyFormatter.format(cents: pt.discretionaryCents, wholeDollars: true, redacted: state.privacyMode))
              .foregroundStyle(.primary)
              .monospacedDigit()
          }
        }
        Spacer()
      }
      .font(EditorialType.meta)
      .foregroundStyle(EditorialPalette.mutedText)

      Chart {
        ForEach(summary.points) { point in
          let isFocused = isMonthBarFocused(point.yearMonth)
          BarMark(
            x: .value("Month", point.yearMonth),
            y: .value("Amount", Double(point.fixedCents) / 100.0)
          )
          .foregroundStyle(EditorialPalette.orderBarGradient)
          .opacity(isFocused ? 0.72 : 0.22)

          BarMark(
            x: .value("Month", point.yearMonth),
            y: .value("Amount", Double(point.discretionaryCents) / 100.0)
          )
          .foregroundStyle(EditorialPalette.expenseBarGradient)
          .opacity(isFocused ? 0.96 : 0.22)
          .clipShape(
            UnevenRoundedRectangle(
              topLeadingRadius: 6,
              bottomLeadingRadius: 0,
              bottomTrailingRadius: 0,
              topTrailingRadius: 6,
              style: .continuous
            )
          )
        }

        if let hoveredMonth {
          RuleMark(x: .value("Hovered", hoveredMonth))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            .foregroundStyle(EditorialPalette.mutedText.opacity(0.35))
        }
      }
      .chartXAxis { monthXAxis }
      .chartYAxis { dollarYAxis }
      .chartOverlay { interactiveMonthOverlay($0) }
      .frame(height: 238)
      .accessibilityLabel("Stacked monthly fixed bills versus variable discretionary spending chart.")
    }
  }

  // MARK: - Chart 3: Cumulative Day-of-Month Pace

  private var monthPaceChart: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let pace = derived.pace {
        let inspectedPoint = hoveredPaceDay.flatMap { derived.paceByDay[$0] }
        HStack(spacing: 14) {
          HStack(spacing: 6) {
            Circle().fill(EditorialPalette.terracottaBright).frame(width: 7, height: 7)
            let dayNum = inspectedPoint?.day ?? pace.asOfDay
            let actualVal = inspectedPoint?.actualCents ?? pace.actualToDateCents
            Text("\(DateHelpers.monthLabel(pace.yearMonth)) Day \(dayNum): \(MoneyFormatter.format(cents: actualVal, wholeDollars: true, redacted: state.privacyMode))")
              .foregroundStyle(.primary)
              .monospacedDigit()
          }
          if let typ = (inspectedPoint?.typicalCents ?? pace.typicalToDateCents) {
            HStack(spacing: 6) {
              Circle().fill(EditorialPalette.slateBright).frame(width: 7, height: 7)
              Text("Typical: \(MoneyFormatter.format(cents: typ, wholeDollars: true, redacted: state.privacyMode))")
                .monospacedDigit()
            }
          }
          if let full = pace.typicalFullMonthCents, pace.isInProgress {
            EditorialDot()
            Text("Usual month-end \(MoneyFormatter.format(cents: full, wholeDollars: true, redacted: state.privacyMode))")
              .monospacedDigit()
          }
          Spacer()
        }
        .font(EditorialType.meta)
        .foregroundStyle(EditorialPalette.mutedText)

        Chart {
          if pace.baselineMonthCount >= 2 {
            ForEach(pace.points) { pt in
              if let lo = pt.lowBandCents, let hi = pt.highBandCents {
                AreaMark(
                  x: .value("Day", pt.day),
                  yStart: .value("Low", Double(lo) / 100.0),
                  yEnd: .value("High", Double(hi) / 100.0)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(AppTheme.neutralAccent.opacity(0.15))
              }
            }
          }

          ForEach(pace.points) { pt in
            if let typ = pt.typicalCents {
              LineMark(
                x: .value("Day", pt.day),
                y: .value("Typical", Double(typ) / 100.0),
                series: .value("Series", "Typical")
              )
              .interpolationMethod(.monotone)
              .lineStyle(StrokeStyle(lineWidth: 1.8, dash: [5, 4]))
              .foregroundStyle(EditorialPalette.slateBright)
            }
          }

          ForEach(pace.points) { pt in
            if let act = pt.actualCents {
              AreaMark(
                x: .value("Day", pt.day),
                yStart: .value("Zero", 0),
                yEnd: .value("Actual", Double(act) / 100.0)
              )
              .interpolationMethod(.monotone)
              .foregroundStyle(
                LinearGradient(
                  colors: [AppTheme.expenseColor.opacity(0.22), AppTheme.expenseColor.opacity(0.01)],
                  startPoint: .top,
                  endPoint: .bottom
                )
              )

              LineMark(
                x: .value("Day", pt.day),
                y: .value("Actual", Double(act) / 100.0),
                series: .value("Series", "Actual")
              )
              .interpolationMethod(.monotone)
              .lineStyle(StrokeStyle(lineWidth: 2.6, lineCap: .round))
              .foregroundStyle(EditorialPalette.terracottaBright)
            }
          }

          if let lastActual = pace.points.last(where: { $0.actualCents != nil }),
             let val = lastActual.actualCents {
            PointMark(
              x: .value("Day", lastActual.day),
              y: .value("Actual", Double(val) / 100.0)
            )
            .symbolSize(52)
            .foregroundStyle(EditorialPalette.terracottaBright)
          }

          if let hoveredPaceDay {
            RuleMark(x: .value("Day", hoveredPaceDay))
              .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
              .foregroundStyle(EditorialPalette.mutedText.opacity(0.4))
          }
        }
        .chartXScale(domain: 1...pace.daysInMonth)
        .chartXAxis {
          AxisMarks(values: [1, 5, 10, 15, 20, 25, pace.daysInMonth]) { value in
            AxisValueLabel {
              if let day = value.as(Int.self) {
                Text("Day \(day)")
                  .font(EditorialType.meta)
                  .foregroundStyle(EditorialPalette.mutedText)
                  .monospacedDigit()
              }
            }
          }
        }
        .chartYAxis { dollarYAxis }
        .chartOverlay { proxy in
          GeometryReader { geo in
            Rectangle()
              .fill(.clear)
              .contentShape(Rectangle())
              .onContinuousHover { phase in
                switch phase {
                case .active(let loc):
                  guard let frame = proxy.plotFrame else { return }
                  let x = loc.x - geo[frame].origin.x
                  if let day: Int = proxy.value(atX: x) {
                    let clamped = max(1, min(pace.daysInMonth, day))
                    if hoveredPaceDay != clamped {
                      hoveredPaceDay = clamped
                    }
                  }
                case .ended:
                  if hoveredPaceDay != nil {
                    hoveredPaceDay = nil
                  }
                }
              }
          }
        }
        .frame(height: 238)
        .accessibilityLabel("Cumulative spending pace by day of month compared against typical trajectory.")
      } else {
        Text("Select or import a month with spending to inspect daily pace.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
          .frame(maxWidth: .infinity, minHeight: 220)
      }
    }
  }

  // MARK: - Lower Editorial Columns

  private var lowerEditorialColumns: some View {
    VStack(spacing: 0) {
      EditorialRule()
        .padding(.bottom, 22)

      ViewThatFits(in: .horizontal) {
        HStack(alignment: .top, spacing: 36) {
          driversColumn
            .frame(minWidth: 380, maxWidth: .infinity, alignment: .topLeading)
          merchantsColumn
            .frame(minWidth: 380, maxWidth: .infinity, alignment: .topLeading)
        }

        VStack(alignment: .leading, spacing: 32) {
          driversColumn
          EditorialRule(opacity: 0.6)
          merchantsColumn
        }
      }
    }
  }

  private var driversColumn: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .center, spacing: 10) {
        Text(derived.lockedMonthKey.map { "Why \(DateHelpers.monthLabel($0)) Moved" } ?? "Month Drivers")
          .font(EditorialType.sectionTitle)
        Spacer()
        EditorialSlidingTabs(
          options: DriverTab.allCases,
          selection: $driverTab,
          label: { $0.rawValue },
          namespace: driverTabNS,
          idPrefix: "spendingDriverTab"
        )
      }

      if let drivers = derived.drivers {
        if driverTab == .overTypical {
          if drivers.merchantAnomalies.isEmpty {
            Text("No spending charges in this month.")
              .font(EditorialType.body)
              .foregroundStyle(EditorialPalette.mutedText)
          } else {
            VStack(spacing: 0) {
              ForEach(drivers.merchantAnomalies.prefix(7)) { item in
                Button {
                  openInLedger(merchant: item.merchant, yearMonth: drivers.yearMonth)
                } label: {
                  HStack(spacing: 12) {
                    EditorialIconTile(
                      symbol: EditorialGlyphs.forMerchant(item.merchant),
                      tint: item.deltaCents > 0 ? EditorialPalette.terracottaText : EditorialPalette.slateBright,
                      size: 32
                    )

                    VStack(alignment: .leading, spacing: 2) {
                      HStack(spacing: 6) {
                        Text(item.merchant)
                          .font(EditorialType.rowTitle)
                          .foregroundStyle(.primary)
                          .lineLimit(1)
                        if item.isOneOff {
                          Text("One-off")
                            .font(EditorialType.badge)
                            .foregroundStyle(EditorialPalette.terracottaText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(AppTheme.expenseColor.opacity(0.14)))
                        }
                      }
                      HStack(spacing: 6) {
                        Text("\(item.transactionCount) charge\(item.transactionCount == 1 ? "" : "s")")
                          .monospacedDigit()
                        if item.typicalMonthlyCents > 0 {
                          EditorialDot()
                          Text("avg \(MoneyFormatter.format(cents: item.typicalMonthlyCents, wholeDollars: true, redacted: state.privacyMode))/mo")
                            .monospacedDigit()
                        }
                      }
                      .font(EditorialType.meta)
                      .foregroundStyle(EditorialPalette.mutedText)
                    }

                    Spacer(minLength: 8)

                    VStack(alignment: .trailing, spacing: 2) {
                      SplitMoneyText(
                        cents: item.monthCents,
                        redacted: state.privacyMode,
                        wholeSize: 14.5,
                        fractionSize: 12
                      )
                      if item.deltaCents != 0 && !state.privacyMode {
                        Text("\(MoneyFormatter.format(cents: item.deltaCents, showPlus: true, wholeDollars: true)) vs avg")
                          .font(EditorialType.meta)
                          .monospacedDigit()
                          .foregroundStyle(item.deltaCents > 0 ? EditorialPalette.terracottaText : EditorialPalette.emeraldText)
                      }
                    }
                  }
                  .padding(.horizontal, 8)
                  .padding(.vertical, 9)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) {
                  EditorialRule(opacity: 0.45)
                    .padding(.leading, 52)
                }
              }
            }
          }
        } else {
          if drivers.largestCharges.isEmpty {
            Text("No charges recorded in this month.")
              .font(EditorialType.body)
              .foregroundStyle(EditorialPalette.mutedText)
          } else {
            VStack(spacing: 0) {
              ForEach(drivers.largestCharges.prefix(7)) { charge in
                Button {
                  openInLedger(merchant: charge.transaction.cleanMerchant, yearMonth: drivers.yearMonth)
                } label: {
                  HStack(spacing: 12) {
                    EditorialIconTile(
                      symbol: EditorialGlyphs.forMerchant(charge.transaction.cleanMerchant),
                      tint: charge.isFixed ? EditorialPalette.slateBright : EditorialPalette.terracottaText,
                      size: 32
                    )
                    VStack(alignment: .leading, spacing: 2) {
                      HStack(spacing: 6) {
                        Text(charge.transaction.cleanMerchant)
                          .font(EditorialType.rowTitle)
                          .foregroundStyle(.primary)
                          .lineLimit(1)
                        if charge.isFixed {
                          Text("Fixed")
                            .font(EditorialType.badge)
                            .foregroundStyle(EditorialPalette.slateBright)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(AppTheme.neutralAccent.opacity(0.16)))
                        }
                      }
                      Text("\(DateHelpers.shortDateLabel(charge.transaction.postedDate)) · \(charge.accountName)")
                        .font(EditorialType.meta)
                        .foregroundStyle(EditorialPalette.mutedText)
                        .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    SplitMoneyText(
                      cents: abs(charge.transaction.amountCents),
                      redacted: state.privacyMode,
                      wholeSize: 14.5,
                      fractionSize: 12
                    )
                  }
                  .padding(.horizontal, 8)
                  .padding(.vertical, 9)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .bottom) {
                  EditorialRule(opacity: 0.45)
                    .padding(.leading, 52)
                }
              }
            }
          }
        }
      }
    }
  }

  private var merchantsColumn: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .center, spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Top Merchants")
            .font(EditorialType.sectionTitle)
          Text(state.selectedMonth.isEmpty ? "All months in scope · click to inspect" : "\(DateHelpers.monthLabel(state.selectedMonth)) · click to inspect")
            .font(EditorialType.meta)
            .foregroundStyle(EditorialPalette.mutedText)
        }
        Spacer()
        EditorialSlidingTabs(
          options: MerchantDisplayMode.allCases,
          selection: $merchantDisplay,
          label: { $0.rawValue },
          namespace: merchantTabNS,
          idPrefix: "spendingMerchantDisplay"
        )
      }

      if derived.merchants.isEmpty {
        Text("No merchant spending in this scope.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
      } else {
        if merchantDisplay == .donut {
          donutChart(size: 236)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 6)
        }

        let maxAmt = derived.maxMerchantAmount
        VStack(spacing: 4) {
          ForEach(derived.merchants) { item in
            let isHovered = hoveredMerchantId == item.id
            let isGroupedOther = item.merchant == "Other Merchants"
            Button {
              guard !isGroupedOther else { return }
              openInLedger(merchant: item.merchant, yearMonth: state.selectedMonth.isEmpty ? nil : state.selectedMonth)
            } label: {
              VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                  EditorialIconTile(
                    symbol: EditorialGlyphs.forMerchant(item.merchant),
                    tint: EditorialPalette.accessibleText(for: item.colorHex),
                    size: 30
                  )
                  VStack(alignment: .leading, spacing: 1) {
                    Text(item.merchant)
                      .font(EditorialType.rowTitle.weight(isHovered ? .semibold : .medium))
                      .foregroundStyle(.primary)
                      .lineLimit(1)
                    Text("\(item.transactionCount.formatted()) charge\(item.transactionCount == 1 ? "" : "s")")
                      .font(EditorialType.meta)
                      .foregroundStyle(EditorialPalette.mutedText)
                  }
                  Spacer()
                  SplitMoneyText(
                    cents: item.amountCents,
                    redacted: state.privacyMode,
                    wholeSize: 14.5,
                    fractionSize: 12
                  )
                  Text("\(String(format: "%.0f", item.share * 100))%")
                    .font(EditorialType.meta)
                    .foregroundStyle(EditorialPalette.mutedText)
                    .monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
                }
                GeometryReader { geo in
                  ZStack(alignment: .leading) {
                    Capsule().fill(EditorialPalette.hairline)
                    Capsule()
                      .fill(Color(hex: item.colorHex))
                      .opacity(hoveredMerchantId == nil || isHovered ? 0.90 : 0.28)
                      .frame(width: max(5, geo.size.width * (Double(item.amountCents) / Double(max(1, maxAmt)))))
                  }
                }
                .frame(height: 3.5)
                .padding(.leading, 40)
              }
              .padding(.horizontal, 8)
              .padding(.vertical, 6)
              .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                  .fill(isHovered ? EditorialPalette.hoverFill : .clear)
              )
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
              let target = hovering ? item.id : (hoveredMerchantId == item.id ? nil : hoveredMerchantId)
              if hoveredMerchantId != target {
                hoveredMerchantId = target
              }
            }
          }
        }
      }
    }
  }

  private func donutChart(size: CGFloat) -> some View {
    ZStack {
      Chart(derived.merchants) { item in
        let isFocused = hoveredMerchantId == nil || hoveredMerchantId == item.id
        SectorMark(
          angle: .value("Amount", Double(item.amountCents) / 100.0),
          innerRadius: .ratio(0.68),
          outerRadius: .ratio(hoveredMerchantId == item.id ? 1.0 : 0.94),
          angularInset: 2.0
        )
        .cornerRadius(6)
        .foregroundStyle(Color(hex: item.colorHex))
        .opacity(isFocused ? 0.96 : 0.24)
      }
      .animation(editorialMotion(.spring(duration: 0.20, bounce: 0.12), reduceMotion: reduceMotion), value: hoveredMerchantId)
      .frame(width: size, height: size)
      .accessibilityLabel("Spending mix by merchant donut chart")

      VStack(spacing: 3) {
        Text(activeMerchant?.merchant ?? state.resolvedSpendingLens.label)
          .font(EditorialType.meta.weight(.medium))
          .foregroundStyle(EditorialPalette.mutedText)
          .lineLimit(1)
        SplitMoneyText(
          cents: activeMerchant?.amountCents ?? derived.totalMerchantSpent,
          redacted: state.privacyMode,
          wholeSize: 22,
          fractionSize: 13
        )
        Text(
          activeMerchant.map { "\(String(format: "%.1f", $0.share * 100))% · \($0.transactionCount) tx" }
            ?? (state.selectedMonth.isEmpty ? "All months" : DateHelpers.monthLabel(state.selectedMonth))
        )
        .font(EditorialType.meta)
        .foregroundStyle(EditorialPalette.mutedText)
        .monospacedDigit()
      }
      .frame(maxWidth: size * 0.54)
    }
  }

  // MARK: - Empty State

  private var emptyState: some View {
    VStack(spacing: 12) {
      EditorialIconTile(
        symbol: state.resolvedSpendingLens == .creditCards ? "creditcard" : "chart.bar",
        tint: EditorialPalette.mutedText,
        size: 52
      )
      Text(
        state.resolvedSpendingLens == .creditCards
          ? "No credit card spending in this scope"
          : "No expenses recorded for this scope"
      )
      .font(.title3.weight(.semibold))
      Text(
        state.resolvedSpendingLens == .creditCards
          ? "Import a credit card CSV (or switch to Discretionary / All Spend above) to track monthly spending spikes."
          : "Try clearing the active month or account filter, or import a bank or card CSV."
      )
      .font(EditorialType.body)
      .foregroundStyle(EditorialPalette.mutedText)
      .multilineTextAlignment(.center)
      .frame(maxWidth: 420)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 56)
  }

  // MARK: - Chart Axes & Overlays

  private func isMonthBarFocused(_ yearMonth: String) -> Bool {
    if let hoveredMonth {
      return hoveredMonth == yearMonth
    }
    if !state.selectedMonth.isEmpty {
      return state.selectedMonth == yearMonth
    }
    return true
  }

  private var axisMonths: [String] {
    let all = summary.points.map(\.yearMonth)
    guard all.count > 14 else { return all }
    let step = max(2, Int(ceil(Double(all.count) / 12.0)))
    return all.enumerated().compactMap { idx, ym in
      (idx % step == 0 || idx == all.count - 1) ? ym : nil
    }
  }

  private var monthXAxis: some AxisContent {
    AxisMarks(values: axisMonths) { value in
      AxisValueLabel {
        if let ym = value.as(String.self) {
          let active = hoveredMonth == ym || state.selectedMonth == ym
          Text(DateHelpers.monthLabel(ym))
            .font(EditorialType.meta.weight(active ? .bold : .regular))
            .foregroundStyle(active ? .primary : EditorialPalette.mutedText)
        }
      }
    }
  }

  private var dollarYAxis: some AxisContent {
    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
      AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
        .foregroundStyle(EditorialPalette.hairline.opacity(0.65))
      AxisValueLabel {
        if state.privacyMode {
          Text("•••").font(EditorialType.meta).foregroundStyle(EditorialPalette.mutedText)
        } else if let dollars = value.as(Double.self) {
          Text(compactDollars(dollars))
            .font(EditorialType.meta)
            .foregroundStyle(EditorialPalette.mutedText)
            .monospacedDigit()
        }
      }
    }
  }

  private func interactiveMonthOverlay(_ proxy: ChartProxy) -> some View {
    GeometryReader { geo in
      Rectangle()
        .fill(.clear)
        .contentShape(Rectangle())
        .pointerStyle(hoveredMonth != nil ? .link : .default)
        .onContinuousHover { phase in
          switch phase {
          case .active(let location):
            guard let plotFrame = proxy.plotFrame else { return }
            let x = location.x - geo[plotFrame].origin.x
            let ym: String? = proxy.value(atX: x)
            if hoveredMonth != ym {
              hoveredMonth = ym
            }
          case .ended:
            if hoveredMonth != nil {
              hoveredMonth = nil
            }
          }
        }
        .gesture(
          SpatialTapGesture()
            .onEnded { value in
              guard let plotFrame = proxy.plotFrame else { return }
              let x = value.location.x - geo[plotFrame].origin.x
              if let ym: String = proxy.value(atX: x) {
                withAnimation(editorialMotion(.easeOut(duration: 0.18), reduceMotion: reduceMotion)) {
                  state.selectedMonth = (state.selectedMonth == ym) ? "" : ym
                }
              }
            }
        )
    }
  }

  private func openInLedger(merchant: String, yearMonth: String?) {
    if let yearMonth {
      state.selectedMonth = yearMonth
    }
    if state.resolvedSpendingLens == .creditCards && state.accountScope == .all {
      state.accountFilter = AccountScope.creditCardsToken
    }
    state.searchQuery = merchant
    state.selectedSection = .ledger
  }

  private func compactDollars(_ dollars: Double) -> String {
    if dollars == 0 { return "$0" }
    let absVal = abs(dollars)
    let sign = dollars < 0 ? "−" : ""
    if absVal >= 1_000 {
      let k = absVal / 1_000.0
      return k.truncatingRemainder(dividingBy: 1) == 0
        ? "\(sign)$\(Int(k))k"
        : "\(sign)$\(String(format: "%.1fk", k))"
    }
    return "\(sign)$\(Int(absVal.rounded()).formatted())"
  }
}
