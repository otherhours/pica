import Charts
import PicaCore
import SwiftUI

private enum BalanceChartMode: String, CaseIterable, Identifiable {
  case total = "Total"
  case allocation = "Cash vs Investments"
  case flowLines = "Flow Lines"

  var id: String { rawValue }
}

struct BalancesView: View {
  @Bindable var state: AppState
  @State private var chartMode: BalanceChartMode = .total
  @State private var hoveredDate: String?
  @State private var showManualSheet = false
  @State private var expandedAccountId: String?
  @Namespace private var chartTabNS
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var trendPoints: [BalanceTrendPoint] {
    state.balanceTrendSeries
  }

  private var activePoint: BalanceTrendPoint? {
    if let hoveredDate {
      return trendPoints.first { $0.asOfDate == hoveredDate }
    }
    return trendPoints.last
  }

  private var deltaFromFirst: Int64? {
    guard trendPoints.count >= 2,
          let first = trendPoints.first,
          let current = activePoint,
          current.asOfDate != first.asOfDate else {
      return nil
    }
    return current.totalCents - first.totalCents
  }

  var body: some View {
    ZStack {
      EditorialCanvas(
        primaryGlow: AppTheme.incomeColor,
        secondaryGlow: AppTheme.neutralAccent,
        glowX: 0.22
      )

      ScrollView {
        VStack(alignment: .leading, spacing: 28) {
          heroSection
          chartSection
          accountsSection
        }
        .padding(.horizontal, 36)
        .padding(.top, 26)
        .padding(.bottom, 48)
        .frame(maxWidth: 1120, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
      }
      .scrollEdgeEffectStyle(.soft, for: .top)
    }
    .sheet(isPresented: $showManualSheet) {
      ManualSnapshotSheet(state: state)
    }
  }

  private var heroSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .center, spacing: 14) {
        if let point = activePoint {
          SplitMoneyText(
            cents: point.totalCents,
            redacted: state.privacyMode,
            wholeSize: EditorialType.heroWhole,
            fractionSize: EditorialType.heroFraction,
            color: state.privacyMode ? EditorialPalette.mutedText : .primary,
            tracking: -1.8
          )
        } else {
          Text(state.privacyMode ? "$••••" : "No snapshots yet")
            .font(.system(size: 40, weight: .semibold, design: .rounded))
            .tracking(-1.0)
            .foregroundStyle(.primary)
        }

        if let delta = deltaFromFirst, !state.privacyMode {
          Text("\(MoneyFormatter.format(cents: delta, showPlus: true, wholeDollars: true)) since \(DateHelpers.shortDateLabel(trendPoints.first?.asOfDate ?? ""))")
            .font(EditorialType.body.weight(.semibold))
            .foregroundStyle(delta >= 0 ? EditorialPalette.emeraldText : EditorialPalette.terracottaText)
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .background(
              Capsule().fill((delta >= 0 ? AppTheme.incomeColor : AppTheme.expenseColor).opacity(0.14))
            )
        }

        Spacer()

        HStack(spacing: 8) {
          EditorialActionPill(title: "Record Balance", icon: "plus", tint: AppTheme.incomeColor) {
            showManualSheet = true
          }
          EditorialActionPill(title: "Import CSV", icon: "square.and.arrow.down") {
            state.presentCSVImporter()
          }
        }
      }

      if let point = activePoint {
        HStack(spacing: 14) {
          HStack(spacing: 6) {
            Circle().fill(EditorialPalette.emeraldBright).frame(width: 6.5, height: 6.5).accessibilityHidden(true)
            Text("Cash \(MoneyFormatter.format(cents: point.cashCents, wholeDollars: true, redacted: state.privacyMode))")
              .monospacedDigit()
          }
          EditorialDot()
          HStack(spacing: 6) {
            Circle().fill(EditorialPalette.slateBright).frame(width: 6.5, height: 6.5).accessibilityHidden(true)
            Text("Investments \(MoneyFormatter.format(cents: point.investmentCents, wholeDollars: true, redacted: state.privacyMode))")
              .monospacedDigit()
          }
          if point.debtCents != 0 {
            EditorialDot()
            HStack(spacing: 6) {
              Circle().fill(EditorialPalette.terracottaBright).frame(width: 6.5, height: 6.5).accessibilityHidden(true)
              Text("Cards \(MoneyFormatter.format(cents: point.debtCents, wholeDollars: true, redacted: state.privacyMode))")
                .monospacedDigit()
            }
          }
          EditorialDot()
          Text("As of \(DateHelpers.shortDateLabel(point.asOfDate))")
        }
        .font(EditorialType.body)
        .foregroundStyle(EditorialPalette.mutedText)
      } else {
        Text("Drop a Fidelity Balances CSV or record a quick monthly check-in to track net worth alongside cash flow.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
      }
    }
  }

  private var chartSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .center, spacing: 12) {
        Text(chartMode == .flowLines ? "Cumulative Flow by Account" : "Balance Trajectory")
          .font(EditorialType.sectionTitle)
        Text(chartMode == .flowLines
             ? "Anchored at $0 for imported window"
             : "Forward-filled across snapshot dates")
          .font(EditorialType.meta)
          .foregroundStyle(EditorialPalette.mutedText)
        Spacer()
        EditorialSlidingTabs(
          options: BalanceChartMode.allCases,
          selection: $chartMode,
          label: { $0.rawValue },
          namespace: chartTabNS,
          idPrefix: "balanceChartMode"
        )
      }

      if chartMode == .flowLines {
        flowLinesChart
      } else if trendPoints.isEmpty {
        emptyChartHint
      } else if chartMode == .total {
        totalBalanceChart
      } else {
        allocationChart
      }
    }
  }

  private var totalBalanceChart: some View {
    Chart(trendPoints) { pt in
      AreaMark(
        x: .value("Date", pt.asOfDate),
        y: .value("Balance", Double(pt.totalCents) / 100.0)
      )
      .interpolationMethod(.catmullRom)
      .foregroundStyle(
        LinearGradient(
          colors: [EditorialPalette.emeraldBright.opacity(0.28), EditorialPalette.emeraldBright.opacity(0.02)],
          startPoint: .top,
          endPoint: .bottom
        )
      )

      LineMark(
        x: .value("Date", pt.asOfDate),
        y: .value("Balance", Double(pt.totalCents) / 100.0)
      )
      .interpolationMethod(.catmullRom)
      .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
      .foregroundStyle(EditorialPalette.emeraldBright)

      PointMark(
        x: .value("Date", pt.asOfDate),
        y: .value("Balance", Double(pt.totalCents) / 100.0)
      )
      .symbolSize(hoveredDate == pt.asOfDate ? 56 : 26)
      .foregroundStyle(EditorialPalette.emeraldBright)

      if let hoveredDate, hoveredDate == pt.asOfDate {
        RuleMark(x: .value("Hover", hoveredDate))
          .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
          .foregroundStyle(EditorialPalette.mutedText.opacity(0.35))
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
    .chartXAxis {
      AxisMarks(values: .automatic(desiredCount: 6)) { value in
        AxisValueLabel {
          if let iso = value.as(String.self) {
            Text(shortMonthDay(iso))
              .font(EditorialType.meta)
              .foregroundStyle(EditorialPalette.mutedText)
          }
        }
      }
    }
    .chartOverlay { proxy in
      GeometryReader { geo in
        Rectangle()
          .fill(.clear)
          .contentShape(Rectangle())
          .onContinuousHover { phase in
            switch phase {
            case .active(let location):
              guard let plotFrame = proxy.plotFrame else { return }
              let x = location.x - geo[plotFrame].origin.x
              if let iso: String = proxy.value(atX: x) {
                withAnimation(editorialMotion(.easeOut(duration: 0.08), reduceMotion: reduceMotion)) {
                  hoveredDate = iso
                }
              }
            case .ended:
              withAnimation(editorialMotion(.easeOut(duration: 0.14), reduceMotion: reduceMotion)) {
                hoveredDate = nil
              }
            }
          }
      }
    }
    .frame(height: 256)
  }

  private var allocationChart: some View {
    Chart {
      ForEach(trendPoints) { pt in
        BarMark(
          x: .value("Date", pt.asOfDate),
          y: .value("Amount", Double(max(0, pt.cashCents)) / 100.0)
        )
        .foregroundStyle(by: .value("Bucket", "Cash"))
        .cornerRadius(4)

        BarMark(
          x: .value("Date", pt.asOfDate),
          y: .value("Amount", Double(max(0, pt.investmentCents)) / 100.0)
        )
        .foregroundStyle(by: .value("Bucket", "Investments"))
        .cornerRadius(4)

        if pt.debtCents < 0 {
          LineMark(
            x: .value("Date", pt.asOfDate),
            y: .value("Amount", Double(pt.debtCents) / 100.0)
          )
          .foregroundStyle(EditorialPalette.terracottaBright)
          .lineStyle(StrokeStyle(lineWidth: 2))
        }
      }
    }
    .chartForegroundStyleScale([
      "Cash": EditorialPalette.emeraldBright,
      "Investments": EditorialPalette.slateBright,
    ])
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
    .chartXAxis {
      AxisMarks(values: .automatic(desiredCount: 6)) { value in
        AxisValueLabel {
          if let iso = value.as(String.self) {
            Text(shortMonthDay(iso))
              .font(EditorialType.meta)
              .foregroundStyle(EditorialPalette.mutedText)
          }
        }
      }
    }
    .frame(height: 256)
  }

  private var flowLinesChart: some View {
    let series = state.cumulativeAccountFlows
    if series.isEmpty {
      return AnyView(emptyChartHint)
    }
    return AnyView(
      Chart(series) { pt in
        LineMark(
          x: .value("Month", pt.yearMonth),
          y: .value("Cumulative", Double(pt.cumulativeNetCents) / 100.0),
          series: .value("Account", pt.accountName)
        )
        .foregroundStyle(by: .value("Account", pt.accountName))
        .lineStyle(StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
        .interpolationMethod(.catmullRom)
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
      .chartXAxis {
        AxisMarks(values: .automatic(desiredCount: 6)) { value in
          AxisValueLabel {
            if let ym = value.as(String.self) {
              Text(DateHelpers.monthLabel(ym))
                .font(EditorialType.meta)
                .foregroundStyle(EditorialPalette.mutedText)
            }
          }
        }
      }
      .frame(height: 256)
    )
  }

  private var emptyChartHint: some View {
    VStack(spacing: 10) {
      Image(systemName: "chart.xyaxis.line")
        .font(.system(size: 26))
        .foregroundStyle(EditorialPalette.mutedText)
        .accessibilityHidden(true)
      Text("Add a balance snapshot to start tracking net worth over time.")
        .font(EditorialType.body)
        .foregroundStyle(EditorialPalette.mutedText)
      Text("Switch to “Flow Lines” to inspect cumulative cash movement from your CSVs.")
        .font(EditorialType.meta)
        .foregroundStyle(EditorialPalette.mutedText)
    }
    .frame(maxWidth: .infinity, minHeight: 220)
    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(EditorialPalette.subtleFill))
    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
  }

  private var accountsSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      EditorialRule()
        .padding(.bottom, 6)

      HStack {
        Text("Accounts")
          .font(EditorialType.sectionTitle)
        Spacer()
        Text("\(state.snapshots.count) snapshots stored locally")
          .font(EditorialType.meta)
          .foregroundStyle(EditorialPalette.mutedText)
      }

      if state.accounts.isEmpty {
        Text("Import a bank CSV or Fidelity Balances file to add your first account.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
      } else {
        let latestMap = Dictionary(uniqueKeysWithValues: state.latestAccountBalances.map { ($0.account.id, $0) })
        VStack(spacing: 0) {
          ForEach(state.accounts) { account in
            let entry = latestMap[account.id]
            let isExpanded = expandedAccountId == account.id
            let acctSnaps = state.snapshots
              .filter { $0.accountId == account.id }
              .sorted { $0.asOfDate > $1.asOfDate }

            VStack(spacing: 0) {
              Button {
                withAnimation(editorialMotion(.easeOut(duration: 0.16), reduceMotion: reduceMotion)) {
                  expandedAccountId = isExpanded ? nil : account.id
                }
              } label: {
                HStack(spacing: 14) {
                  EditorialIconTile(
                    symbol: icon(for: account.kind),
                    tint: tint(for: account.kind),
                    size: 36
                  )
                  VStack(alignment: .leading, spacing: 2) {
                    Text(account.name)
                      .font(EditorialType.rowTitle)
                      .foregroundStyle(.primary)
                    if let snap = entry?.latest {
                      Text("\(account.kind.label) · \(snap.sourceKind.label) · \(DateHelpers.shortDateLabel(snap.asOfDate))")
                        .font(EditorialType.meta)
                        .foregroundStyle(EditorialPalette.mutedText)
                    } else {
                      Text("\(account.kind.label) · no balance snapshot yet")
                        .font(EditorialType.meta)
                        .foregroundStyle(EditorialPalette.mutedText)
                    }
                  }
                  Spacer()

                  if let entry {
                    VStack(alignment: .trailing, spacing: 2) {
                      SplitMoneyText(
                        cents: entry.latest.balanceCents,
                        redacted: state.privacyMode,
                        wholeSize: 16,
                        fractionSize: 12.5,
                        color: entry.latest.balanceCents < 0 ? EditorialPalette.terracottaText : .primary
                      )
                      if let delta = entry.deltaCents, !state.privacyMode {
                        Text(MoneyFormatter.format(cents: delta, showPlus: true, wholeDollars: true))
                          .font(EditorialType.meta)
                          .foregroundStyle(delta >= 0 ? EditorialPalette.emeraldText : EditorialPalette.terracottaText)
                          .monospacedDigit()
                      }
                    }
                  } else {
                    Text("—")
                      .font(EditorialType.rowTitle)
                      .foregroundStyle(EditorialPalette.mutedText)
                  }

                  Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(EditorialPalette.mutedText)
                    .frame(width: 18)
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)

              if isExpanded && !acctSnaps.isEmpty {
                VStack(spacing: 0) {
                  ForEach(acctSnaps.prefix(8)) { snap in
                    HStack {
                      Text(DateHelpers.shortDateLabel(snap.asOfDate))
                        .font(EditorialType.meta)
                        .foregroundStyle(.primary)
                      Text(snap.sourceKind.label)
                        .font(EditorialType.meta)
                        .foregroundStyle(EditorialPalette.mutedText)
                      Spacer()
                      if let c = snap.cashCents, let inv = snap.investmentCents {
                        Text("Cash \(MoneyFormatter.format(cents: c, wholeDollars: true, redacted: state.privacyMode)) · Inv \(MoneyFormatter.format(cents: inv, wholeDollars: true, redacted: state.privacyMode))")
                          .font(EditorialType.meta)
                          .foregroundStyle(EditorialPalette.mutedText)
                          .monospacedDigit()
                      }
                      Text(MoneyFormatter.format(cents: snap.balanceCents, redacted: state.privacyMode))
                        .font(EditorialType.metaStrong)
                        .monospacedDigit()
                        .frame(width: 96, alignment: .trailing)
                      Button {
                        state.deleteSnapshot(id: snap.id)
                      } label: {
                        Image(systemName: "trash")
                          .font(.system(size: 11.5))
                          .foregroundStyle(EditorialPalette.mutedText)
                      }
                      .buttonStyle(.plain)
                      .accessibilityLabel("Delete snapshot")
                    }
                    .padding(.vertical, 7)
                    .padding(.leading, 50)
                    .padding(.trailing, 24)
                  }
                }
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(EditorialPalette.subtleFill))
                .padding(.bottom, 10)
              }

              EditorialRule(opacity: 0.45)
            }
          }
        }
      }
    }
  }

  private func icon(for kind: AccountKind) -> String {
    switch kind {
    case .checking: return "building.columns"
    case .savings: return "banknote"
    case .credit: return "creditcard"
    case .investment: return "chart.line.uptrend.xyaxis"
    }
  }

  private func tint(for kind: AccountKind) -> Color {
    switch kind {
    case .checking: return EditorialPalette.slateBright
    case .savings: return EditorialPalette.emeraldText
    case .credit: return EditorialPalette.terracottaText
    case .investment: return EditorialPalette.emeraldBright
    }
  }

  private func shortMonthDay(_ iso: String) -> String {
    guard let date = DateHelpers.parseISODate(iso) else { return iso }
    let f = DateFormatter()
    f.locale = Locale.current
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = "MMM d"
    return f.string(from: date)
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

// MARK: - Fidelity Balances Import Sheet

struct BalanceImportSheet: View {
  @Bindable var state: AppState
  let pending: PendingBalanceImport
  @Environment(\.dismiss) private var dismiss

  @State private var selectedAccountId: String = "__new__"
  @State private var newAccountName: String = "Fidelity Brokerage"
  @State private var newInstitution: String = "Fidelity"

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Import Balance Snapshot")
            .font(.system(size: 19, weight: .semibold, design: .rounded))
          Text("\(pending.preview.sourceFilename) · as of \(DateHelpers.shortDateLabel(pending.preview.asOfDate))")
            .font(EditorialType.meta)
            .foregroundStyle(EditorialPalette.mutedText)
        }
        Spacer()
        EditorialActionPill(title: "Cancel") {
          state.pendingBalanceImport = nil
          dismiss()
        }
      }

      EditorialRule()

      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Text("Account")
            .font(EditorialType.body)
            .foregroundStyle(EditorialPalette.mutedText)
            .frame(width: 120, alignment: .leading)
          EditorialMenuPill(
            label: selectedAccountId == "__new__"
              ? "New Investment Account…"
              : (state.accountMap[selectedAccountId]?.name ?? "Select Account")
          ) {
            Button("New Investment Account…") { selectedAccountId = "__new__" }
            if !state.accounts.isEmpty {
              Divider()
              ForEach(state.accounts) { acct in
                Button("\(acct.name) (\(acct.kind.label))") {
                  selectedAccountId = acct.id
                }
              }
            }
          }
        }

        if selectedAccountId == "__new__" {
          HStack {
            Text("Account name")
              .font(EditorialType.body)
              .foregroundStyle(EditorialPalette.mutedText)
              .frame(width: 120, alignment: .leading)
            TextField("Fidelity Brokerage", text: $newAccountName)
              .textFieldStyle(.plain)
              .font(EditorialType.body)
              .padding(.horizontal, 10)
              .padding(.vertical, 6)
              .background(RoundedRectangle(cornerRadius: 8).fill(EditorialPalette.subtleFill))
              .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
          }
        }
      }

      VStack(spacing: 0) {
        ForEach(pending.preview.lines) { line in
          HStack {
            Text(line.label)
              .font(EditorialType.body)
              .foregroundStyle(line.label.lowercased() == "total account value" ? .primary : EditorialPalette.mutedText)
            Spacer()
            Text(MoneyFormatter.format(cents: line.balanceCents))
              .font(line.label.lowercased() == "total account value" ? EditorialType.rowTitle.weight(.semibold) : EditorialType.body)
              .monospacedDigit()
          }
          .padding(.vertical, 8)
          EditorialRule(opacity: 0.4)
        }
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 6)
      .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(EditorialPalette.subtleFill))
      .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))

      Text("Stored separately from bank transactions so your cash-flow totals are never double-counted.")
        .font(EditorialType.meta)
        .foregroundStyle(EditorialPalette.mutedText)

      HStack {
        Spacer()
        EditorialActionPill(
          title: "Save Snapshot",
          icon: "checkmark",
          tint: AppTheme.incomeColor,
          disabled: selectedAccountId == "__new__" && newAccountName.trimmingCharacters(in: .whitespaces).isEmpty
        ) {
          let targetAccount: Account
          if selectedAccountId == "__new__" {
            let trimmed = newAccountName.trimmingCharacters(in: .whitespacesAndNewlines)
            targetAccount = Account(name: trimmed, kind: .investment, institution: newInstitution)
          } else if let existing = state.accountMap[selectedAccountId] {
            targetAccount = existing
          } else {
            return
          }
          state.completeBalanceImport(account: targetAccount, preview: pending.preview)
          dismiss()
        }
      }
    }
    .padding(24)
    .frame(width: 520)
    .background(EditorialPalette.canvasBase)
    .onAppear {
      if let match = state.accounts.first(where: {
        $0.name.lowercased().contains("fidelity") || $0.kind == .investment
      }) {
        selectedAccountId = match.id
      }
    }
  }
}

// MARK: - Manual Balance Check-in Sheet

struct ManualSnapshotSheet: View {
  @Bindable var state: AppState
  @Environment(\.dismiss) private var dismiss

  @State private var selectedAccountId: String = ""
  @State private var asOfDate: Date = Date()
  @State private var balanceText: String = ""
  @State private var cashText: String = ""
  @State private var investmentText: String = ""

  private var selectedAccount: Account? {
    state.accountMap[selectedAccountId]
  }

  private var parsedBalance: Int64? {
    MoneyFormatter.parseCents(balanceText)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text("Record Balance Snapshot")
          .font(.system(size: 19, weight: .semibold, design: .rounded))
        Spacer()
        EditorialActionPill(title: "Cancel") { dismiss() }
      }

      EditorialRule()

      if state.accounts.isEmpty {
        Text("Create an account in Rules & Imports or import a CSV first.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
      } else {
        VStack(alignment: .leading, spacing: 12) {
          row("Account") {
            EditorialMenuPill(label: selectedAccount?.name ?? "Choose account") {
              ForEach(state.accounts) { acct in
                Button("\(acct.name) (\(acct.kind.label))") {
                  selectedAccountId = acct.id
                }
              }
            }
          }

          row("As of date") {
            DatePicker("", selection: $asOfDate, displayedComponents: .date)
              .labelsHidden()
          }

          row(selectedAccount?.kind == .credit ? "Balance owed" : "Total balance") {
            TextField(selectedAccount?.kind == .credit ? "-1250.00" : "24839.73", text: $balanceText)
              .textFieldStyle(.plain)
              .font(EditorialType.body.monospacedDigit())
              .padding(.horizontal, 10)
              .padding(.vertical, 6)
              .background(RoundedRectangle(cornerRadius: 8).fill(EditorialPalette.subtleFill))
              .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
          }

          if selectedAccount?.kind == .investment {
            row("Cash part (opt.)") {
              TextField("24839.73", text: $cashText)
                .textFieldStyle(.plain)
                .font(EditorialType.body.monospacedDigit())
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(EditorialPalette.subtleFill))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
            }
            row("Invested (opt.)") {
              TextField("0.00", text: $investmentText)
                .textFieldStyle(.plain)
                .font(EditorialType.body.monospacedDigit())
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(EditorialPalette.subtleFill))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
            }
          }

          if selectedAccount?.kind == .credit {
            Text("Enter credit card balances owed as negative (e.g. -1250.00) so they subtract from net worth.")
              .font(EditorialType.meta)
              .foregroundStyle(EditorialPalette.mutedText)
          }
        }
      }

      HStack {
        Spacer()
        EditorialActionPill(
          title: "Save Snapshot",
          icon: "checkmark",
          tint: AppTheme.incomeColor,
          disabled: selectedAccount == nil || parsedBalance == nil
        ) {
          guard let acct = selectedAccount, let bal = parsedBalance else { return }
          let iso = DateHelpers.formatISO(asOfDate)
          state.recordManualSnapshot(
            accountId: acct.id,
            asOfDate: iso,
            balanceCents: bal,
            cashCents: MoneyFormatter.parseCents(cashText),
            investmentCents: MoneyFormatter.parseCents(investmentText)
          )
          dismiss()
        }
      }
    }
    .padding(24)
    .frame(width: 460)
    .background(EditorialPalette.canvasBase)
    .onAppear {
      if selectedAccountId.isEmpty {
        selectedAccountId = state.accounts.first?.id ?? ""
      }
    }
  }

  private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
    HStack {
      Text(label)
        .font(EditorialType.body)
        .foregroundStyle(EditorialPalette.mutedText)
        .frame(width: 120, alignment: .leading)
      content()
      Spacer()
    }
  }
}

// MARK: - PDF Statement Snapshot Import Sheet

private struct PDFSnapshotDraftRow: Identifiable {
  let id = UUID()
  var isIncluded: Bool
  var label: String
  var selectedAccountId: String // "__new__" or Account.id
  var newAccountName: String
  var newAccountKind: AccountKind
  var balanceText: String
  var isAggregateTotal: Bool
}

struct StatementPDFImportSheet: View {
  @Bindable var state: AppState
  let pending: PendingStatementPDF
  @Environment(\.dismiss) private var dismiss

  @State private var asOfDate: Date = Date()
  @State private var draftRows: [PDFSnapshotDraftRow] = []
  @State private var showExcerpt: Bool = false

  private var includedValidEntries: [(row: PDFSnapshotDraftRow, balanceCents: Int64)] {
    draftRows.compactMap { row in
      guard row.isIncluded, let cents = MoneyFormatter.parseCents(row.balanceText) else { return nil }
      if row.selectedAccountId == "__new__" && row.newAccountName.trimmingCharacters(in: .whitespaces).isEmpty {
        return nil
      }
      return (row, cents)
    }
  }

  private var isCombinedStatement: Bool {
    draftRows.filter { !$0.isAggregateTotal }.count > 1
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text(isCombinedStatement ? "Import Combined Statement PDF" : "Import Statement PDF")
            .font(.system(size: 19, weight: .semibold, design: .rounded))
          HStack(spacing: 8) {
            Text(pending.preview.sourceFilename)
              .lineLimit(1)
            EditorialDot()
            Text("\(pending.preview.pageCount) page\(pending.preview.pageCount == 1 ? "" : "s")")
            if let inst = pending.preview.detectedInstitution {
              EditorialDot()
              Text(inst)
            }
          }
          .font(EditorialType.meta)
          .foregroundStyle(EditorialPalette.mutedText)
        }
        Spacer()
        EditorialActionPill(title: "Cancel") {
          state.pendingStatementPDF = nil
          dismiss()
        }
      }

      EditorialRule()

      row("Statement date") {
        HStack(spacing: 8) {
          DatePicker("", selection: $asOfDate, displayedComponents: .date)
            .labelsHidden()
          if !pending.preview.didDetectDate {
            Text("Not found — please verify")
              .font(EditorialType.meta)
              .foregroundStyle(EditorialPalette.terracottaText)
          }
        }
      }

      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text(isCombinedStatement
               ? "Split into individual account snapshots"
               : "Account balance snapshot")
            .font(EditorialType.control)
            .foregroundStyle(.primary)
          Spacer()
          Button {
            draftRows.append(PDFSnapshotDraftRow(
              isIncluded: true,
              label: "Additional Account",
              selectedAccountId: "__new__",
              newAccountName: [pending.preview.detectedInstitution, "Account"].compactMap { $0 }.joined(separator: " "),
              newAccountKind: .savings,
              balanceText: "",
              isAggregateTotal: false
            ))
          } label: {
            Label("Add account", systemImage: "plus")
              .font(EditorialType.metaStrong)
              .foregroundStyle(EditorialPalette.emeraldText)
          }
          .buttonStyle(.plain)
        }

        ScrollView {
          VStack(spacing: 10) {
            ForEach($draftRows) { $draft in
              VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                  Toggle("", isOn: $draft.isIncluded)
                    .toggleStyle(.checkbox)
                    .labelsHidden()

                  VStack(alignment: .leading, spacing: 1) {
                    Text(draft.label)
                      .font(EditorialType.controlRegular)
                      .foregroundStyle(draft.isIncluded ? .primary : EditorialPalette.mutedText)
                      .lineLimit(1)
                    if draft.isAggregateTotal {
                      Text("Combined total (unchecked to avoid double-counting)")
                        .font(EditorialType.meta)
                        .foregroundStyle(EditorialPalette.mutedText)
                    }
                  }

                  Spacer()

                  TextField("0.00", text: $draft.balanceText)
                    .textFieldStyle(.plain)
                    .font(EditorialType.body.monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(width: 112)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(RoundedRectangle(cornerRadius: 8).fill(EditorialPalette.canvasBase))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
                }

                if draft.isIncluded {
                  HStack(spacing: 8) {
                    EditorialMenuPill(
                      label: draft.selectedAccountId == "__new__"
                        ? "New Account…"
                        : (state.accountMap[draft.selectedAccountId]?.name ?? "Select Account")
                    ) {
                      Button("New Account…") { draft.selectedAccountId = "__new__" }
                      if !state.accounts.isEmpty {
                        Divider()
                        ForEach(state.accounts) { acct in
                          Button("\(acct.name) (\(acct.kind.label))") {
                            draft.selectedAccountId = acct.id
                          }
                        }
                      }
                    }

                    if draft.selectedAccountId == "__new__" {
                      TextField("Account name", text: $draft.newAccountName)
                        .textFieldStyle(.plain)
                        .font(EditorialType.meta)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 8).fill(EditorialPalette.canvasBase))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))

                      EditorialMenuPill(label: draft.newAccountKind.label) {
                        ForEach(AccountKind.allCases) { kind in
                          Button(kind.label) { draft.newAccountKind = kind }
                        }
                      }
                    }
                  }
                  .padding(.leading, 26)
                }
              }
              .padding(12)
              .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(EditorialPalette.subtleFill))
              .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(
                  draft.isIncluded ? AppTheme.incomeColor.opacity(0.24) : EditorialPalette.hairline,
                  lineWidth: 0.75
                )
              )
            }
          }
        }
        .frame(maxHeight: 260)
      }

      DisclosureGroup("Inspect extracted summary text", isExpanded: $showExcerpt) {
        ScrollView {
          Text(pending.preview.localPreviewExcerpt)
            .font(EditorialType.mono)
            .foregroundStyle(EditorialPalette.mutedText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
        }
        .frame(maxHeight: 110)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(EditorialPalette.subtleFill))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
      }
      .font(EditorialType.meta)
      .foregroundStyle(EditorialPalette.mutedText)

      HStack {
        Text("Extracted locally with PDFKit · stored separately from transactions")
          .font(EditorialType.meta)
          .foregroundStyle(EditorialPalette.mutedText)
        Spacer()
        let count = includedValidEntries.count
        EditorialActionPill(
          title: count <= 1 ? "Save Snapshot" : "Save \(count) Snapshots",
          icon: "checkmark",
          tint: AppTheme.incomeColor,
          disabled: count == 0
        ) {
          let institution = pending.preview.detectedInstitution ?? ""
          let resolved: [(account: Account, balanceCents: Int64)] = includedValidEntries.compactMap { item in
            let d = item.row
            let account: Account
            if d.selectedAccountId == "__new__" {
              account = Account(
                name: d.newAccountName.trimmingCharacters(in: .whitespacesAndNewlines),
                kind: d.newAccountKind,
                institution: institution,
                signConvention: d.newAccountKind == .credit ? .positiveIsOutflow : .positiveIsInflow
              )
            } else if let existing = state.accountMap[d.selectedAccountId] {
              account = existing
            } else {
              return nil
            }
            return (account, item.balanceCents)
          }
          state.completeStatementPDFMultiImport(
            entries: resolved,
            asOfDate: DateHelpers.formatISO(asOfDate),
            sourceFilename: pending.preview.sourceFilename
          )
          dismiss()
        }
      }
    }
    .padding(24)
    .frame(width: 600)
    .background(EditorialPalette.canvasBase)
    .onAppear {
      hydrateDefaults()
    }
  }

  private func hydrateDefaults() {
    let p = pending.preview
    if let d = DateHelpers.parseISODate(p.statementDate) {
      asOfDate = d
    }

    let sourceCandidates: [ExtractedBalanceCandidate]
    if p.candidates.isEmpty {
      sourceCandidates = [
        ExtractedBalanceCandidate(
          label: "Ending Balance",
          amountCents: p.endingBalanceCents ?? 0,
          suggestedKind: p.detectedAccountKind,
          isAggregateTotal: false
        ),
      ]
    } else {
      sourceCandidates = p.candidates
    }

    var usedAccountIds = Set<String>()
    draftRows = sourceCandidates.map { cand in
      let kind = cand.suggestedKind ?? p.detectedAccountKind ?? .checking
      let matchedAccount = findBestAccount(
        institution: p.detectedInstitution,
        kind: kind,
        label: cand.label,
        excluding: usedAccountIds
      )
      let include = !cand.isAggregateTotal
      if include, let matchedAccount {
        usedAccountIds.insert(matchedAccount.id)
      }
      let defaultName = [p.detectedInstitution, kind.label]
        .compactMap { $0 }
        .joined(separator: " ")

      return PDFSnapshotDraftRow(
        isIncluded: include,
        label: cand.label,
        selectedAccountId: matchedAccount?.id ?? "__new__",
        newAccountName: defaultName.isEmpty ? cand.label : defaultName,
        newAccountKind: kind,
        balanceText: (p.candidates.isEmpty && p.endingBalanceCents == nil) ? "" : formatPlainDecimal(cents: cand.amountCents),
        isAggregateTotal: cand.isAggregateTotal
      )
    }
  }

  private func findBestAccount(
    institution: String?,
    kind: AccountKind,
    label: String,
    excluding: Set<String>
  ) -> Account? {
    let available = state.accounts.filter { !excluding.contains($0.id) }
    let inst = institution?.lowercased() ?? ""
    let lowerLabel = label.lowercased()

    // 1. Institution + explicit checking/savings/credit/investment match in account name or kind
    if !inst.isEmpty {
      if let exact = available.first(where: { acct in
        let name = acct.name.lowercased()
        let matchesInst = name.contains(inst) || acct.institution.lowercased().contains(inst)
        let matchesKind = acct.kind == kind
          || (kind == .savings && name.contains("saving"))
          || (kind == .checking && name.contains("check"))
          || (kind == .credit && (name.contains("cc") || name.contains("card") || name.contains("credit")))
        return matchesInst && matchesKind
      }) {
        return exact
      }
      if let byLabel = available.first(where: { acct in
        let name = acct.name.lowercased()
        return (name.contains(inst) || acct.institution.lowercased().contains(inst))
          && ((lowerLabel.contains("saving") && name.contains("saving")) || (lowerLabel.contains("check") && name.contains("check")))
      }) {
        return byLabel
      }
    }

    // 2. Same kind match
    if let byKind = available.first(where: { $0.kind == kind }) {
      return byKind
    }
    return nil
  }

  private func formatPlainDecimal(cents: Int64) -> String {
    let sign = cents < 0 ? "-" : ""
    let absCents = abs(cents)
    return String(format: "%@%lld.%02lld", sign, absCents / 100, absCents % 100)
  }

  private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
    HStack {
      Text(label)
        .font(EditorialType.body)
        .foregroundStyle(EditorialPalette.mutedText)
        .frame(width: 120, alignment: .leading)
      content()
      Spacer()
    }
  }
}
