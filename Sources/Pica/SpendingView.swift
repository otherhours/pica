import Charts
import PicaCore
import SwiftUI

struct SpendingView: View {
  @Bindable var state: AppState

  private var totalSpent: Int64 {
    state.categoryBreakdown.reduce(0) { $0 + $1.amountCents }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        HStack(alignment: .top, spacing: 20) {
          // Donut Chart
          VStack(alignment: .leading, spacing: 14) {
            Text("Spending Mix")
              .font(.headline)

            if state.categoryBreakdown.isEmpty {
              Text("No expenses recorded for this period.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 280)
            } else {
              ZStack {
                Chart(state.categoryBreakdown) { item in
                  SectorMark(
                    angle: .value("Amount", Double(item.amountCents) / 100.0),
                    innerRadius: .ratio(0.60),
                    angularInset: 1.5
                  )
                  .cornerRadius(4)
                  .foregroundStyle(Color(hex: item.colorHex))
                }
                .frame(height: 290)

                VStack(spacing: 2) {
                  Text("Total Spent")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                  MoneyText(cents: totalSpent, redacted: state.privacyMode, wholeDollars: true)
                    .font(.title2.weight(.semibold))
                  Text(state.selectedMonth.isEmpty ? "All months" : DateHelpers.monthLabel(state.selectedMonth))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                }
              }
            }
          }
          .padding(20)
          .frame(maxWidth: 420)
          .cardSurface()

          // Category Breakdown List
          VStack(alignment: .leading, spacing: 12) {
            HStack {
              Text("By Category")
                .font(.headline)
              Spacer()
              Text("Click any row to filter Ledger")
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Divider()

            ForEach(state.categoryBreakdown) { item in
              Button {
                state.selectedCategoryFilter = item.category?.id ?? "__uncategorized__"
                state.selectedSection = .ledger
              } label: {
                VStack(alignment: .leading, spacing: 6) {
                  HStack(spacing: 10) {
                    Circle()
                      .fill(Color(hex: item.colorHex))
                      .frame(width: 9, height: 9)
                    Text(item.displayName)
                      .font(.body)
                    Text("\(item.transactionCount)")
                      .font(.caption2)
                      .foregroundStyle(.secondary)
                      .padding(.horizontal, 6)
                      .padding(.vertical, 2)
                      .background(Capsule().fill(Color.primary.opacity(0.06)))
                    Spacer()
                    MoneyText(cents: item.amountCents, redacted: state.privacyMode)
                      .font(.body.weight(.medium))
                    Text("\(String(format: "%.1f", item.share * 100))%")
                      .font(.caption)
                      .foregroundStyle(.secondary)
                      .monospacedDigit()
                      .frame(width: 44, alignment: .trailing)
                  }
                  GeometryReader { geo in
                    ZStack(alignment: .leading) {
                      Capsule().fill(Color.primary.opacity(0.06))
                      Capsule()
                        .fill(Color(hex: item.colorHex))
                        .frame(width: max(4, geo.size.width * item.share))
                    }
                  }
                  .frame(height: 6)
                }
                .padding(.vertical, 4)
              }
              .buttonStyle(.plain)
            }
          }
          .padding(20)
          .frame(maxWidth: .infinity, alignment: .topLeading)
          .cardSurface()
        }
      }
      .padding(24)
    }
    .scrollEdgeEffectStyle(.soft, for: .top)
  }
}
