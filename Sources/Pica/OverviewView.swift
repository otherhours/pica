import Charts
import PicaCore
import SwiftUI

struct OverviewView: View {
  @Bindable var state: AppState
  @State private var hoveredMonth: String?

  private var scopeLabel: String {
    state.selectedMonth.isEmpty ? "All imported months" : DateHelpers.monthLabel(state.selectedMonth)
  }

  private var activeCashFlowPoint: MonthlyCashFlowPoint? {
    if let hoveredMonth {
      return state.monthlyCashFlow.first { $0.yearMonth == hoveredMonth }
    }
    return state.monthlyCashFlow.last
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        // KPI Strip
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
          KPICard(
            title: "Income",
            subtitle: scopeLabel,
            cents: state.totalIncomeCents,
            accent: AppTheme.incomeColor,
            redacted: state.privacyMode
          )
          KPICard(
            title: "Expenses",
            subtitle: "Excludes transfers",
            cents: state.totalExpenseCents,
            accent: AppTheme.expenseColor,
            redacted: state.privacyMode
          )
          KPICard(
            title: "Net Cash Flow",
            subtitle: state.netCashFlowCents >= 0 ? "Surplus" : "Deficit",
            cents: state.netCashFlowCents,
            accent: state.netCashFlowCents >= 0 ? AppTheme.incomeColor : AppTheme.expenseColor,
            redacted: state.privacyMode,
            showPlus: true
          )
          SavingsRateCard(
            rate: state.savingsRate,
            redacted: state.privacyMode
          )
        }

        // Action Banners if triage / transfers are waiting
        if !state.transferCandidates.isEmpty || !state.uncategorizedTransactions.isEmpty {
          GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
              if !state.transferCandidates.isEmpty {
                CalloutPill(
                  icon: "arrow.left.arrow.right",
                  color: AppTheme.neutralAccent,
                  text: "\(state.transferCandidates.count) likely internal transfer\(state.transferCandidates.count == 1 ? "" : "s") detected",
                  actionLabel: "Review"
                ) {
                  state.selectedSection = .triage
                }
              }
              if !state.uncategorizedTransactions.isEmpty {
                CalloutPill(
                  icon: "tray.full",
                  color: AppTheme.expenseColor,
                  text: "\(state.uncategorizedTransactions.count) uncategorized transaction\(state.uncategorizedTransactions.count == 1 ? "" : "s")",
                  actionLabel: "Triage"
                ) {
                  state.selectedSection = .triage
                }
              }
            }
          }
        }

        // Cash Flow Chart
        VStack(alignment: .leading, spacing: 14) {
          HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
              Text("Monthly Cash Flow")
                .font(.headline)
              Text("Income vs. spending (transfers excluded)")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if let point = activeCashFlowPoint {
              HStack(spacing: 14) {
                Text(DateHelpers.monthLabel(point.yearMonth))
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(.secondary)
                Label {
                  MoneyText(cents: point.incomeCents, redacted: state.privacyMode, wholeDollars: true)
                    .font(.caption.weight(.medium))
                } icon: {
                  Circle().fill(AppTheme.incomeColor).frame(width: 7, height: 7)
                }
                Label {
                  MoneyText(cents: point.expenseCents, redacted: state.privacyMode, wholeDollars: true)
                    .font(.caption.weight(.medium))
                } icon: {
                  Circle().fill(AppTheme.expenseColor).frame(width: 7, height: 7)
                }
              }
              .padding(.horizontal, 12)
              .padding(.vertical, 6)
              .glassEffect(.regular, in: .capsule)
            }
          }

          if state.monthlyCashFlow.isEmpty {
            Text("No income or expense transactions yet.")
              .font(.callout)
              .foregroundStyle(.secondary)
              .frame(maxWidth: .infinity, minHeight: 240)
          } else {
            Chart {
              ForEach(state.monthlyCashFlow) { point in
                BarMark(
                  x: .value("Month", point.yearMonth),
                  y: .value("Amount", Double(point.incomeCents) / 100.0)
                )
                .foregroundStyle(AppTheme.incomeColor.opacity(hoveredMonth == nil || hoveredMonth == point.yearMonth ? 0.88 : 0.35))
                .position(by: .value("Series", "Income"))
                .cornerRadius(4)

                BarMark(
                  x: .value("Month", point.yearMonth),
                  y: .value("Amount", Double(point.expenseCents) / 100.0)
                )
                .foregroundStyle(AppTheme.expenseColor.opacity(hoveredMonth == nil || hoveredMonth == point.yearMonth ? 0.88 : 0.35))
                .position(by: .value("Series", "Expenses"))
                .cornerRadius(4)
              }
            }
            .chartXAxis {
              AxisMarks(values: state.monthlyCashFlow.map(\.yearMonth)) { value in
                AxisValueLabel {
                  if let ym = value.as(String.self) {
                    Text(DateHelpers.monthLabel(ym))
                      .font(.caption)
                  }
                }
              }
            }
            .chartYAxis {
              AxisMarks(position: .leading) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                  .foregroundStyle(Color.primary.opacity(0.12))
                AxisValueLabel {
                  if state.privacyMode {
                    Text("•••").font(.caption).foregroundStyle(.secondary)
                  } else if let dollars = value.as(Double.self) {
                    Text(dollars == 0 ? "$0" : "$\(Int(dollars).formatted())")
                      .font(.caption)
                      .monospacedDigit()
                  }
                }
              }
            }
            .chartXSelection(value: $hoveredMonth)
            .frame(height: 270)
          }
        }
        .padding(18)
        .cardSurface()

        // Lower two-column summary
        HStack(alignment: .top, spacing: 16) {
          // Top Categories
          VStack(alignment: .leading, spacing: 12) {
            HStack {
              Text("Top Spending Categories")
                .font(.headline)
              Spacer()
              Button("See all") {
                state.selectedSection = .spending
              }
              .buttonStyle(.link)
              .font(.caption)
            }

            let top = Array(state.categoryBreakdown.prefix(5))
            if top.isEmpty {
              Text("No expenses in this period.")
                .font(.callout)
                .foregroundStyle(.secondary)
            } else {
              ForEach(top) { item in
                Button {
                  state.selectedCategoryFilter = item.category?.id ?? "__uncategorized__"
                  state.selectedSection = .ledger
                } label: {
                  VStack(alignment: .leading, spacing: 5) {
                    HStack {
                      Circle()
                        .fill(Color(hex: item.colorHex))
                        .frame(width: 8, height: 8)
                      Text(item.displayName)
                        .font(.callout)
                      Spacer()
                      MoneyText(cents: item.amountCents, redacted: state.privacyMode, wholeDollars: true)
                        .font(.callout.weight(.medium))
                      Text("\(Int((item.share * 100).rounded()))%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .frame(width: 34, alignment: .trailing)
                    }
                    GeometryReader { geo in
                      ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.06))
                        Capsule()
                          .fill(Color(hex: item.colorHex).opacity(0.85))
                          .frame(width: max(4, geo.size.width * item.share))
                      }
                    }
                    .frame(height: 5)
                  }
                }
                .buttonStyle(.plain)
              }
            }
          }
          .padding(18)
          .frame(maxWidth: .infinity, alignment: .topLeading)
          .cardSurface()

          // Recurring Snapshot
          VStack(alignment: .leading, spacing: 12) {
            HStack {
              Text("Recurring Bills")
                .font(.headline)
              Spacer()
              Button("View all") {
                state.selectedSection = .recurring
              }
              .buttonStyle(.link)
              .font(.caption)
            }

            let estMonthly = state.recurringSeries.reduce(Int64(0)) { $0 + $1.estimatedMonthlyCents }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
              MoneyText(cents: estMonthly, redacted: state.privacyMode, wholeDollars: true)
                .font(.title3.weight(.semibold))
              Text("est. / month")
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            let items = Array(state.recurringSeries.prefix(5))
            if items.isEmpty {
              Text("Import at least 2 months of data to detect subscriptions and bills.")
                .font(.callout)
                .foregroundStyle(.secondary)
            } else {
              ForEach(items) { series in
                HStack {
                  VStack(alignment: .leading, spacing: 1) {
                    Text(series.merchant)
                      .font(.callout)
                    Text("\(series.cadence.label) · \(series.occurrences) charges")
                      .font(.caption2)
                      .foregroundStyle(.secondary)
                  }
                  Spacer()
                  MoneyText(cents: abs(series.averageAmountCents), redacted: state.privacyMode)
                    .font(.callout.weight(.medium))
                }
              }
            }
          }
          .padding(18)
          .frame(maxWidth: .infinity, alignment: .topLeading)
          .cardSurface()
        }
      }
      .padding(24)
    }
    .scrollEdgeEffectStyle(.soft, for: .top)
  }
}

private struct KPICard: View {
  let title: String
  let subtitle: String
  let cents: Int64
  let accent: Color
  let redacted: Bool
  var showPlus: Bool = false

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Circle().fill(accent).frame(width: 7, height: 7)
        Text(title)
          .font(.caption.weight(.medium))
          .foregroundStyle(.secondary)
      }
      MoneyText(cents: cents, redacted: redacted, showPlus: showPlus, wholeDollars: false)
        .font(.title2.weight(.semibold))
      Text(subtitle)
        .font(.caption2)
        .foregroundStyle(.tertiary)
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardSurface()
  }
}

private struct SavingsRateCard: View {
  let rate: Double?
  let redacted: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Circle().fill(AppTheme.neutralAccent).frame(width: 7, height: 7)
        Text("Savings Rate")
          .font(.caption.weight(.medium))
          .foregroundStyle(.secondary)
      }
      Text(displayText)
        .font(.title2.weight(.semibold))
        .monospacedDigit()
      Text("Net ÷ Income")
        .font(.caption2)
        .foregroundStyle(.tertiary)
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardSurface()
  }

  private var displayText: String {
    if redacted { return "••%" }
    guard let rate else { return "—" }
    return "\(Int((rate * 100).rounded()))%"
  }
}

private struct CalloutPill: View {
  let icon: String
  let color: Color
  let text: String
  let actionLabel: String
  let action: () -> Void

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: icon)
        .foregroundStyle(color)
      Text(text)
        .font(.callout)
      Spacer()
      Button(actionLabel, action: action)
        .buttonStyle(.glass)
        .controlSize(.small)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .glassEffect(.regular.tint(color.opacity(0.10)), in: .rect(cornerRadius: 13))
  }
}
