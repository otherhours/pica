import AppKit
import Charts
import PicaCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Local View Types

private enum AmazonLedgerMode: String, CaseIterable, Identifiable {
  case items
  case orders

  var id: String { rawValue }
  var label: String {
    switch self {
    case .items: return "Items"
    case .orders: return "Orders"
    }
  }
}

private enum AmazonChartMetric: String, CaseIterable, Identifiable {
  case spend
  case orders

  var id: String { rawValue }
  var label: String {
    switch self {
    case .spend: return "Spend"
    case .orders: return "Orders"
    }
  }
}

private enum AmazonPlaceMode: String, CaseIterable, Identifiable {
  case cities
  case addresses

  var id: String { rawValue }
  var label: String {
    switch self {
    case .cities: return "Cities"
    case .addresses: return "Addresses"
    }
  }
}

private enum AmazonSortField: String, CaseIterable, Identifiable {
  case date
  case amount
  case title

  var id: String { rawValue }
  var label: String {
    switch self {
    case .date: return "Date"
    case .amount: return "Amount"
    case .title: return "Title"
    }
  }
}

private struct AmazonPeriodPoint: Identifiable, Equatable {
  var id: String { period }
  let period: String
  let label: String
  let totalCents: Int64
  let orderCount: Int
  let itemCount: Int

  init(_ point: AmazonSpendPoint) {
    self.period = point.period
    self.label = point.label
    self.totalCents = point.totalCents
    self.orderCount = point.orderCount
    self.itemCount = point.itemCount
  }

  init(period: String, label: String, totalCents: Int64, orderCount: Int, itemCount: Int) {
    self.period = period
    self.label = label
    self.totalCents = totalCents
    self.orderCount = orderCount
    self.itemCount = itemCount
  }
}

private struct AmazonDestination: Identifiable, Equatable {
  let id: String
  let filterValue: String
  let label: String
  let tooltip: String
  let totalCents: Int64
  let orderCount: Int
  let itemCount: Int
  let share: Double
  let isUnspecified: Bool
}

private struct AmazonMonthGroup: Identifiable {
  var id: String { yearMonth }
  let yearMonth: String
  let label: String
  let items: [AmazonItem]
  let totalCents: Int64
}

private struct AmazonCacheKey: Equatable {
  let itemCount: Int
  let itemFingerprint: Int
  let selectedYear: String
  let selectedPlace: String
  let selectedCity: String
  let hideZeroAmount: Bool
  let searchQuery: String
  let placeMode: AmazonPlaceMode
  let sortField: AmazonSortField
  let sortAscending: Bool
}

private struct AmazonDerivedData {
  var availableYears: [String] = []
  var sortedItems: [AmazonItem] = []
  var groupedByMonth: [AmazonMonthGroup] = []
  var groupedOrders: [AmazonOrderSummary] = []
  var yearChartPoints: [AmazonPeriodPoint] = []
  var monthChartPoints: [AmazonPeriodPoint] = []
  var destinations: [AmazonDestination] = []
  var maxDestinationCents: Int64 = 0
  var hiddenZeroCount: Int = 0
  var totalSpentCents: Int64 = 0
  var allEligibleSpendCents: Int64 = 0
  var totalUnits: Int = 0
  var averageOrderCents: Int64 = 0
  var medianOrderCents: Int64 = 0
}

private enum AmazonPlaceHelpers {
  static let unspecifiedToken = "__unspecified__"

  static func cityLabel(for rawPlace: String?) -> String {
    guard let rawPlace, !rawPlace.isEmpty else {
      return "No address recorded"
    }
    let cleaned = AmazonHistoryEngine.shortPlaceLabel(rawPlace)
    let parts = cleaned
      .split(separator: ",")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    if parts.count >= 2 {
      let city = parts[parts.count - 2]
      let state = parts[parts.count - 1].replacingOccurrences(
        of: #"\s+\d{5}$"#,
        with: "",
        options: .regularExpression
      )
      return "\(city), \(state)"
    }
    return cleaned
  }
}

// MARK: - Main View

struct AmazonView: View {
  @Bindable var state: AppState

  @State private var selectedYear: String = ""
  @State private var selectedPlace: String = ""
  @State private var selectedCity: String = ""
  @State private var hideZeroAmount: Bool = true
  @State private var searchQuery: String = ""
  @State private var ledgerMode: AmazonLedgerMode = .items
  @State private var chartMetric: AmazonChartMetric = .spend
  @State private var placeMode: AmazonPlaceMode = .cities
  @State private var sortField: AmazonSortField = .date
  @State private var sortAscending: Bool = false
  @State private var expandedItemID: AmazonItem.ID?
  @State private var expandedOrderIDs: Set<String> = []
  @State private var hoveredPeriod: String?
  @State private var showAllLocations: Bool = false
  @State private var derived = AmazonDerivedData()
  @FocusState private var isSearchFocused: Bool

  @Namespace private var chartMetricNS
  @Namespace private var ledgerModeNS
  @Namespace private var placeModeNS
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var currentCalendarYear: String {
    String(Calendar.current.component(.year, from: Date()))
  }

  private var cacheKey: AmazonCacheKey {
    var hasher = Hasher()
    if let first = state.amazonItems.first { hasher.combine(first.id) }
    if let last = state.amazonItems.last { hasher.combine(last.id) }
    hasher.combine(state.amazonItems.count)
    return AmazonCacheKey(
      itemCount: state.amazonItems.count,
      itemFingerprint: hasher.finalize(),
      selectedYear: selectedYear,
      selectedPlace: selectedPlace,
      selectedCity: selectedCity,
      hideZeroAmount: hideZeroAmount,
      searchQuery: searchQuery,
      placeMode: placeMode,
      sortField: sortField,
      sortAscending: sortAscending
    )
  }

  private var chartPoints: [AmazonPeriodPoint] {
    selectedYear.isEmpty ? derived.yearChartPoints : derived.monthChartPoints
  }

  private var activeChartPoint: AmazonPeriodPoint? {
    guard let hoveredPeriod else { return nil }
    return chartPoints.first { $0.period == hoveredPeriod }
  }

  private var averageChartValue: Double? {
    let basis = chartPoints.filter { !isPartialPeriod($0) && $0.itemCount > 0 }
    let effective = basis.count >= 2 ? basis : chartPoints.filter { $0.itemCount > 0 }
    guard effective.count >= 2 else { return nil }
    switch chartMetric {
    case .spend:
      let sum = effective.reduce(Int64(0)) { $0 + max(0, $1.totalCents) }
      return (Double(sum) / 100.0) / Double(effective.count)
    case .orders:
      let sum = effective.reduce(0) { $0 + $1.orderCount }
      return Double(sum) / Double(effective.count)
    }
  }

  private var hasActiveFilters: Bool {
    !selectedYear.isEmpty
      || !selectedPlace.isEmpty
      || !selectedCity.isEmpty
      || !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  // MARK: - Body

  var body: some View {
    Group {
      if state.amazonItems.isEmpty {
        emptyState
      } else {
        ZStack {
          EditorialCanvas(
            primaryGlow: AppTheme.expenseColor,
            secondaryGlow: AppTheme.neutralAccent,
            glowX: 0.22
          )

          ScrollView {
            VStack(alignment: .leading, spacing: 28) {
              heroSection
              chartSection
              destinationsSection
              ledgerSection
            }
            .padding(.horizontal, 36)
            .padding(.top, 26)
            .padding(.bottom, 48)
            .frame(maxWidth: 1120, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
          }
          .scrollEdgeEffectStyle(.soft, for: .top)
        }
        .background(keyboardShortcuts)
        .tint(EditorialPalette.terracottaBright)
      }
    }
    .onAppear(perform: recomputeDerived)
    .onChange(of: cacheKey) { _, _ in recomputeDerived() }
  }

  private var keyboardShortcuts: some View {
    Group {
      Button("") { isSearchFocused = true }
        .keyboardShortcut("f", modifiers: .command)
      Button("") {
        if expandedItemID != nil {
          withAnimation(editorialMotion(.spring(duration: 0.25, bounce: 0.12), reduceMotion: reduceMotion)) {
            expandedItemID = nil
          }
        } else if !searchQuery.isEmpty {
          searchQuery = ""
        }
      }
      .keyboardShortcut(.escape, modifiers: [])
    }
    .labelsHidden()
    .frame(width: 0, height: 0)
    .opacity(0)
    .accessibilityHidden(true)
  }

  // MARK: - Hero (adapts cleanly down to 960px window)

  private var heroSection: some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .bottom, spacing: 20) {
        heroFigures
          .layoutPriority(1)
        Spacer(minLength: 16)
        heroControls
      }

      VStack(alignment: .leading, spacing: 14) {
        heroFigures
        heroControls
      }
    }
  }

  private var heroFigures: some View {
    let displayCents = activeChartPoint?.totalCents ?? derived.totalSpentCents

    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline, spacing: 14) {
        SplitMoneyText(
          cents: displayCents,
          redacted: state.privacyMode,
          wholeSize: EditorialType.heroWhole,
          fractionSize: EditorialType.heroFraction,
          tracking: -1.8
        )

        if let hovered = activeChartPoint {
          Text(isPartialPeriod(hovered) ? "\(hovered.label) YTD" : hovered.label)
            .font(EditorialType.body.weight(.semibold))
            .foregroundStyle(chartMetric == .spend ? EditorialPalette.terracottaText : EditorialPalette.slateBright)
            .padding(.horizontal, 11)
            .padding(.vertical, 4)
            .background(
              Capsule().fill(
                (chartMetric == .spend ? AppTheme.expenseColor : AppTheme.neutralAccent).opacity(0.16)
              )
            )
            .transition(.opacity.combined(with: .scale(scale: 0.94)))
        }
      }
      .animation(editorialMotion(.easeOut(duration: 0.14), reduceMotion: reduceMotion), value: activeChartPoint?.period)

      HStack(spacing: 12) {
        if let hovered = activeChartPoint {
          Text("\(hovered.orderCount.formatted()) \(hovered.orderCount == 1 ? "order" : "orders")").monospacedDigit()
          EditorialDot()
          Text("\(hovered.itemCount.formatted()) line items").monospacedDigit()
          if derived.allEligibleSpendCents > 0 && hovered.totalCents > 0 {
            EditorialDot()
            let pct = Int(((Double(hovered.totalCents) / Double(derived.allEligibleSpendCents)) * 100).rounded())
            Text("\(pct)% of all-time").monospacedDigit()
          }
        } else {
          Text("\(derived.groupedOrders.count.formatted()) order\(derived.groupedOrders.count == 1 ? "" : "s")").monospacedDigit()
          EditorialDot()
          Text("\(derived.totalUnits.formatted()) units").monospacedDigit()
          EditorialDot()
          Text("Avg \(MoneyFormatter.format(cents: derived.averageOrderCents, redacted: state.privacyMode))").monospacedDigit()
          if derived.medianOrderCents != 0 {
            EditorialDot()
            Text("Median \(MoneyFormatter.format(cents: derived.medianOrderCents, redacted: state.privacyMode))").monospacedDigit()
          }
        }
      }
      .font(.system(size: 13.5))
      .foregroundStyle(EditorialPalette.mutedText)
      .lineLimit(1)
    }
  }

  private var heroControls: some View {
    VStack(alignment: .trailing, spacing: 9) {
      HStack(spacing: 8) {
        yearMenuPill

        Button {
          withAnimation(editorialMotion(.easeOut(duration: 0.18), reduceMotion: reduceMotion)) {
            hideZeroAmount.toggle()
          }
        } label: {
          HStack(spacing: 6) {
            Circle()
              .fill(hideZeroAmount ? EditorialPalette.terracottaBright : EditorialPalette.mutedText.opacity(0.45))
              .frame(width: 6.5, height: 6.5)
              .accessibilityHidden(true)
            Text(
              derived.hiddenZeroCount > 0
                ? (hideZeroAmount ? "\(derived.hiddenZeroCount.formatted()) $0 hidden" : "Showing $0")
                : "Hide $0"
            )
            .font(EditorialType.controlRegular)
          }
          .foregroundStyle(hideZeroAmount && derived.hiddenZeroCount > 0 ? .primary : EditorialPalette.mutedText)
          .padding(.horizontal, 12)
          .padding(.vertical, 6.5)
          .background(Capsule().fill(EditorialPalette.subtleFill))
          .overlay(Capsule().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
        }
        .buttonStyle(.plain)
        .help(hideZeroAmount ? "Click to show $0 promotional and replacement rows" : "Click to hide $0 rows")
        .accessibilityLabel(hideZeroAmount ? "Hide zero-dollar items, enabled" : "Hide zero-dollar items, disabled")

        Button {
          exportFilteredCSV()
        } label: {
          Image(systemName: "square.and.arrow.up")
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(.primary.opacity(0.88))
            .frame(width: 30, height: 30)
            .background(Circle().fill(EditorialPalette.subtleFill))
            .overlay(Circle().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
        }
        .buttonStyle(.plain)
        .disabled(derived.sortedItems.isEmpty)
        .help("Export filtered items as local CSV")
        .accessibilityLabel("Export filtered items as CSV")
      }

      HStack(spacing: 5) {
        Image(systemName: "lock.shield")
          .font(.system(size: 11))
          .accessibilityHidden(true)
        Text("Separate from bank ledger · Local only")
          .font(EditorialType.meta)
      }
      .foregroundStyle(EditorialPalette.mutedText)
    }
  }

  private var yearMenuPill: some View {
    EditorialMenuPill(
      label: selectedYear.isEmpty
        ? "All Years"
        : (selectedYear == currentCalendarYear ? "\(selectedYear) YTD" : selectedYear),
      isActive: !selectedYear.isEmpty,
      activeTint: AppTheme.expenseColor
    ) {
      Button {
        withAnimation(editorialMotion(.spring(duration: 0.28, bounce: 0.12), reduceMotion: reduceMotion)) {
          selectedYear = ""
          hoveredPeriod = nil
        }
      } label: {
        HStack {
          Text("All Years")
          if selectedYear.isEmpty { Image(systemName: "checkmark") }
        }
      }
      Divider()
      ForEach(derived.availableYears, id: \.self) { year in
        Button {
          withAnimation(editorialMotion(.spring(duration: 0.28, bounce: 0.12), reduceMotion: reduceMotion)) {
            selectedYear = year
            hoveredPeriod = nil
          }
        } label: {
          HStack {
            Text(year == currentCalendarYear ? "\(year) (YTD)" : year)
            if selectedYear == year { Image(systemName: "checkmark") }
          }
        }
      }
    }
  }

  // MARK: - Chart (isolated hover state via hoveredPeriod; zero data recompute!)

  private var chartSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .center, spacing: 12) {
        HStack(spacing: 8) {
          if !selectedYear.isEmpty {
            Button {
              withAnimation(editorialMotion(.spring(duration: 0.28, bounce: 0.12), reduceMotion: reduceMotion)) {
                selectedYear = ""
                hoveredPeriod = nil
              }
            } label: {
              HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                  .font(.system(size: 10.5, weight: .bold))
                Text("All Years")
                  .font(EditorialType.control)
              }
              .foregroundStyle(EditorialPalette.terracottaText)
              .padding(.horizontal, 10)
              .padding(.vertical, 4.5)
              .background(Capsule().fill(AppTheme.expenseColor.opacity(0.14)))
            }
            .buttonStyle(.plain)
          }

          Text(
            selectedYear.isEmpty
              ? (chartMetric == .spend ? "Annual Spend" : "Annual Orders")
              : "\(selectedYear) · \(chartMetric == .spend ? "Monthly Spend" : "Monthly Orders")"
          )
          .font(EditorialType.sectionTitle)
          .foregroundStyle(.primary)

          if selectedYear.isEmpty && !chartPoints.isEmpty {
            Text("Click any year to zoom in")
              .font(EditorialType.meta)
              .foregroundStyle(EditorialPalette.mutedText)
          } else if selectedYear == currentCalendarYear {
            Text("Partial year")
              .font(EditorialType.meta)
              .foregroundStyle(EditorialPalette.terracottaText)
          }
        }

        Spacer()

        EditorialSlidingTabs(
          options: AmazonChartMetric.allCases,
          selection: $chartMetric,
          label: \.label,
          namespace: chartMetricNS,
          idPrefix: "amazonChartMetric"
        )
      }

      if chartPoints.isEmpty {
        Text("No matching orders to chart.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
          .frame(maxWidth: .infinity, minHeight: 200)
      } else {
        Chart {
          ForEach(chartPoints) { point in
            let isActive = hoveredPeriod == nil || hoveredPeriod == point.period
            let partial = isPartialPeriod(point)
            let yValue: Double = chartMetric == .spend
              ? Double(max(0, point.totalCents)) / 100.0
              : Double(point.orderCount)

            BarMark(
              x: .value("Period", point.period),
              y: .value(chartMetric.label, yValue)
            )
            .foregroundStyle(chartMetric == .spend ? EditorialPalette.expenseBarGradient : EditorialPalette.orderBarGradient)
            .opacity(isActive ? (partial ? 0.56 : 0.96) : 0.22)
            .clipShape(
              UnevenRoundedRectangle(
                topLeadingRadius: 6,
                bottomLeadingRadius: 1,
                bottomTrailingRadius: 1,
                topTrailingRadius: 6,
                style: .continuous
              )
            )
          }

          if let hoveredPeriod {
            RuleMark(x: .value("Hovered", hoveredPeriod))
              .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
              .foregroundStyle(EditorialPalette.mutedText.opacity(0.35))
          }

          if let avg = averageChartValue, !state.privacyMode {
            RuleMark(y: .value("Average", avg))
              .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 5]))
              .foregroundStyle(EditorialPalette.mutedText.opacity(0.38))
              .annotation(position: .top, alignment: .trailing) {
                Text(
                  chartMetric == .spend
                    ? "avg \(compactCurrency(avg))"
                    : "avg \(Int(avg.rounded())) orders"
                )
                .font(EditorialType.meta.weight(.medium))
                .foregroundStyle(EditorialPalette.mutedText)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(EditorialPalette.canvasBase.opacity(0.88)))
              }
          }
        }
        .chartXAxis {
          AxisMarks(values: chartPoints.map(\.period)) { value in
            AxisValueLabel {
              if let period = value.as(String.self) {
                let isHovered = hoveredPeriod == period
                let isYTD = selectedYear.isEmpty && period == currentCalendarYear
                Text(selectedYear.isEmpty ? period : String(DateHelpers.monthLabel(period).prefix(3)))
                  .font(EditorialType.meta.weight(isHovered ? .bold : .regular))
                  .foregroundStyle(
                    isHovered
                      ? .primary
                      : (isYTD ? EditorialPalette.terracottaText : EditorialPalette.mutedText)
                  )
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
              } else if let v = value.as(Double.self) {
                Text(chartMetric == .spend ? compactCurrency(v) : "\(Int(v))")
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
              .pointerStyle((selectedYear.isEmpty && hoveredPeriod != nil) ? .link : .default)
              .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                  guard let plotFrame = proxy.plotFrame else { return }
                  let x = location.x - geo[plotFrame].origin.x
                  if let period: String = proxy.value(atX: x) {
                    withAnimation(editorialMotion(.easeOut(duration: 0.08), reduceMotion: reduceMotion)) {
                      hoveredPeriod = period
                    }
                  } else {
                    hoveredPeriod = nil
                  }
                case .ended:
                  withAnimation(editorialMotion(.easeOut(duration: 0.14), reduceMotion: reduceMotion)) {
                    hoveredPeriod = nil
                  }
                }
              }
              .gesture(
                SpatialTapGesture()
                  .onEnded { value in
                    guard selectedYear.isEmpty,
                          let plotFrame = proxy.plotFrame else { return }
                    let x = value.location.x - geo[plotFrame].origin.x
                    if let period: String = proxy.value(atX: x),
                       let point = chartPoints.first(where: { $0.period == period }),
                       point.itemCount > 0 {
                      withAnimation(editorialMotion(.spring(duration: 0.30, bounce: 0.12), reduceMotion: reduceMotion)) {
                        selectedYear = period
                        hoveredPeriod = nil
                      }
                    }
                  }
              )
          }
        }
        .frame(height: 224)
        .animation(editorialMotion(.spring(duration: 0.32, bounce: 0.12), reduceMotion: reduceMotion), value: chartMetric)
        .animation(editorialMotion(.spring(duration: 0.32, bounce: 0.12), reduceMotion: reduceMotion), value: selectedYear)
        .accessibilityLabel("Amazon \(chartMetric.label.lowercased()) over time chart. Use the Year menu to filter by year.")
      }
    }
    .padding(.top, 4)
  }

  // MARK: - Destinations

  private var destinationsSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      EditorialRule()

      HStack(alignment: .center, spacing: 12) {
        Text("Shipping Destinations")
          .font(EditorialType.sectionTitle)
          .foregroundStyle(.primary)

        HStack(spacing: 14) {
          ForEach(AmazonPlaceMode.allCases) { mode in
            let active = placeMode == mode
            Button {
              withAnimation(editorialMotion(.spring(duration: 0.24, bounce: 0.16), reduceMotion: reduceMotion)) {
                placeMode = mode
                selectedPlace = ""
                selectedCity = ""
              }
            } label: {
              VStack(spacing: 3) {
                Text(mode.label)
                  .font(EditorialType.controlRegular.weight(active ? .semibold : .regular))
                  .foregroundStyle(active ? .primary : EditorialPalette.mutedText)
                Capsule()
                  .fill(active ? EditorialPalette.terracottaBright : .clear)
                  .frame(width: 24, height: 2)
                  .matchedGeometryEffect(id: active ? "placeUnderline" : "none_\(mode.rawValue)", in: placeModeNS)
              }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(active ? [.isSelected] : [])
          }
        }
        .padding(.leading, 8)

        Spacer()

        if !selectedPlace.isEmpty || !selectedCity.isEmpty {
          Button("Clear location") {
            withAnimation(editorialMotion(.easeOut(duration: 0.18), reduceMotion: reduceMotion)) {
              selectedPlace = ""
              selectedCity = ""
            }
          }
          .buttonStyle(.plain)
          .font(EditorialType.controlRegular)
          .foregroundStyle(EditorialPalette.terracottaText)
        }

        if derived.destinations.count > 6 {
          Button("All \(derived.destinations.count.formatted())") {
            showAllLocations = true
          }
          .buttonStyle(.plain)
          .font(EditorialType.controlRegular)
          .foregroundStyle(EditorialPalette.mutedText)
          .popover(isPresented: $showAllLocations, arrowEdge: .bottom) {
            allDestinationsPopover
          }
        }
      }

      if derived.destinations.isEmpty {
        Text("No destinations match current filters.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
      } else {
        let visible = Array(derived.destinations.prefix(6))
        LazyVGrid(
          columns: [
            GridItem(.flexible(), spacing: 28),
            GridItem(.flexible(), spacing: 28),
          ],
          spacing: 10
        ) {
          ForEach(visible) { dest in
            DestinationRow(
              destination: dest,
              barFraction: derived.maxDestinationCents > 0
                ? Double(max(0, dest.totalCents)) / Double(derived.maxDestinationCents)
                : 0,
              isActive: isDestinationActive(dest),
              redacted: state.privacyMode
            ) {
              withAnimation(editorialMotion(.easeOut(duration: 0.16), reduceMotion: reduceMotion)) {
                toggleDestination(dest)
              }
            }
          }
        }
      }
    }
  }

  private var allDestinationsPopover: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("All \(placeMode.label)")
          .font(EditorialType.sectionTitle)
        Spacer()
        Text("\(derived.destinations.count.formatted())")
          .font(EditorialType.meta)
          .foregroundStyle(EditorialPalette.mutedText)
      }
      EditorialRule()
      ScrollView {
        VStack(alignment: .leading, spacing: 6) {
          ForEach(derived.destinations) { dest in
            DestinationRow(
              destination: dest,
              barFraction: derived.maxDestinationCents > 0
                ? Double(max(0, dest.totalCents)) / Double(derived.maxDestinationCents)
                : 0,
              isActive: isDestinationActive(dest),
              redacted: state.privacyMode
            ) {
              toggleDestination(dest)
              showAllLocations = false
            }
          }
        }
      }
      .frame(width: 380, height: min(360, CGFloat(derived.destinations.count) * 48 + 8))
    }
    .padding(16)
    .background(EditorialPalette.elevatedSurface)
  }

  // MARK: - Editorial Ledger (pinned month headers!)

  private var ledgerSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      EditorialRule()

      HStack(spacing: 12) {
        EditorialSlidingTabs(
          options: AmazonLedgerMode.allCases,
          selection: $ledgerMode,
          label: \.label,
          namespace: ledgerModeNS,
          idPrefix: "amazonLedgerMode"
        )

        EditorialSearchField(
          placeholder: "Filter by item, order ID, or city…",
          text: $searchQuery,
          focus: $isSearchFocused
        )
        .frame(minWidth: 210, maxWidth: 340)

        Spacer(minLength: 8)

        HStack(spacing: 4) {
          ForEach(AmazonSortField.allCases) { field in
            EditorialSortPill(
              label: field.label,
              active: sortField == field,
              ascending: sortAscending
            ) {
              withAnimation(editorialMotion(.easeOut(duration: 0.14), reduceMotion: reduceMotion)) {
                if sortField == field {
                  sortAscending.toggle()
                } else {
                  sortField = field
                  sortAscending = (field == .title)
                }
              }
            }
          }
        }

        if ledgerMode == .orders && derived.groupedOrders.count <= 200 && !derived.groupedOrders.isEmpty {
          Button(expandedOrderIDs.count == derived.groupedOrders.count ? "Collapse" : "Expand") {
            withAnimation(editorialMotion(.spring(duration: 0.24, bounce: 0.1), reduceMotion: reduceMotion)) {
              if expandedOrderIDs.count == derived.groupedOrders.count {
                expandedOrderIDs.removeAll()
              } else {
                expandedOrderIDs = Set(derived.groupedOrders.map(\.orderId))
              }
            }
          }
          .buttonStyle(.plain)
          .font(EditorialType.controlRegular)
          .foregroundStyle(EditorialPalette.mutedText)
        }
      }

      if hasActiveFilters {
        HStack(spacing: 8) {
          if !selectedYear.isEmpty {
            EditorialFilterChip(label: selectedYear == currentCalendarYear ? "\(selectedYear) YTD" : selectedYear) {
              selectedYear = ""
            }
          }
          if !selectedCity.isEmpty {
            EditorialFilterChip(label: selectedCity == AmazonPlaceHelpers.unspecifiedToken ? "No address recorded" : selectedCity) {
              selectedCity = ""
            }
          }
          if !selectedPlace.isEmpty {
            EditorialFilterChip(
              label: selectedPlace == AmazonPlaceHelpers.unspecifiedToken
                ? "No address recorded"
                : AmazonHistoryEngine.shortPlaceLabel(selectedPlace)
            ) {
              selectedPlace = ""
            }
          }
          let qTrimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
          if !qTrimmed.isEmpty {
            EditorialFilterChip(label: "“\(qTrimmed)”") {
              searchQuery = ""
            }
          }
          Button("Reset all") {
            withAnimation(editorialMotion(.easeOut(duration: 0.16), reduceMotion: reduceMotion)) {
              resetFilters()
            }
          }
          .buttonStyle(.plain)
          .font(EditorialType.controlRegular)
          .foregroundStyle(EditorialPalette.mutedText)

          Spacer()

          Text(
            ledgerMode == .items
              ? "\(derived.sortedItems.count.formatted()) matching · \(MoneyFormatter.format(cents: derived.totalSpentCents, redacted: state.privacyMode))"
              : "\(derived.groupedOrders.count.formatted()) orders · \(MoneyFormatter.format(cents: derived.totalSpentCents, redacted: state.privacyMode))"
          )
          .font(EditorialType.meta)
          .foregroundStyle(EditorialPalette.mutedText)
          .monospacedDigit()
        }
      }

      if derived.sortedItems.isEmpty {
        emptyFilterState
      } else if ledgerMode == .items {
        if sortField == .date {
          LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
            ForEach(derived.groupedByMonth) { group in
              Section {
                ForEach(group.items) { item in
                  itemEditorialRow(item)
                }
              } header: {
                EditorialMonthHeader(
                  label: group.label,
                  count: group.items.count,
                  totalCents: group.totalCents,
                  redacted: state.privacyMode
                )
              }
            }
          }
        } else {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(derived.sortedItems) { item in
              itemEditorialRow(item)
            }
          }
        }
      } else {
        LazyVStack(alignment: .leading, spacing: 0) {
          ForEach(derived.groupedOrders) { order in
            EditorialOrderRow(
              order: order,
              placeMode: placeMode,
              isExpanded: expandedOrderIDs.contains(order.orderId),
              redacted: state.privacyMode,
              onToggle: {
                withAnimation(editorialMotion(.spring(duration: 0.26, bounce: 0.12), reduceMotion: reduceMotion)) {
                  if expandedOrderIDs.contains(order.orderId) {
                    expandedOrderIDs.remove(order.orderId)
                  } else {
                    expandedOrderIDs.insert(order.orderId)
                  }
                }
              },
              onCopyOrderId: {
                copyToPasteboard(order.orderId, toast: "Copied order ID \(order.orderId).")
              },
              onCopyTitle: { title in
                copyToPasteboard(title, toast: "Copied full item title.")
              }
            )
          }
        }
      }
    }
  }

  private func itemEditorialRow(_ item: AmazonItem) -> some View {
    let isExpanded = expandedItemID == item.id
    return EditorialItemRow(
      item: item,
      placeMode: placeMode,
      isExpanded: isExpanded,
      redacted: state.privacyMode,
      onToggle: {
        withAnimation(editorialMotion(.spring(duration: 0.26, bounce: 0.12), reduceMotion: reduceMotion)) {
          expandedItemID = isExpanded ? nil : item.id
        }
      },
      onCopyTitle: {
        copyToPasteboard(item.title, toast: "Copied full item title.")
      },
      onCopyOrderId: {
        copyToPasteboard(item.orderId, toast: "Copied order ID \(item.orderId).")
      },
      onOpenOrder: {
        withAnimation(editorialMotion(.spring(duration: 0.26, bounce: 0.14), reduceMotion: reduceMotion)) {
          ledgerMode = .orders
          searchQuery = item.orderId
          expandedOrderIDs.insert(item.orderId)
        }
      },
      onFilterYear: {
        withAnimation(editorialMotion(.spring(duration: 0.26, bounce: 0.12), reduceMotion: reduceMotion)) {
          selectedYear = item.year
        }
      },
      onFilterPlace: {
        guard let place = item.place, !place.isEmpty else { return }
        withAnimation(editorialMotion(.spring(duration: 0.22, bounce: 0.12), reduceMotion: reduceMotion)) {
          placeMode = .addresses
          selectedCity = ""
          selectedPlace = place
        }
      }
    )
  }

  private var emptyFilterState: some View {
    VStack(spacing: 12) {
      Image(systemName: "line.3.horizontal.decrease.circle")
        .font(.system(size: 28, weight: .light))
        .foregroundStyle(EditorialPalette.mutedText)
      Text("Nothing matches these filters")
        .font(EditorialType.rowTitle.weight(.semibold))
      Text("Try widening your year, destination, or search query.")
        .font(EditorialType.body)
        .foregroundStyle(EditorialPalette.mutedText)
      EditorialActionPill(
        title: "Reset filters",
        tint: AppTheme.expenseColor.opacity(0.16),
        foreground: EditorialPalette.terracottaText
      ) {
        withAnimation(editorialMotion(.easeOut(duration: 0.16), reduceMotion: reduceMotion)) {
          resetFilters()
        }
      }
      .padding(.top, 4)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 48)
  }

  private var emptyState: some View {
    ZStack {
      EditorialCanvas(primaryGlow: AppTheme.expenseColor, secondaryGlow: AppTheme.neutralAccent, glowX: 0.5)
      VStack(spacing: 16) {
        EditorialIconTile(symbol: "shippingbox", tint: EditorialPalette.terracottaText, size: 64)
        Text("No Amazon history yet")
          .font(.title2.weight(.semibold))
        Text("Drop your Amazon Transactions CSV anywhere on this window.\nStored locally and separately from bank accounts so nothing double-counts.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
          .multilineTextAlignment(.center)
          .frame(maxWidth: 420)
        EditorialActionPill(
          title: "Import Amazon CSV…",
          icon: "square.and.arrow.down",
          tint: AppTheme.incomeColor
        ) {
          state.presentCSVImporter()
        }
        .padding(.top, 4)
      }
      .padding(40)
    }
  }

  // MARK: - Memoized Derivation (runs only on filter/data change, never on hover)

  private func recomputeDerived() {
    let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    var scoped: [AmazonItem] = []
    var hiddenZero = 0
    var eligibleTotal: Int64 = 0

    for item in state.amazonItems {
      if !(hideZeroAmount && item.amountCents == 0) {
        eligibleTotal += item.amountCents
      }

      if !selectedYear.isEmpty && item.year != selectedYear { continue }
      if !matchesLocation(item) { continue }
      if !q.isEmpty {
        let placeText = item.place?.lowercased() ?? ""
        let matches = item.title.lowercased().contains(q)
          || item.orderId.lowercased().contains(q)
          || item.id.lowercased().contains(q)
          || placeText.contains(q)
        if !matches { continue }
      }

      if hideZeroAmount && item.amountCents == 0 {
        hiddenZero += 1
        continue
      }
      scoped.append(item)
    }

    let sorted = scoped.sorted { lhs, rhs in
      let result: Bool
      switch sortField {
      case .date:
        result = lhs.purchasedDate != rhs.purchasedDate
          ? lhs.purchasedDate < rhs.purchasedDate
          : lhs.orderId < rhs.orderId
      case .amount:
        result = lhs.amountCents != rhs.amountCents
          ? lhs.amountCents < rhs.amountCents
          : lhs.purchasedDate < rhs.purchasedDate
      case .title:
        result = lhs.shortTitle.localizedCaseInsensitiveCompare(rhs.shortTitle) == .orderedAscending
      }
      return sortAscending ? result : !result
    }

    let monthDict = Dictionary(grouping: sorted) { $0.yearMonth }
    let monthKeys = sortAscending ? monthDict.keys.sorted() : monthDict.keys.sorted(by: >)
    let monthGroups = monthKeys.map { ym in
      let list = monthDict[ym] ?? []
      return AmazonMonthGroup(
        yearMonth: ym,
        label: DateHelpers.monthLabel(ym),
        items: list,
        totalCents: list.reduce(0) { $0 + $1.amountCents }
      )
    }

    let orders = AmazonHistoryEngine.orders(from: scoped).sorted { lhs, rhs in
      let result: Bool
      switch sortField {
      case .date: result = lhs.purchasedDate < rhs.purchasedDate
      case .amount: result = lhs.totalCents < rhs.totalCents
      case .title:
        let a = lhs.items.first?.shortTitle ?? ""
        let b = rhs.items.first?.shortTitle ?? ""
        result = a.localizedCaseInsensitiveCompare(b) == .orderedAscending
      }
      return sortAscending ? result : !result
    }

    let rawYears = AmazonHistoryEngine.spendByYear(from: scoped).map(AmazonPeriodPoint.init)
    let yearPoints: [AmazonPeriodPoint]
    if rawYears.count >= 2,
       let first = Int(rawYears[0].period),
       let last = Int(rawYears[rawYears.count - 1].period),
       last - first <= 30 {
      let map = Dictionary(uniqueKeysWithValues: rawYears.map { ($0.period, $0) })
      yearPoints = (first...last).map { year in
        let key = String(year)
        return map[key] ?? AmazonPeriodPoint(period: key, label: key, totalCents: 0, orderCount: 0, itemCount: 0)
      }
    } else {
      yearPoints = rawYears
    }

    let monthPoints = AmazonHistoryEngine.spendByMonth(from: scoped).map(AmazonPeriodPoint.init)
    let grandTotal = scoped.reduce(Int64(0)) { $0 + max(0, $1.amountCents) }

    let dests: [AmazonDestination]
    switch placeMode {
    case .addresses:
      dests = AmazonHistoryEngine.spendByPlace(from: scoped).map { entry in
        let isUnspecified = entry.place.isEmpty
        return AmazonDestination(
          id: entry.id,
          filterValue: isUnspecified ? AmazonPlaceHelpers.unspecifiedToken : entry.place,
          label: isUnspecified ? "No address recorded" : entry.displayLabel,
          tooltip: isUnspecified ? "Summary rows without a recorded shipping address" : entry.place,
          totalCents: entry.totalCents,
          orderCount: entry.orderCount,
          itemCount: entry.itemCount,
          share: entry.share,
          isUnspecified: isUnspecified
        )
      }
    case .cities:
      let grouped = Dictionary(grouping: scoped) { item -> String in
        guard let place = item.place, !place.isEmpty else {
          return AmazonPlaceHelpers.unspecifiedToken
        }
        return AmazonPlaceHelpers.cityLabel(for: place)
      }
      dests = grouped.map { key, list in
        let isUnspecified = key == AmazonPlaceHelpers.unspecifiedToken
        let total = list.reduce(Int64(0)) { $0 + $1.amountCents }
        let orderCount = Set(list.filter { $0.amountCents != 0 }.map(\.orderId)).count
        let share = grandTotal > 0 ? Double(max(0, total)) / Double(grandTotal) : 0
        return AmazonDestination(
          id: key,
          filterValue: key,
          label: isUnspecified ? "No address recorded" : key,
          tooltip: isUnspecified
            ? "Summary rows without a recorded shipping address"
            : "\(key) · \(orderCount.formatted()) \(orderCount == 1 ? "order" : "orders") · \(list.count.formatted()) items",
          totalCents: total,
          orderCount: orderCount,
          itemCount: list.count,
          share: share,
          isUnspecified: isUnspecified
        )
      }
      .sorted { $0.totalCents > $1.totalCents }
    }

    let totalSpent = scoped.reduce(Int64(0)) { $0 + $1.amountCents }
    let totalUnits = scoped.reduce(0) { $0 + ($1.quantity ?? 1) }
    let nonZeroValues = orders.map(\.totalCents).filter { $0 != 0 }.sorted()
    let avgCents = nonZeroValues.isEmpty ? 0 : nonZeroValues.reduce(Int64(0), +) / Int64(nonZeroValues.count)
    let medianCents: Int64 = {
      guard !nonZeroValues.isEmpty else { return 0 }
      let mid = nonZeroValues.count / 2
      return nonZeroValues.count.isMultiple(of: 2)
        ? (nonZeroValues[mid - 1] + nonZeroValues[mid]) / 2
        : nonZeroValues[mid]
    }()

    derived = AmazonDerivedData(
      availableYears: AmazonHistoryEngine.availableYears(from: state.amazonItems),
      sortedItems: sorted,
      groupedByMonth: monthGroups,
      groupedOrders: orders,
      yearChartPoints: yearPoints,
      monthChartPoints: monthPoints,
      destinations: dests,
      maxDestinationCents: dests.map { max(0, $0.totalCents) }.max() ?? 0,
      hiddenZeroCount: hiddenZero,
      totalSpentCents: totalSpent,
      allEligibleSpendCents: eligibleTotal,
      totalUnits: totalUnits,
      averageOrderCents: avgCents,
      medianOrderCents: medianCents
    )
  }

  // MARK: - Helpers

  private func isPartialPeriod(_ point: AmazonPeriodPoint) -> Bool {
    selectedYear.isEmpty && point.period == currentCalendarYear
  }

  private func compactCurrency(_ dollars: Double) -> String {
    if dollars == 0 { return "$0" }
    if dollars >= 1_000 {
      let k = dollars / 1_000.0
      return k.truncatingRemainder(dividingBy: 1) == 0 ? "$\(Int(k))k" : String(format: "$%.1fk", k)
    }
    return "$\(Int(dollars.rounded()).formatted())"
  }

  private func matchesLocation(_ item: AmazonItem) -> Bool {
    if !selectedPlace.isEmpty {
      if selectedPlace == AmazonPlaceHelpers.unspecifiedToken {
        if let p = item.place, !p.isEmpty { return false }
      } else if item.place != selectedPlace {
        return false
      }
    }
    if !selectedCity.isEmpty {
      if selectedCity == AmazonPlaceHelpers.unspecifiedToken {
        if let p = item.place, !p.isEmpty { return false }
      } else if AmazonPlaceHelpers.cityLabel(for: item.place) != selectedCity {
        return false
      }
    }
    return true
  }

  private func isDestinationActive(_ dest: AmazonDestination) -> Bool {
    switch placeMode {
    case .addresses: return selectedPlace == dest.filterValue
    case .cities: return selectedCity == dest.filterValue
    }
  }

  private func toggleDestination(_ dest: AmazonDestination) {
    let active = isDestinationActive(dest)
    switch placeMode {
    case .addresses:
      selectedCity = ""
      selectedPlace = active ? "" : dest.filterValue
    case .cities:
      selectedPlace = ""
      selectedCity = active ? "" : dest.filterValue
    }
  }

  private func resetFilters() {
    selectedYear = ""
    selectedPlace = ""
    selectedCity = ""
    searchQuery = ""
    hoveredPeriod = nil
  }

  private func copyToPasteboard(_ text: String, toast: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    state.showToast(toast)
  }

  private func exportFilteredCSV() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = "amazon-\(selectedYear.isEmpty ? "all-years" : selectedYear).csv"
    guard panel.runModal() == .OK, let url = panel.url else { return }

    var lines = ["date,order_id,line_id,title,quantity,amount,location,is_summary"]
    for item in derived.sortedItems {
      let amount = String(format: "%.2f", Double(item.amountCents) / 100.0)
      let fields = [
        item.purchasedDate,
        item.orderId,
        item.id,
        item.title,
        item.quantity.map(String.init) ?? "",
        amount,
        item.place ?? "",
        item.isSummary ? "true" : "false",
      ]
      lines.append(fields.map(csvEscape).joined(separator: ","))
    }
    do {
      try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
      state.showToast("Exported \(derived.sortedItems.count.formatted()) rows to \(url.lastPathComponent).")
    } catch {
      state.setError(error, title: "Couldn’t export CSV")
    }
  }

  private func csvEscape(_ value: String) -> String {
    if value.contains(",") || value.contains("\"") || value.contains("\n") {
      return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    return value
  }
}

// MARK: - Subviews

private struct DestinationRow: View {
  let destination: AmazonDestination
  let barFraction: Double
  let isActive: Bool
  let redacted: Bool
  let action: () -> Void

  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 8) {
          Text(destination.label)
            .font(EditorialType.body.weight(isActive ? .semibold : .regular))
            .foregroundStyle(.primary)
            .lineLimit(1)
          Spacer(minLength: 8)
          MoneyText(cents: destination.totalCents, redacted: redacted, wholeDollars: true)
            .font(EditorialType.body.weight(.medium))
          if !redacted {
            Text("\(Int((destination.share * 100).rounded()))%")
              .font(EditorialType.meta)
              .foregroundStyle(EditorialPalette.mutedText)
              .monospacedDigit()
              .frame(width: 34, alignment: .trailing)
          }
        }
        GeometryReader { geo in
          ZStack(alignment: .leading) {
            Capsule().fill(EditorialPalette.hairline)
            Capsule()
              .fill(EditorialPalette.expenseBarGradient)
              .opacity(isActive ? 1.0 : 0.70)
              .frame(width: max(5, geo.size.width * barFraction))
          }
        }
        .frame(height: 4)
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 8)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(
            isActive
              ? AppTheme.expenseColor.opacity(0.12)
              : (isHovered ? EditorialPalette.hoverFill : .clear)
          )
      )
      .overlay(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .strokeBorder(isActive ? AppTheme.expenseColor.opacity(0.32) : .clear, lineWidth: 0.75)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .help(destination.tooltip)
    .accessibilityAddTraits(isActive ? [.isSelected] : [])
  }
}

private struct EditorialItemRow: View {
  let item: AmazonItem
  let placeMode: AmazonPlaceMode
  let isExpanded: Bool
  let redacted: Bool
  let onToggle: () -> Void
  let onCopyTitle: () -> Void
  let onCopyOrderId: () -> Void
  let onOpenOrder: () -> Void
  let onFilterYear: () -> Void
  let onFilterPlace: () -> Void

  @State private var isHovered = false

  var body: some View {
    let glyph = EditorialGlyphs.forAmazonItem(item.title, isSummary: item.isSummary)
    let locationText: String = {
      guard let place = item.place, !place.isEmpty else {
        return "No address recorded"
      }
      return placeMode == .cities
        ? AmazonPlaceHelpers.cityLabel(for: place)
        : AmazonHistoryEngine.shortPlaceLabel(place)
    }()

    VStack(alignment: .leading, spacing: 0) {
      Button(action: onToggle) {
        HStack(spacing: 14) {
          EditorialIconTile(symbol: glyph.symbol, tint: glyph.tint, size: 36)

          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
              Text(item.shortTitle)
                .font(EditorialType.rowTitle)
                .foregroundStyle(.primary)
                .lineLimit(1)

              if item.isSummary {
                Text("Summary")
                  .font(EditorialType.badge)
                  .foregroundStyle(EditorialPalette.slateBright)
                  .padding(.horizontal, 7)
                  .padding(.vertical, 1.5)
                  .background(Capsule().fill(AppTheme.neutralAccent.opacity(0.16)))
              } else if let qty = item.quantity, qty > 1 {
                Text("×\(qty)")
                  .font(EditorialType.badge)
                  .foregroundStyle(EditorialPalette.mutedText)
                  .padding(.horizontal, 7)
                  .padding(.vertical, 1.5)
                  .background(Capsule().fill(EditorialPalette.subtleFill))
              }
            }

            HStack(spacing: 6) {
              Text(DateHelpers.shortDateLabel(item.purchasedDate)).monospacedDigit()
              EditorialDot()
              Text(locationText).lineLimit(1)
              EditorialDot()
              Text(item.orderId).font(EditorialType.mono).lineLimit(1)
            }
            .font(EditorialType.meta)
            .foregroundStyle(EditorialPalette.mutedText)
          }

          Spacer(minLength: 16)

          if isHovered || isExpanded {
            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
              .font(.system(size: 11, weight: .semibold))
              .foregroundStyle(EditorialPalette.mutedText)
              .accessibilityHidden(true)
          }

          SplitMoneyText(
            cents: item.amountCents,
            redacted: redacted,
            wholeSize: 15,
            fractionSize: 12,
            showPlus: item.amountCents < 0,
            color: redacted || item.amountCents == 0
              ? EditorialPalette.mutedText
              : (item.amountCents < 0 ? EditorialPalette.emeraldText : .primary)
          )
          .frame(minWidth: 92, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10.5)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .onHover { isHovered = $0 }
      .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
      .contextMenu {
        Button("Copy Full Title", action: onCopyTitle)
        Button("Copy Order ID", action: onCopyOrderId)
        Divider()
        Button("View Full Order", action: onOpenOrder)
        Button("Filter to \(item.year)", action: onFilterYear)
        if let place = item.place, !place.isEmpty {
          Button("Filter to Location", action: onFilterPlace)
        }
      }

      if isExpanded {
        VStack(alignment: .leading, spacing: 10) {
          Text(item.title)
            .font(EditorialType.body)
            .foregroundStyle(.primary)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)

          HStack(spacing: 16) {
            if !item.rawDate.isEmpty {
              Label(item.rawDate, systemImage: "calendar")
            }
            Label(item.id, systemImage: "number")
              .font(EditorialType.mono)
              .textSelection(.enabled)
            Label(item.quantity.map { "Qty \($0)" } ?? "Summary row", systemImage: "shippingbox")
            Label(item.place ?? "No address recorded", systemImage: "mappin.and.ellipse")
              .lineLimit(1)
          }
          .font(EditorialType.meta)
          .foregroundStyle(EditorialPalette.mutedText)

          HStack(spacing: 8) {
            EditorialActionPill(title: "Copy Title", icon: "doc.on.doc", action: onCopyTitle)
            EditorialActionPill(title: "Copy Order ID", icon: "number", action: onCopyOrderId)
            EditorialActionPill(title: "View Order", icon: "arrow.right.circle", action: onOpenOrder)
            Spacer()
          }
          .padding(.top, 2)
        }
        .padding(.leading, 62)
        .padding(.trailing, 14)
        .padding(.bottom, 14)
        .padding(.top, 2)
        .transition(.opacity.combined(with: .move(edge: .top)))
      }
    }
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(
          isExpanded
            ? AppTheme.expenseColor.opacity(0.08)
            : (isHovered ? EditorialPalette.hoverFill : .clear)
        )
    )
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(isExpanded ? AppTheme.expenseColor.opacity(0.24) : .clear, lineWidth: 0.75)
    )
    .overlay(alignment: .bottom) {
      if !isExpanded {
        EditorialRule(opacity: 0.55)
          .padding(.leading, 62)
          .padding(.trailing, 12)
      }
    }
    .padding(.vertical, isExpanded ? 3 : 0)
  }
}

private struct EditorialOrderRow: View {
  let order: AmazonOrderSummary
  let placeMode: AmazonPlaceMode
  let isExpanded: Bool
  let redacted: Bool
  let onToggle: () -> Void
  let onCopyOrderId: () -> Void
  let onCopyTitle: (String) -> Void

  @State private var isHovered = false

  var body: some View {
    let placeText: String = {
      guard let place = order.place, !place.isEmpty else { return "No address recorded" }
      return placeMode == .cities
        ? AmazonPlaceHelpers.cityLabel(for: place)
        : AmazonHistoryEngine.shortPlaceLabel(place)
    }()

    VStack(alignment: .leading, spacing: 0) {
      Button(action: onToggle) {
        HStack(spacing: 14) {
          EditorialIconTile(
            symbol: order.items.count > 1 ? "shippingbox.and.arrow.backward" : "shippingbox",
            tint: isExpanded ? EditorialPalette.terracottaText : EditorialPalette.mutedText,
            size: 36
          )

          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
              Text(
                order.items.count == 1
                  ? order.items[0].shortTitle
                  : "\(order.items.count) items · \(order.items[0].shortTitle)"
              )
              .font(EditorialType.rowTitle)
              .foregroundStyle(.primary)
              .lineLimit(1)

              if order.isSummaryOnly {
                Text("Summary")
                  .font(EditorialType.badge)
                  .foregroundStyle(EditorialPalette.slateBright)
                  .padding(.horizontal, 7)
                  .padding(.vertical, 1.5)
                  .background(Capsule().fill(AppTheme.neutralAccent.opacity(0.16)))
              }
            }

            HStack(spacing: 6) {
              Text(DateHelpers.shortDateLabel(order.purchasedDate)).monospacedDigit()
              EditorialDot()
              Text("\(order.totalUnits.formatted()) unit\(order.totalUnits == 1 ? "" : "s")")
              EditorialDot()
              Text(placeText).lineLimit(1)
              EditorialDot()
              Text(order.orderId).font(EditorialType.mono).lineLimit(1)
            }
            .font(EditorialType.meta)
            .foregroundStyle(EditorialPalette.mutedText)
          }

          Spacer(minLength: 16)

          Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(EditorialPalette.mutedText)
            .accessibilityHidden(true)

          SplitMoneyText(
            cents: order.totalCents,
            redacted: redacted,
            wholeSize: 15,
            fractionSize: 12
          )
          .frame(minWidth: 92, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10.5)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .onHover { isHovered = $0 }
      .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
      .contextMenu {
        Button("Copy Order ID", action: onCopyOrderId)
        if let first = order.items.first {
          Button("Copy First Item Title") { onCopyTitle(first.title) }
        }
      }

      if isExpanded {
        VStack(alignment: .leading, spacing: 8) {
          ForEach(order.items) { item in
            HStack(alignment: .top, spacing: 10) {
              Text(item.lineNumber.map { "#\($0)" } ?? "•")
                .font(EditorialType.meta.monospacedDigit())
                .foregroundStyle(EditorialPalette.mutedText)
                .frame(width: 28, alignment: .trailing)
              VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                  .font(EditorialType.body)
                  .foregroundStyle(.primary)
                  .textSelection(.enabled)
                HStack(spacing: 8) {
                  Text(item.id).font(EditorialType.mono)
                  if let qty = item.quantity { Text("Qty \(qty)") }
                }
                .font(EditorialType.meta)
                .foregroundStyle(EditorialPalette.mutedText)
              }
              Spacer()
              MoneyText(cents: item.amountCents, redacted: redacted)
                .font(EditorialType.body.weight(.semibold))
            }
            .contextMenu {
              Button("Copy Full Title") { onCopyTitle(item.title) }
              Button("Copy Order ID", action: onCopyOrderId)
            }
          }
        }
        .padding(.leading, 62)
        .padding(.trailing, 14)
        .padding(.bottom, 14)
        .padding(.top, 2)
        .transition(.opacity.combined(with: .move(edge: .top)))
      }
    }
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(
          isExpanded
            ? AppTheme.expenseColor.opacity(0.08)
            : (isHovered ? EditorialPalette.hoverFill : .clear)
        )
    )
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(isExpanded ? AppTheme.expenseColor.opacity(0.24) : .clear, lineWidth: 0.75)
    )
    .overlay(alignment: .bottom) {
      if !isExpanded {
        EditorialRule(opacity: 0.55)
          .padding(.leading, 62)
          .padding(.trailing, 12)
      }
    }
    .padding(.vertical, isExpanded ? 3 : 0)
  }
}
