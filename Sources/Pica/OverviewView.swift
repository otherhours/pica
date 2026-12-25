import Charts
import PicaCore
import SwiftUI

struct OverviewView: View {
  @Bindable var state: AppState
  @State private var hoveredMonth: String?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var scopeLabel: String {
    state.selectedMonth.isEmpty ? "All imported months" : DateHelpers.monthLabel(state.selectedMonth)
  }

  private var hoveredPoint: MonthlyCashFlowPoint? {
    guard let hoveredMonth else { return nil }
    return state.monthlyCashFlow.first { $0.yearMonth == hoveredMonth }
  }

  private var heroNetCents: Int64 {
    if let p = hoveredPoint {
      return p.incomeCents - p.expenseCents
    }
    return state.netCashFlowCents
  }

  private var heroIncomeCents: Int64 {
    hoveredPoint?.incomeCents ?? state.totalIncomeCents
  }

  private var heroExpenseCents: Int64 {
    hoveredPoint?.expenseCents ?? state.totalExpenseCents
  }

  private var heroSavingsRate: Double? {
    guard heroIncomeCents > 0 else { return nil }
    return Double(heroIncomeCents - heroExpenseCents) / Double(heroIncomeCents)
  }

  var body: some View {
    ZStack {
      EditorialCanvas(
        primaryGlow: heroNetCents >= 0 ? AppTheme.incomeColor : AppTheme.expenseColor,
        secondaryGlow: AppTheme.expenseColor,
        glowX: 0.24
      )

      ScrollView {
        VStack(alignment: .leading, spacing: 28) {
          heroSection
          triageCallouts
          cashFlowChartSection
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

        Text(hoveredPoint.map { DateHelpers.monthLabel($0.yearMonth) } ?? (heroNetCents >= 0 ? "Net surplus" : "Net deficit"))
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
      }

      HStack(spacing: 14) {
        HStack(spacing: 6) {
          Circle().fill(EditorialPalette.emeraldBright).frame(width: 6.5, height: 6.5).accessibilityHidden(true)
          Text("In \(MoneyFormatter.format(cents: heroIncomeCents, redacted: state.privacyMode))")
            .monospacedDigit()
        }
        EditorialDot()
        HStack(spacing: 6) {
          Circle().fill(EditorialPalette.terracottaBright).frame(width: 6.5, height: 6.5).accessibilityHidden(true)
          Text("Out \(MoneyFormatter.format(cents: heroExpenseCents, redacted: state.privacyMode))")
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
  private var triageCallouts: some View {
    if !state.transferCandidates.isEmpty || !state.uncategorizedTransactions.isEmpty {
      HStack(spacing: 10) {
        if !state.transferCandidates.isEmpty {
          calloutButton(
            icon: "arrow.left.arrow.right",
            tint: EditorialPalette.slateBright,
            bg: AppTheme.neutralAccent,
            text: "\(state.transferCandidates.count) likely internal transfer\(state.transferCandidates.count == 1 ? "" : "s")",
            action: "Review"
          ) {
            state.selectedSection = .triage
          }
        }
        if !state.uncategorizedTransactions.isEmpty {
          calloutButton(
            icon: "tray.full",
            tint: EditorialPalette.terracottaText,
            bg: AppTheme.expenseColor,
            text: "\(state.uncategorizedTransactions.count) uncategorized transaction\(state.uncategorizedTransactions.count == 1 ? "" : "s")",
            action: "Triage"
          ) {
            state.selectedSection = .triage
          }
        }
        Spacer()
      }
    }
  }

  private func calloutButton(
    icon: String,
    tint: Color,
    bg: Color,
    text: String,
    action: String,
    onTap: @escaping () -> Void
  ) -> some View {
    Button(action: onTap) {
      HStack(spacing: 10) {
        Image(systemName: icon)
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(tint)
          .accessibilityHidden(true)
        Text(text)
          .font(EditorialType.controlRegular)
          .foregroundStyle(.primary)
        Text(action)
          .font(EditorialType.badge.weight(.semibold))
          .foregroundStyle(tint)
          .padding(.horizontal, 9)
          .padding(.vertical, 3)
          .background(Capsule().fill(bg.opacity(0.16)))
      }
      .padding(.horizontal, 13)
      .padding(.vertical, 8)
      .background(Capsule().fill(EditorialPalette.subtleFill))
      .overlay(Capsule().strokeBorder(bg.opacity(0.24), lineWidth: 0.75))
    }
    .buttonStyle(.plain)
  }

  private var cashFlowChartSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .center) {
        Text("Monthly Cash Flow")
          .font(EditorialType.sectionTitle)
          .foregroundStyle(.primary)
        Text("Transfers excluded · click a bar to scope")
          .font(EditorialType.meta)
          .foregroundStyle(EditorialPalette.mutedText)
        Spacer()
        HStack(spacing: 14) {
          HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(EditorialPalette.emeraldBright).frame(width: 8, height: 8)
            Text("Income").font(EditorialType.meta).foregroundStyle(EditorialPalette.mutedText)
          }
          HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(EditorialPalette.terracottaBright).frame(width: 8, height: 8)
            Text("Expenses").font(EditorialType.meta).foregroundStyle(EditorialPalette.mutedText)
          }
        }
      }

      if state.monthlyCashFlow.isEmpty {
        Text("No income or expense transactions yet.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
          .frame(maxWidth: .infinity, minHeight: 230)
      } else {
        Chart {
          ForEach(state.monthlyCashFlow) { point in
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
        .chartXAxis {
          AxisMarks(values: state.monthlyCashFlow.map(\.yearMonth)) { value in
            AxisValueLabel {
              if let ym = value.as(String.self) {
                Text(DateHelpers.monthLabel(ym))
                  .font(EditorialType.meta.weight(hoveredMonth == ym ? .bold : .regular))
                  .foregroundStyle(hoveredMonth == ym ? .primary : EditorialPalette.mutedText)
              }
            }
          }
        }
        .chartYAxis {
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
        .chartOverlay { proxy in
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
                  if let ym: String = proxy.value(atX: x) {
                    withAnimation(editorialMotion(.easeOut(duration: 0.08), reduceMotion: reduceMotion)) {
                      hoveredMonth = ym
                    }
                  } else {
                    hoveredMonth = nil
                  }
                case .ended:
                  withAnimation(editorialMotion(.easeOut(duration: 0.14), reduceMotion: reduceMotion)) {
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
        .frame(height: 248)
        .accessibilityLabel("Monthly cash flow chart. Use the Month menu in the top bar to filter by month.")
      }
    }
    .padding(.top, 4)
  }

  private var lowerEditorialColumns: some View {
    VStack(spacing: 0) {
      EditorialRule()
        .padding(.bottom, 22)

      HStack(alignment: .top, spacing: 36) {
        VStack(alignment: .leading, spacing: 14) {
          HStack {
            Text("Top Categories")
              .font(EditorialType.sectionTitle)
            Spacer()
            Button("See all") {
              state.selectedSection = .spending
            }
            .buttonStyle(.plain)
            .font(EditorialType.controlRegular)
            .foregroundStyle(EditorialPalette.mutedText)
          }

          let top = Array(state.categoryBreakdown.prefix(5))
          if top.isEmpty {
            Text("No expenses in this period.")
              .font(EditorialType.body)
              .foregroundStyle(EditorialPalette.mutedText)
          } else {
            let maxAmt = top.map(\.amountCents).max() ?? 1
            VStack(spacing: 10) {
              ForEach(top) { item in
                Button {
                  state.selectedCategoryFilter = item.category?.id ?? "__uncategorized__"
                  state.selectedSection = .ledger
                } label: {
                  VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                      EditorialIconTile(
                        symbol: EditorialGlyphs.forCategory(item.displayName),
                        tint: EditorialPalette.accessibleText(for: item.colorHex),
                        size: 30
                      )
                      Text(item.displayName)
                        .font(EditorialType.rowTitle)
                        .foregroundStyle(.primary)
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
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
              }
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)

        VStack(alignment: .leading, spacing: 14) {
          HStack {
            Text("Recurring")
              .font(EditorialType.sectionTitle)
            Spacer()
            Button("View all") {
              state.selectedSection = .recurring
            }
            .buttonStyle(.plain)
            .font(EditorialType.controlRegular)
            .foregroundStyle(EditorialPalette.mutedText)
          }

          let estMonthly = state.recurringSeries.reduce(Int64(0)) { $0 + $1.estimatedMonthlyCents }
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            SplitMoneyText(
              cents: estMonthly,
              redacted: state.privacyMode,
              wholeSize: 22,
              fractionSize: 13
            )
            Text("est. / month")
              .font(EditorialType.meta)
              .foregroundStyle(EditorialPalette.mutedText)
          }
          .padding(.bottom, 2)

          let items = Array(state.recurringSeries.prefix(5))
          if items.isEmpty {
            Text("Import at least 2 months of data to spot subscriptions and bills.")
              .font(EditorialType.body)
              .foregroundStyle(EditorialPalette.mutedText)
          } else {
            VStack(spacing: 0) {
              ForEach(items) { series in
                let cat = series.categoryId.flatMap { state.categoryMap[$0] }
                let tint = cat.map { EditorialPalette.accessibleText(for: $0.colorHex) } ?? EditorialPalette.uncategorized
                HStack(spacing: 12) {
                  EditorialIconTile(
                    symbol: EditorialGlyphs.forCategory(cat?.name ?? series.merchant),
                    tint: tint,
                    size: 30
                  )
                  VStack(alignment: .leading, spacing: 2) {
                    Text(series.merchant)
                      .font(EditorialType.rowTitle)
                      .foregroundStyle(.primary)
                      .lineLimit(1)
                    Text("\(series.cadence.label) · \(series.occurrences) charges")
                      .font(EditorialType.meta)
                      .foregroundStyle(EditorialPalette.mutedText)
                  }
                  Spacer()
                  SplitMoneyText(
                    cents: abs(series.averageAmountCents),
                    redacted: state.privacyMode,
                    wholeSize: 14.5,
                    fractionSize: 12
                  )
                }
                .padding(.vertical, 8)
                EditorialRule(opacity: 0.45)
                  .padding(.leading, 42)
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
    if dollars >= 1_000 {
      let k = dollars / 1_000.0
      return k.truncatingRemainder(dividingBy: 1) == 0 ? "$\(Int(k))k" : String(format: "$%.1fk", k)
    }
    return "$\(Int(dollars.rounded()).formatted())"
  }
}
