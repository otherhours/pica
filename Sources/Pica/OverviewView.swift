import Charts
import PicaCore
import SwiftUI

private enum OverviewChartMode: String, CaseIterable, Identifiable {
  case netTrend = "Net Trend"
  case inVsOut = "In vs Out"

  var id: String { rawValue }
}

struct OverviewView: View {
  @Bindable var state: AppState
  @State private var hoveredMonth: String?
  @State private var chartMode: OverviewChartMode = .netTrend
  @Namespace private var chartTabNS
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var scopeLabel: String {
    if !state.selectedMonth.isEmpty {
      return DateHelpers.monthLabel(state.selectedMonth)
    }
    if !state.selectedYear.isEmpty {
      return state.selectedYear
    }
    return "All imported months"
  }

  private var hoveredTrend: MonthlyTrendPoint? {
    guard let hoveredMonth else { return nil }
    return state.monthlyTrends.first { $0.yearMonth == hoveredMonth }
  }

  private var latestTrend: MonthlyTrendPoint? {
    state.monthlyTrends.last
  }

  private var heroNetCents: Int64 {
    if let p = hoveredTrend {
      return p.netCents
    }
    return state.netCashFlowCents
  }

  private var heroIncomeCents: Int64 {
    hoveredTrend?.incomeCents ?? state.totalIncomeCents
  }

  private var heroExpenseCents: Int64 {
    hoveredTrend?.expenseCents ?? state.totalExpenseCents
  }

  private var heroSavingsRate: Double? {
    guard heroIncomeCents > 0 else { return nil }
    return Double(heroIncomeCents - heroExpenseCents) / Double(heroIncomeCents)
  }

  private var trailingRollingNet: Int64? {
    hoveredTrend?.rollingNetCents ?? latestTrend?.rollingNetCents
  }

  var body: some View {
    ZStack {
      EditorialCanvas(
        primaryGlow: heroNetCents >= 0 ? AppTheme.incomeColor : AppTheme.expenseColor,
        secondaryGlow: AppTheme.neutralAccent,
        glowX: 0.24
      )

      ScrollView {
        VStack(alignment: .leading, spacing: 28) {
          heroSection
          calmActionPills
          trendChartSection
          lowerEditorialColumns
        }
        .padding(.horizontal, 36)
        .padding(.top, 26)
        .padding(.bottom, 48)
        .frame(maxWidth: 1120, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
      }
      .scrollEdgeEffectStyle(.soft, for: .top)
    }
  }

  private var heroSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline, spacing: 14) {
        SplitMoneyText(
          cents: heroNetCents,
          redacted: state.privacyMode,
          wholeSize: EditorialType.heroWhole,
          fractionSize: EditorialType.heroFraction,
          showPlus: true,
          color: state.privacyMode
            ? EditorialPalette.mutedText
            : (heroNetCents >= 0 ? .primary : EditorialPalette.terracottaText),
          tracking: -1.8
        )

        Text(hoveredTrend.map { DateHelpers.monthLabel($0.yearMonth) } ?? (heroNetCents >= 0 ? "Net flow" : "Net deficit"))
          .font(EditorialType.body.weight(.semibold))
          .foregroundStyle(heroNetCents >= 0 ? EditorialPalette.emeraldText : EditorialPalette.terracottaText)
          .padding(.horizontal, 11)
          .padding(.vertical, 4)
          .background(
            Capsule().fill(
              (heroNetCents >= 0 ? AppTheme.incomeColor : AppTheme.expenseColor).opacity(0.15)
            )
          )
          .animation(editorialMotion(.easeOut(duration: 0.14), reduceMotion: reduceMotion), value: hoveredMonth)

        Spacer()

        if let latestBalance = state.balanceTrendSeries.last {
          Button {
            state.selectedSection = .balances
          } label: {
            HStack(spacing: 8) {
              Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(EditorialPalette.emeraldText)
              VStack(alignment: .trailing, spacing: 1) {
                Text(MoneyFormatter.format(cents: latestBalance.totalCents, wholeDollars: true, redacted: state.privacyMode))
                  .font(EditorialType.control)
                  .monospacedDigit()
                  .foregroundStyle(.primary)
                Text("Balances as of \(DateHelpers.shortDateLabel(latestBalance.asOfDate))")
                  .font(EditorialType.meta)
                  .foregroundStyle(EditorialPalette.mutedText)
              }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(EditorialPalette.subtleFill))
            .overlay(Capsule().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Open Balances")
        }
      }

      HStack(spacing: 14) {
        HStack(spacing: 6) {
          Circle().fill(EditorialPalette.emeraldBright).frame(width: 6.5, height: 6.5).accessibilityHidden(true)
          Text("In \(MoneyFormatter.format(cents: heroIncomeCents, wholeDollars: true, redacted: state.privacyMode))")
            .monospacedDigit()
        }
        EditorialDot()
        HStack(spacing: 6) {
          Circle().fill(EditorialPalette.terracottaBright).frame(width: 6.5, height: 6.5).accessibilityHidden(true)
          Text("Out \(MoneyFormatter.format(cents: heroExpenseCents, wholeDollars: true, redacted: state.privacyMode))")
            .monospacedDigit()
        }
        if let avg = trailingRollingNet {
          EditorialDot()
          Text("3M avg \(MoneyFormatter.format(cents: avg, showPlus: true, wholeDollars: true, redacted: state.privacyMode))/mo")
            .monospacedDigit()
        }
        EditorialDot()
        Text(savingsText)
          .monospacedDigit()
        EditorialDot()
        Text(scopeLabel)
      }
      .font(.system(size: 13.5))
      .foregroundStyle(EditorialPalette.mutedText)
    }
  }

  private var savingsText: String {
    if state.privacyMode { return "Saved ••%" }
    guard let r = heroSavingsRate else { return "Saved —" }
    return "Saved \(Int((r * 100).rounded()))%"
  }

  @ViewBuilder
  private var calmActionPills: some View {
    if state.highConfidenceTransferCount > 0 || state.snapshots.isEmpty {
      HStack(spacing: 10) {
        if state.highConfidenceTransferCount > 0 {
          Button {
            state.autoLinkTransfers()
          } label: {
            HStack(spacing: 8) {
              Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(EditorialPalette.slateBright)
              Text("\(state.highConfidenceTransferCount) confident internal transfer\(state.highConfidenceTransferCount == 1 ? "" : "s") detected")
                .font(EditorialType.controlRegular)
                .foregroundStyle(.primary)
              Text("Auto-link")
                .font(EditorialType.badge.weight(.semibold))
                .foregroundStyle(EditorialPalette.slateBright)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(AppTheme.neutralAccent.opacity(0.18)))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 7.5)
            .background(Capsule().fill(EditorialPalette.subtleFill))
            .overlay(Capsule().strokeBorder(AppTheme.neutralAccent.opacity(0.24), lineWidth: 0.75))
          }
          .buttonStyle(.plain)
        }

        if state.snapshots.isEmpty {
          Button {
            state.selectedSection = .balances
          } label: {
            HStack(spacing: 8) {
              Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(EditorialPalette.emeraldText)
              Text("Add a balance snapshot to track total net worth")
                .font(EditorialType.controlRegular)
                .foregroundStyle(.primary)
              Text("Balances")
                .font(EditorialType.badge.weight(.semibold))
                .foregroundStyle(EditorialPalette.emeraldText)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(AppTheme.incomeColor.opacity(0.16)))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 7.5)
            .background(Capsule().fill(EditorialPalette.subtleFill))
            .overlay(Capsule().strokeBorder(AppTheme.incomeColor.opacity(0.24), lineWidth: 0.75))
          }
          .buttonStyle(.plain)
        }
        Spacer()
      }
    }
  }

  private var trendChartSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .center, spacing: 12) {
        Text(chartMode == .netTrend ? "Monthly Net & 3M Trend" : "Monthly In vs Out")
          .font(EditorialType.sectionTitle)
          .foregroundStyle(.primary)
        Text("Transfers excluded · click a bar to scope")
          .font(EditorialType.meta)
          .foregroundStyle(EditorialPalette.mutedText)
        Spacer()
        EditorialSlidingTabs(
          options: OverviewChartMode.allCases,
          selection: $chartMode,
          label: { $0.rawValue },
          namespace: chartTabNS,
          idPrefix: "overviewChartMode"
        )
      }

      if state.monthlyTrends.isEmpty {
        Text("No income or expense transactions yet.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
          .frame(maxWidth: .infinity, minHeight: 230)
      } else if chartMode == .netTrend {
        netTrendChart
      } else {
        inVsOutChart
      }
    }
    .padding(.top, 4)
  }

  private var netTrendChart: some View {
    Chart {
      RuleMark(y: .value("Zero", 0))
        .lineStyle(StrokeStyle(lineWidth: 0.8))
        .foregroundStyle(EditorialPalette.mutedText.opacity(0.35))

      ForEach(state.monthlyTrends) { point in
        let active = hoveredMonth == nil || hoveredMonth == point.yearMonth
        BarMark(
          x: .value("Month", point.yearMonth),
          y: .value("Net", Double(point.netCents) / 100.0)
        )
        .foregroundStyle(point.netCents >= 0 ? EditorialPalette.incomeBarGradient : EditorialPalette.expenseBarGradient)
        .opacity(active ? 0.86 : 0.22)
        .cornerRadius(4)

        LineMark(
          x: .value("Month", point.yearMonth),
          y: .value("3M Avg", Double(point.rollingNetCents) / 100.0)
        )
        .interpolationMethod(.catmullRom)
        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
        .foregroundStyle(EditorialPalette.slateBright)

        PointMark(
          x: .value("Month", point.yearMonth),
          y: .value("3M Avg", Double(point.rollingNetCents) / 100.0)
        )
        .symbolSize(hoveredMonth == point.yearMonth ? 56 : 22)
        .foregroundStyle(EditorialPalette.slateBright)
      }

      if let hoveredMonth {
        RuleMark(x: .value("Hovered", hoveredMonth))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
          .foregroundStyle(EditorialPalette.mutedText.opacity(0.35))
      }
    }
    .chartXAxis { monthXAxis }
    .chartYAxis { dollarYAxis }
    .chartOverlay { interactiveChartOverlay($0) }
    .frame(height: 256)
    .accessibilityLabel("Monthly net cash flow and 3-month rolling average chart.")
  }

  private var inVsOutChart: some View {
    Chart {
      ForEach(state.monthlyTrends) { point in
        let active = hoveredMonth == nil || hoveredMonth == point.yearMonth
        BarMark(
          x: .value("Month", point.yearMonth),
          y: .value("Amount", Double(point.incomeCents) / 100.0)
        )
        .foregroundStyle(EditorialPalette.incomeBarGradient)
        .opacity(active ? 0.94 : 0.22)
        .position(by: .value("Series", "Income"))
        .clipShape(
          UnevenRoundedRectangle(
            topLeadingRadius: 5,
            bottomLeadingRadius: 1,
            bottomTrailingRadius: 1,
            topTrailingRadius: 5,
            style: .continuous
          )
        )

        BarMark(
          x: .value("Month", point.yearMonth),
          y: .value("Amount", Double(point.expenseCents) / 100.0)
        )
        .foregroundStyle(EditorialPalette.expenseBarGradient)
        .opacity(active ? 0.94 : 0.22)
        .position(by: .value("Series", "Expenses"))
        .clipShape(
          UnevenRoundedRectangle(
            topLeadingRadius: 5,
            bottomLeadingRadius: 1,
            bottomTrailingRadius: 1,
            topTrailingRadius: 5,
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
    .chartOverlay { interactiveChartOverlay($0) }
    .frame(height: 256)
    .accessibilityLabel("Monthly income vs expenses chart.")
  }

  private var monthXAxis: some AxisContent {
    AxisMarks(values: state.monthlyTrends.map(\.yearMonth)) { value in
      AxisValueLabel {
        if let ym = value.as(String.self) {
          Text(DateHelpers.monthLabel(ym))
            .font(EditorialType.meta.weight(hoveredMonth == ym ? .bold : .regular))
            .foregroundStyle(hoveredMonth == ym ? .primary : EditorialPalette.mutedText)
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

  private func interactiveChartOverlay(_ proxy: ChartProxy) -> some View {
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

  private var lowerEditorialColumns: some View {
    VStack(spacing: 0) {
      EditorialRule()
        .padding(.bottom, 22)

      HStack(alignment: .top, spacing: 36) {
        // Left: Why did this month move? (Volatile card & discretionary drivers vs. typical)
        VStack(alignment: .leading, spacing: 14) {
          HStack {
            Text(
              state.overviewVolatileDrivers.map {
                let prefix = DateHelpers.monthLabel($0.yearMonth)
                return state.overviewVolatileLens == .creditCards
                  ? "\(prefix) Card Drivers"
                  : "\(prefix) Discretionary Drivers"
              } ?? "Month Drivers"
            )
            .font(EditorialType.sectionTitle)
            Spacer()
            Button("Open Spending") {
              state.selectedSection = .spending
            }
            .buttonStyle(.plain)
            .font(EditorialType.controlRegular)
            .foregroundStyle(EditorialPalette.mutedText)
          }

          if let drivers = state.overviewVolatileDrivers, !drivers.merchantAnomalies.isEmpty {
            if let delta = drivers.deltaFromTypicalCents, let typical = drivers.typicalMonthlyCents, typical > 0 {
              HStack(spacing: 8) {
                Text(MoneyFormatter.format(cents: delta, showPlus: true, wholeDollars: true, redacted: state.privacyMode))
                  .font(EditorialType.control)
                  .foregroundStyle(delta > 0 ? EditorialPalette.terracottaText : EditorialPalette.emeraldText)
                  .monospacedDigit()
                Text("vs. typical \(MoneyFormatter.format(cents: typical, wholeDollars: true, redacted: state.privacyMode))/mo")
                  .font(EditorialType.meta)
                  .foregroundStyle(EditorialPalette.mutedText)
              }
            }

            VStack(spacing: 0) {
              ForEach(drivers.merchantAnomalies.prefix(5)) { item in
                Button {
                  state.selectedMonth = drivers.yearMonth
                  state.searchQuery = item.merchant
                  state.selectedSection = .ledger
                } label: {
                  HStack(spacing: 12) {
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
                      Text(
                        item.typicalMonthlyCents > 0
                          ? "\(item.transactionCount) charge\(item.transactionCount == 1 ? "" : "s") · avg \(MoneyFormatter.format(cents: item.typicalMonthlyCents, wholeDollars: true, redacted: state.privacyMode))/mo"
                          : "\(item.transactionCount) charge\(item.transactionCount == 1 ? "" : "s") in \(DateHelpers.monthLabel(drivers.yearMonth))"
                      )
                      .font(EditorialType.meta)
                      .foregroundStyle(EditorialPalette.mutedText)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                      Text(MoneyFormatter.format(cents: item.monthCents, wholeDollars: true, redacted: state.privacyMode))
                        .font(EditorialType.rowTitle)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                      if item.deltaCents != 0 && !state.privacyMode {
                        Text("\(MoneyFormatter.format(cents: item.deltaCents, showPlus: true, wholeDollars: true)) vs avg")
                          .font(EditorialType.meta)
                          .monospacedDigit()
                          .foregroundStyle(item.deltaCents > 0 ? EditorialPalette.terracottaText : EditorialPalette.emeraldText)
                      }
                    }
                  }
                  .padding(.vertical, 8)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                EditorialRule(opacity: 0.45)
              }
            }
          } else if let variance = state.activeMonthVariance {
            if let delta = variance.netDeltaFromBaselineCents {
              HStack(spacing: 8) {
                Text(MoneyFormatter.format(cents: delta, showPlus: true, wholeDollars: true, redacted: state.privacyMode))
                  .font(EditorialType.control)
                  .foregroundStyle(delta >= 0 ? EditorialPalette.emeraldText : EditorialPalette.terracottaText)
                  .monospacedDigit()
                Text("vs. prior 3-month average")
                  .font(EditorialType.meta)
                  .foregroundStyle(EditorialPalette.mutedText)
              }
            }

            VStack(spacing: 0) {
              ForEach(variance.topDrivers.prefix(5)) { driver in
                HStack(spacing: 12) {
                  VStack(alignment: .leading, spacing: 2) {
                    Text(driver.transaction.cleanMerchant)
                      .font(EditorialType.rowTitle)
                      .foregroundStyle(.primary)
                      .lineLimit(1)
                    Text("\(driver.accountName) · \(DateHelpers.shortDateLabel(driver.transaction.postedDate))")
                      .font(EditorialType.meta)
                      .foregroundStyle(EditorialPalette.mutedText)
                  }
                  Spacer()
                  Text(MoneyFormatter.format(cents: driver.transaction.amountCents, showPlus: true, redacted: state.privacyMode))
                    .font(EditorialType.rowTitle)
                    .monospacedDigit()
                    .foregroundStyle(driver.transaction.amountCents >= 0 ? EditorialPalette.emeraldText : EditorialPalette.terracottaText)
                }
                .padding(.vertical, 8)
                EditorialRule(opacity: 0.45)
              }
            }
          } else {
            Text("Import transactions to inspect month-over-month movers.")
              .font(EditorialType.body)
              .foregroundStyle(EditorialPalette.mutedText)
          }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)

        // Right: Flow Snapshot + Recurring teaser
        VStack(alignment: .leading, spacing: 14) {
          HStack {
            Text("Where Money Went")
              .font(EditorialType.sectionTitle)
            Spacer()
            Button("Open Flows") {
              state.selectedSection = .flows
            }
            .buttonStyle(.plain)
            .font(EditorialType.controlRegular)
            .foregroundStyle(EditorialPalette.mutedText)
          }

          let buckets = Array(state.moneyFlowSummary.outflowBuckets.prefix(5))
          if buckets.isEmpty {
            Text("No outflows in this period.")
              .font(EditorialType.body)
              .foregroundStyle(EditorialPalette.mutedText)
          } else {
            let maxAmt = buckets.map(\.amountCents).max() ?? 1
            VStack(spacing: 10) {
              ForEach(buckets) { item in
                VStack(alignment: .leading, spacing: 6) {
                  HStack(spacing: 10) {
                    EditorialIconTile(
                      symbol: EditorialGlyphs.forMerchant(item.label),
                      tint: EditorialPalette.accessibleText(for: item.colorHex),
                      size: 30
                    )
                    Text(item.label)
                      .font(EditorialType.rowTitle)
                      .foregroundStyle(.primary)
                      .lineLimit(1)
                    Spacer()
                    MoneyText(cents: item.amountCents, redacted: state.privacyMode, wholeDollars: true)
                      .font(.system(size: 14, weight: .medium))
                    Text("\(Int((item.share * 100).rounded()))%")
                      .font(EditorialType.meta)
                      .foregroundStyle(EditorialPalette.mutedText)
                      .monospacedDigit()
                      .frame(width: 38, alignment: .trailing)
                  }
                  GeometryReader { geo in
                    ZStack(alignment: .leading) {
                      Capsule().fill(EditorialPalette.hairline)
                      Capsule()
                        .fill(Color(hex: item.colorHex).opacity(0.88))
                        .frame(width: max(5, geo.size.width * (Double(item.amountCents) / Double(max(1, maxAmt)))))
                    }
                  }
                  .frame(height: 4)
                  .padding(.leading, 40)
                }
                .padding(.vertical, 3)
              }
            }
          }

          let volatileSummary = state.overviewVolatileSummary
          let activeVolatileMonth = state.selectedMonth.isEmpty
            ? volatileSummary.latestMonth
            : volatileSummary.points.first(where: { $0.yearMonth == state.selectedMonth })
          let estMonthly = state.recurringSeries.reduce(Int64(0)) { $0 + $1.estimatedMonthlyCents }

          if activeVolatileMonth != nil || estMonthly > 0 {
            EditorialRule(opacity: 0.5)
              .padding(.top, 4)

            if let volatilePt = activeVolatileMonth {
              Button {
                state.selectedSection = .spending
              } label: {
                HStack(spacing: 8) {
                  Text(state.overviewVolatileLens == .creditCards ? "Card spend (\(DateHelpers.monthLabel(volatilePt.yearMonth)))" : "Discretionary (\(DateHelpers.monthLabel(volatilePt.yearMonth)))")
                    .font(EditorialType.meta)
                    .foregroundStyle(EditorialPalette.mutedText)
                  Spacer()
                  Text(MoneyFormatter.format(cents: volatilePt.focusCents, wholeDollars: true, redacted: state.privacyMode))
                    .font(EditorialType.control)
                    .monospacedDigit()
                    .foregroundStyle(volatilePt.isSpike ? EditorialPalette.terracottaText : .primary)
                  if let pct = volatilePt.percentFromTypical, !state.privacyMode, volatileSummary.points.count >= 2 {
                    let pctInt = Int((pct * 100).rounded())
                    Text(pctInt > 0 ? "+\(pctInt)%" : "\(pctInt)%")
                      .font(EditorialType.badge)
                      .monospacedDigit()
                      .foregroundStyle(volatilePt.isSpike ? EditorialPalette.terracottaText : (volatilePt.isQuiet ? EditorialPalette.emeraldText : EditorialPalette.mutedText))
                      .padding(.horizontal, 7)
                      .padding(.vertical, 1.5)
                      .background(
                        Capsule().fill(
                          volatilePt.isSpike
                            ? AppTheme.expenseColor.opacity(0.16)
                            : (volatilePt.isQuiet ? AppTheme.incomeColor.opacity(0.14) : EditorialPalette.subtleFill)
                        )
                      )
                  }
                }
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
            }

            if estMonthly > 0 {
              HStack {
                Text("Recurring baseline")
                  .font(EditorialType.meta)
                  .foregroundStyle(EditorialPalette.mutedText)
                Spacer()
                Text("\(MoneyFormatter.format(cents: estMonthly, wholeDollars: true, redacted: state.privacyMode))/mo")
                  .font(EditorialType.control)
                  .monospacedDigit()
                  .foregroundStyle(.primary)
              }
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
      }
    }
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
