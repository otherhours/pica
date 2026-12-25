import PicaCore
import SwiftUI

struct FlowsView: View {
  @Bindable var state: AppState

  private var summary: MoneyFlowSummary {
    state.moneyFlowSummary
  }

  private var scopeLabel: String {
    if !state.selectedMonth.isEmpty {
      return DateHelpers.monthLabel(state.selectedMonth)
    }
    if !state.selectedYear.isEmpty {
      return state.selectedYear
    }
    return "All imported months"
  }

  var body: some View {
    ZStack {
      EditorialCanvas(
        primaryGlow: AppTheme.neutralAccent,
        secondaryGlow: AppTheme.incomeColor,
        glowX: 0.25
      )

      ScrollView {
        VStack(alignment: .leading, spacing: 28) {
          heroSection
          flowDiagramSection
          lowerColumns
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
          cents: summary.netSavedCents,
          redacted: state.privacyMode,
          wholeSize: EditorialType.heroWhole,
          fractionSize: EditorialType.heroFraction,
          showPlus: true,
          color: state.privacyMode
            ? EditorialPalette.mutedText
            : (summary.netSavedCents >= 0 ? .primary : EditorialPalette.terracottaText),
          tracking: -1.8
        )

        Text(summary.netSavedCents >= 0 ? "Retained" : "Over-spent")
          .font(EditorialType.body.weight(.semibold))
          .foregroundStyle(summary.netSavedCents >= 0 ? EditorialPalette.emeraldText : EditorialPalette.terracottaText)
          .padding(.horizontal, 11)
          .padding(.vertical, 4)
          .background(
            Capsule().fill((summary.netSavedCents >= 0 ? AppTheme.incomeColor : AppTheme.expenseColor).opacity(0.15))
          )

        Spacer()

        if state.highConfidenceTransferCount > 0 {
          EditorialActionPill(
            title: "Auto-link \(state.highConfidenceTransferCount) transfer\(state.highConfidenceTransferCount == 1 ? "" : "s")",
            icon: "arrow.left.arrow.right",
            tint: AppTheme.neutralAccent
          ) {
            state.autoLinkTransfers()
          }
        }
      }

      HStack(spacing: 14) {
        HStack(spacing: 6) {
          Circle().fill(EditorialPalette.emeraldBright).frame(width: 6.5, height: 6.5).accessibilityHidden(true)
          Text("In \(MoneyFormatter.format(cents: summary.totalInflowCents, wholeDollars: true, redacted: state.privacyMode))")
            .monospacedDigit()
        }
        EditorialDot()
        HStack(spacing: 6) {
          Circle().fill(EditorialPalette.terracottaBright).frame(width: 6.5, height: 6.5).accessibilityHidden(true)
          Text("Out \(MoneyFormatter.format(cents: summary.totalOutflowCents, wholeDollars: true, redacted: state.privacyMode))")
            .monospacedDigit()
        }
        EditorialDot()
        HStack(spacing: 6) {
          Circle().fill(EditorialPalette.slateBright).frame(width: 6.5, height: 6.5).accessibilityHidden(true)
          Text("Transfers excluded \(MoneyFormatter.format(cents: summary.internalTransferVolumeCents, wholeDollars: true, redacted: state.privacyMode))")
            .monospacedDigit()
        }
        EditorialDot()
        Text(scopeLabel)
      }
      .font(EditorialType.body)
      .foregroundStyle(EditorialPalette.mutedText)
    }
  }

  private var flowDiagramSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Money Flow")
          .font(EditorialType.sectionTitle)
        Text("Works automatically from accounts — categories enrich it further")
          .font(EditorialType.meta)
          .foregroundStyle(EditorialPalette.mutedText)
        Spacer()
      }

      if summary.totalInflowCents == 0 && summary.totalOutflowCents == 0 {
        Text("No inflows or outflows in this period.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
          .frame(maxWidth: .infinity, minHeight: 200)
      } else {
        FlowRibbonView(summary: summary, redacted: state.privacyMode)
          .frame(minHeight: 280)
          .padding(20)
          .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(EditorialPalette.subtleFill))
          .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
      }
    }
  }

  private var lowerColumns: some View {
    VStack(spacing: 0) {
      EditorialRule()
        .padding(.bottom, 22)

      HStack(alignment: .top, spacing: 36) {
        VStack(alignment: .leading, spacing: 14) {
          Text("Internal Account Moves")
            .font(EditorialType.sectionTitle)

          if summary.transferFlows.isEmpty {
            Text("No linked transfer pairs in this window. Auto-link matches opposite amounts across accounts within 3 days.")
              .font(EditorialType.body)
              .foregroundStyle(EditorialPalette.mutedText)
          } else {
            VStack(spacing: 0) {
              ForEach(summary.transferFlows) { pair in
                HStack(spacing: 12) {
                  EditorialIconTile(symbol: "arrow.left.arrow.right", tint: EditorialPalette.slateBright, size: 32)
                  VStack(alignment: .leading, spacing: 2) {
                    Text("\(pair.fromAccountName) → \(pair.toAccountName)")
                      .font(EditorialType.rowTitle)
                    Text("\(pair.count) transfer\(pair.count == 1 ? "" : "s") excluded from cash flow")
                      .font(EditorialType.meta)
                      .foregroundStyle(EditorialPalette.mutedText)
                  }
                  Spacer()
                  SplitMoneyText(
                    cents: pair.amountCents,
                    redacted: state.privacyMode,
                    wholeSize: 15,
                    fractionSize: 12
                  )
                }
                .padding(.vertical, 9)
                EditorialRule(opacity: 0.45)
                  .padding(.leading, 44)
              }
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)

        VStack(alignment: .leading, spacing: 14) {
          HStack {
            Text("Biggest Movers")
              .font(EditorialType.sectionTitle)
            Spacer()
            Button("Inspect Ledger") {
              state.selectedSection = .ledger
            }
            .buttonStyle(.plain)
            .font(EditorialType.controlRegular)
            .foregroundStyle(EditorialPalette.mutedText)
          }

          if let variance = state.activeMonthVariance, !variance.topDrivers.isEmpty {
            Text("Top non-transfer rows in \(DateHelpers.monthLabel(variance.yearMonth))")
              .font(EditorialType.meta)
              .foregroundStyle(EditorialPalette.mutedText)
            VStack(spacing: 0) {
              ForEach(variance.topDrivers) { driver in
                HStack(spacing: 12) {
                  VStack(alignment: .leading, spacing: 2) {
                    Text(driver.transaction.cleanMerchant)
                      .font(EditorialType.rowTitle)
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
                .padding(.vertical, 9)
                EditorialRule(opacity: 0.45)
              }
            }
          } else {
            Text("Import a month of transactions to inspect its biggest drivers.")
              .font(EditorialType.body)
              .foregroundStyle(EditorialPalette.mutedText)
          }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
      }
    }
  }
}

/// Pure SwiftUI proportional Sankey-style ribbon diagram: Inflow Sources -> Pool -> Outflow Buckets & Net Saved.
private struct FlowRibbonView: View {
  let summary: MoneyFlowSummary
  let redacted: Bool

  private var leftNodes: [(label: String, cents: Int64, color: Color)] {
    let top = Array(summary.inflowByAccount.prefix(5))
    let rest = summary.inflowByAccount.dropFirst(5).reduce(Int64(0)) { $0 + $1.amountCents }
    var nodes = top.map { ($0.accountName, $0.amountCents, EditorialPalette.emeraldBright) }
    if rest > 0 { nodes.append(("Other Inflows", rest, EditorialPalette.emeraldDeep)) }
    if summary.totalInflowCents == 0 && summary.totalOutflowCents > 0 {
      nodes.append(("From Balances", summary.totalOutflowCents, EditorialPalette.slateBright))
    }
    return nodes
  }

  private var rightNodes: [(label: String, cents: Int64, color: Color)] {
    let top = Array(summary.outflowBuckets.prefix(6))
    let rest = summary.outflowBuckets.dropFirst(6).reduce(Int64(0)) { $0 + $1.amountCents }
    var nodes = top.map { ($0.label, $0.amountCents, EditorialPalette.accessibleText(for: $0.colorHex)) }
    if rest > 0 { nodes.append(("Other Outflows", rest, EditorialPalette.terracottaDeep)) }
    if summary.netSavedCents > 0 {
      nodes.insert(("Net Saved", summary.netSavedCents, EditorialPalette.emeraldBright), at: 0)
    }
    return nodes
  }

  var body: some View {
    HStack(alignment: .center, spacing: 0) {
      // Left labels (Inflows)
      VStack(alignment: .trailing, spacing: 14) {
        ForEach(Array(leftNodes.enumerated()), id: \.offset) { _, node in
          VStack(alignment: .trailing, spacing: 1) {
            Text(node.label)
              .font(EditorialType.controlRegular)
              .foregroundStyle(.primary)
              .lineLimit(1)
            Text(MoneyFormatter.format(cents: node.cents, wholeDollars: true, redacted: redacted))
              .font(EditorialType.meta)
              .foregroundStyle(EditorialPalette.mutedText)
              .monospacedDigit()
          }
        }
      }
      .frame(width: 170, alignment: .trailing)

      // Center ribbon Canvas
      Canvas { context, size in
        let totalLeft = max(Int64(1), leftNodes.reduce(0) { $0 + $1.cents })
        let totalRight = max(Int64(1), rightNodes.reduce(0) { $0 + $1.cents })
        let gap: CGFloat = 10
        let leftUsable = max(40, size.height - gap * CGFloat(max(0, leftNodes.count - 1)))
        let rightUsable = max(40, size.height - gap * CGFloat(max(0, rightNodes.count - 1)))
        let midX = size.width / 2
        let nodeW: CGFloat = 10

        var curLY: CGFloat = 0
        var poolLY: CGFloat = (size.height - min(size.height, leftUsable)) / 2
        let poolLH = min(size.height, leftUsable)
        for node in leftNodes {
          let h = max(6, leftUsable * CGFloat(Double(node.cents) / Double(totalLeft)))
          let pH = max(4, poolLH * CGFloat(Double(node.cents) / Double(totalLeft)))
          let nodeRect = CGRect(x: 8, y: curLY, width: nodeW, height: h)
          context.fill(Path(roundedRect: nodeRect, cornerRadius: 3), with: .color(node.color))

          var ribbon = Path()
          let x0 = nodeRect.maxX
          let x1 = midX - 6
          ribbon.move(to: CGPoint(x: x0, y: curLY))
          ribbon.addCurve(to: CGPoint(x: x1, y: poolLY), control1: CGPoint(x: (x0 + x1) / 2, y: curLY), control2: CGPoint(x: (x0 + x1) / 2, y: poolLY))
          ribbon.addLine(to: CGPoint(x: x1, y: poolLY + pH))
          ribbon.addCurve(to: CGPoint(x: x0, y: curLY + h), control1: CGPoint(x: (x0 + x1) / 2, y: poolLY + pH), control2: CGPoint(x: (x0 + x1) / 2, y: curLY + h))
          ribbon.closeSubpath()
          context.fill(ribbon, with: .color(node.color.opacity(0.28)))

          curLY += h + gap
          poolLY += pH
        }

        // Center bar
        let centerRect = CGRect(x: midX - 5, y: 0, width: 10, height: size.height)
        context.fill(Path(roundedRect: centerRect, cornerRadius: 4), with: .color(EditorialPalette.slateBright.opacity(0.65)))

        var curRY: CGFloat = 0
        var poolRY: CGFloat = (size.height - min(size.height, rightUsable)) / 2
        let poolRH = min(size.height, rightUsable)
        for node in rightNodes {
          let h = max(6, rightUsable * CGFloat(Double(node.cents) / Double(totalRight)))
          let pH = max(4, poolRH * CGFloat(Double(node.cents) / Double(totalRight)))
          let nodeRect = CGRect(x: size.width - 18, y: curRY, width: nodeW, height: h)
          context.fill(Path(roundedRect: nodeRect, cornerRadius: 3), with: .color(node.color))

          var ribbon = Path()
          let x0 = midX + 6
          let x1 = nodeRect.minX
          ribbon.move(to: CGPoint(x: x0, y: poolRY))
          ribbon.addCurve(to: CGPoint(x: x1, y: curRY), control1: CGPoint(x: (x0 + x1) / 2, y: poolRY), control2: CGPoint(x: (x0 + x1) / 2, y: curRY))
          ribbon.addLine(to: CGPoint(x: x1, y: curRY + h))
          ribbon.addCurve(to: CGPoint(x: x0, y: poolRY + pH), control1: CGPoint(x: (x0 + x1) / 2, y: curRY + h), control2: CGPoint(x: (x0 + x1) / 2, y: poolRY + pH))
          ribbon.closeSubpath()
          context.fill(ribbon, with: .color(node.color.opacity(0.28)))

          curRY += h + gap
          poolRY += pH
        }
      }
      .frame(maxWidth: .infinity, minHeight: 240)
      .padding(.horizontal, 12)

      // Right labels (Outflows + Net Saved)
      VStack(alignment: .leading, spacing: 10) {
        ForEach(Array(rightNodes.enumerated()), id: \.offset) { _, node in
          VStack(alignment: .leading, spacing: 1) {
            Text(node.label)
              .font(EditorialType.controlRegular)
              .foregroundStyle(.primary)
              .lineLimit(1)
            Text(MoneyFormatter.format(cents: node.cents, wholeDollars: true, redacted: redacted))
              .font(EditorialType.meta)
              .foregroundStyle(EditorialPalette.mutedText)
              .monospacedDigit()
          }
        }
      }
      .frame(width: 190, alignment: .leading)
    }
  }
}
