import Charts
import PicaCore
import SwiftUI

struct SpendingView: View {
  @Bindable var state: AppState
  @State private var hoveredCategoryId: String?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var totalSpent: Int64 {
    state.categoryBreakdown.reduce(0) { $0 + $1.amountCents }
  }

  private var activeItem: CategorySpend? {
    guard let hoveredCategoryId else { return nil }
    return state.categoryBreakdown.first { $0.id == hoveredCategoryId }
  }

  private var totalTxCount: Int {
    state.categoryBreakdown.reduce(0) { $0 + $1.transactionCount }
  }

  private var maxCategoryAmount: Int64 {
    state.categoryBreakdown.map(\.amountCents).max() ?? 1
  }

  var body: some View {
    ZStack {
      EditorialCanvas(
        primaryGlow: activeItem.map { Color(hex: $0.colorHex) } ?? AppTheme.neutralAccent,
        secondaryGlow: AppTheme.expenseColor,
        glowX: 0.30
      )
      .animation(editorialMotion(.easeOut(duration: 0.25), reduceMotion: reduceMotion), value: hoveredCategoryId)

      ScrollView {
        VStack(alignment: .leading, spacing: 28) {
          VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
              SplitMoneyText(
                cents: activeItem?.amountCents ?? totalSpent,
                redacted: state.privacyMode,
                wholeSize: EditorialType.heroWhole,
                fractionSize: EditorialType.heroFraction,
                tracking: -1.8
              )
              if let active = activeItem {
                let textTint = EditorialPalette.accessibleText(for: active.colorHex)
                Text("\(active.displayName) · \(String(format: "%.1f", active.share * 100))%")
                  .font(EditorialType.body.weight(.semibold))
                  .foregroundStyle(textTint)
                  .padding(.horizontal, 11)
                  .padding(.vertical, 4)
                  .background(Capsule().fill(Color(hex: active.colorHex).opacity(0.18)))
              }
            }
            .animation(editorialMotion(.easeOut(duration: 0.14), reduceMotion: reduceMotion), value: hoveredCategoryId)

            HStack(spacing: 14) {
              Text("\(totalTxCount.formatted()) expense\(totalTxCount == 1 ? "" : "s")")
                .monospacedDigit()
              EditorialDot()
              Text("\(state.categoryBreakdown.count) categories")
                .monospacedDigit()
              EditorialDot()
              Text(state.selectedMonth.isEmpty ? "All imported months" : DateHelpers.monthLabel(state.selectedMonth))
            }
            .font(.system(size: 13.5))
            .foregroundStyle(EditorialPalette.mutedText)
          }

          if state.categoryBreakdown.isEmpty {
            Text("No expenses recorded for this period.")
              .font(EditorialType.body)
              .foregroundStyle(EditorialPalette.mutedText)
              .frame(maxWidth: .infinity, minHeight: 280)
          } else {
            EditorialRule()

            // Adapts cleanly on 960px minimum window vs wide desktop
            ViewThatFits(in: .horizontal) {
              HStack(alignment: .top, spacing: 44) {
                donutChart(size: 292)
                categoryList
                  .frame(minWidth: 420, maxWidth: .infinity, alignment: .topLeading)
              }

              VStack(alignment: .center, spacing: 28) {
                donutChart(size: 256)
                categoryList
                  .frame(maxWidth: .infinity, alignment: .topLeading)
              }
            }
          }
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

  private func donutChart(size: CGFloat) -> some View {
    ZStack {
      Chart(state.categoryBreakdown) { item in
        let isFocused = hoveredCategoryId == nil || hoveredCategoryId == item.id
        SectorMark(
          angle: .value("Amount", Double(item.amountCents) / 100.0),
          innerRadius: .ratio(0.68),
          outerRadius: .ratio(hoveredCategoryId == item.id ? 1.0 : 0.94),
          angularInset: 2.0
        )
        .cornerRadius(6)
        .foregroundStyle(Color(hex: item.colorHex))
        .opacity(isFocused ? 0.96 : 0.24)
      }
      .animation(editorialMotion(.spring(duration: 0.24, bounce: 0.15), reduceMotion: reduceMotion), value: hoveredCategoryId)
      .frame(width: size, height: size)
      .accessibilityLabel("Spending mix by category donut chart")

      VStack(spacing: 4) {
        Text(activeItem?.displayName ?? "Total Spent")
          .font(EditorialType.meta.weight(.medium))
          .foregroundStyle(EditorialPalette.mutedText)
          .lineLimit(1)
        SplitMoneyText(
          cents: activeItem?.amountCents ?? totalSpent,
          redacted: state.privacyMode,
          wholeSize: 24,
          fractionSize: 14
        )
        Text(
          activeItem.map { "\(String(format: "%.1f", $0.share * 100))% · \($0.transactionCount) tx" }
            ?? (state.selectedMonth.isEmpty ? "All months" : DateHelpers.monthLabel(state.selectedMonth))
        )
        .font(EditorialType.meta)
        .foregroundStyle(EditorialPalette.mutedText)
        .monospacedDigit()
      }
      .frame(maxWidth: size * 0.52)
    }
    .padding(.top, 6)
  }

  private var categoryList: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text("By Category")
          .font(EditorialType.sectionTitle)
        Spacer()
        Text("Click to inspect in Ledger")
          .font(EditorialType.meta)
          .foregroundStyle(EditorialPalette.mutedText)
      }
      .padding(.bottom, 8)

      ForEach(state.categoryBreakdown) { item in
        let isHovered = hoveredCategoryId == item.id
        Button {
          state.selectedCategoryFilter = item.category?.id ?? "__uncategorized__"
          state.selectedSection = .ledger
        } label: {
          VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
              EditorialIconTile(
                symbol: EditorialGlyphs.forCategory(item.displayName),
                tint: EditorialPalette.accessibleText(for: item.colorHex),
                size: 34
              )
              VStack(alignment: .leading, spacing: 2) {
                Text(item.displayName)
                  .font(EditorialType.rowTitle.weight(isHovered ? .semibold : .medium))
                  .foregroundStyle(.primary)
                Text("\(item.transactionCount.formatted()) transaction\(item.transactionCount == 1 ? "" : "s")")
                  .font(EditorialType.meta)
                  .foregroundStyle(EditorialPalette.mutedText)
              }
              Spacer()
              SplitMoneyText(
                cents: item.amountCents,
                redacted: state.privacyMode,
                wholeSize: 15,
                fractionSize: 12
              )
              Text("\(String(format: "%.1f", item.share * 100))%")
                .font(EditorialType.meta)
                .foregroundStyle(EditorialPalette.mutedText)
                .monospacedDigit()
                .frame(width: 48, alignment: .trailing)
            }
            GeometryReader { geo in
              ZStack(alignment: .leading) {
                Capsule().fill(EditorialPalette.hairline)
                Capsule()
                  .fill(Color(hex: item.colorHex))
                  .opacity(hoveredCategoryId == nil || isHovered ? 0.92 : 0.30)
                  .frame(width: max(5, geo.size.width * (Double(item.amountCents) / Double(max(1, maxCategoryAmount)))))
              }
            }
            .frame(height: 4)
            .padding(.leading, 46)
          }
          .padding(.horizontal, 10)
          .padding(.vertical, 8)
          .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .fill(isHovered ? EditorialPalette.hoverFill : .clear)
          )
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
          withAnimation(editorialMotion(.easeOut(duration: 0.14), reduceMotion: reduceMotion)) {
            hoveredCategoryId = hovering ? item.id : (hoveredCategoryId == item.id ? nil : hoveredCategoryId)
          }
        }
        .accessibilityHint("Filters Ledger to \(item.displayName)")
      }
    }
  }
}
