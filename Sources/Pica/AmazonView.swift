import Charts
import PicaCore
import SwiftUI

private enum AmazonViewMode: String, CaseIterable, Identifiable {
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

struct AmazonView: View {
  @Bindable var state: AppState

  @State private var selectedYear: String = ""
  @State private var selectedPlace: String = ""
  @State private var hideZeroAmount: Bool = true
  @State private var searchQuery: String = ""
  @State private var viewMode: AmazonViewMode = .items
  @State private var selectedItemID: AmazonItem.ID?
  @State private var expandedOrderIDs: Set<String> = []
  @State private var hoveredPeriod: String?
  @State private var sortOrder = [KeyPathComparator(\AmazonItem.purchasedDate, order: .reverse)]

  private var availableYears: [String] {
    AmazonHistoryEngine.availableYears(from: state.amazonItems)
  }

  private var availablePlaces: [String] {
    AmazonHistoryEngine.availablePlaces(from: state.amazonItems)
  }

  private var scopedItems: [AmazonItem] {
    let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return state.amazonItems.filter { item in
      if hideZeroAmount && item.amountCents == 0 { return false }
      if !selectedYear.isEmpty && item.year != selectedYear { return false }
      if !selectedPlace.isEmpty {
        if selectedPlace == "__unspecified__" {
          if let p = item.place, !p.isEmpty { return false }
        } else if item.place != selectedPlace {
          return false
        }
      }
      if !q.isEmpty {
        let placeText = item.place?.lowercased() ?? ""
        return item.title.lowercased().contains(q)
          || item.orderId.lowercased().contains(q)
          || item.id.lowercased().contains(q)
          || placeText.contains(q)
      }
      return true
    }
  }

  private var sortedItems: [AmazonItem] {
    scopedItems.sorted(using: sortOrder)
  }

  private var groupedOrders: [AmazonOrderSummary] {
    AmazonHistoryEngine.orders(from: scopedItems)
  }

  private var selectedItem: AmazonItem? {
    guard let selectedItemID else { return nil }
    return state.amazonItems.first { $0.id == selectedItemID }
  }

  private var chartPoints: [AmazonSpendPoint] {
    if selectedYear.isEmpty {
      return AmazonHistoryEngine.spendByYear(from: scopedItems)
    } else {
      return AmazonHistoryEngine.spendByMonth(from: scopedItems)
    }
  }

  private var activeChartPoint: AmazonSpendPoint? {
    if let hoveredPeriod {
      return chartPoints.first { $0.period == hoveredPeriod }
    }
    return chartPoints.last
  }

  private var placeBreakdown: [AmazonPlaceSpend] {
    AmazonHistoryEngine.spendByPlace(from: scopedItems)
  }

  private var totalSpentCents: Int64 {
    scopedItems.reduce(0) { $0 + $1.amountCents }
  }

  private var totalUnits: Int {
    scopedItems.reduce(0) { $0 + ($1.quantity ?? 1) }
  }

  private var averageOrderCents: Int64 {
    let nonZeroOrders = groupedOrders.filter { $0.totalCents != 0 }
    guard !nonZeroOrders.isEmpty else { return 0 }
    let sum = nonZeroOrders.reduce(Int64(0)) { $0 + $1.totalCents }
    return sum / Int64(nonZeroOrders.count)
  }

  private var hiddenZeroCount: Int {
    state.amazonItems.filter { item in
      guard item.amountCents == 0 else { return false }
      if !selectedYear.isEmpty && item.year != selectedYear { return false }
      if !selectedPlace.isEmpty {
        if selectedPlace == "__unspecified__" {
          if let p = item.place, !p.isEmpty { return false }
        } else if item.place != selectedPlace {
          return false
        }
      }
      return true
    }.count
  }

  var body: some View {
    if state.amazonItems.isEmpty {
      emptyState
    } else {
      VStack(spacing: 0) {
        // Filter Toolbar
        filterBar
        Divider()

        ScrollView {
          VStack(alignment: .leading, spacing: 18) {
            // Subtle isolation badge
            HStack(spacing: 8) {
              Image(systemName: "shippingbox.fill")
                .font(.caption)
                .foregroundStyle(AppTheme.incomeColor)
              Text("Isolated from bank accounts — these orders do not affect Overview, Spending, or Ledger totals.")
                .font(.caption)
                .foregroundStyle(.secondary)
              Spacer()
              if hideZeroAmount && hiddenZeroCount > 0 {
                Text("\(hiddenZeroCount) $0 item\(hiddenZeroCount == 1 ? "" : "s") hidden")
                  .font(.caption2)
                  .foregroundStyle(.tertiary)
              }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassEffect(.regular.tint(AppTheme.incomeColor.opacity(0.08)), in: .capsule)

            // KPI Strip
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
              amazonKPICard(
                title: "Total Spent",
                subtitle: selectedYear.isEmpty ? "All imported years" : selectedYear,
                value: MoneyFormatter.format(cents: totalSpentCents, redacted: state.privacyMode),
                accent: AppTheme.expenseColor
              )
              amazonKPICard(
                title: "Orders",
                subtitle: "\(scopedItems.count) line items",
                value: "\(groupedOrders.count)",
                accent: AppTheme.neutralAccent
              )
              amazonKPICard(
                title: "Units",
                subtitle: "Sum of quantities",
                value: "\(totalUnits)",
                accent: AppTheme.incomeColor
              )
              amazonKPICard(
                title: "Avg. Order",
                subtitle: "Mean non-zero order",
                value: MoneyFormatter.format(cents: averageOrderCents, redacted: state.privacyMode),
                accent: Color(hex: "#6D597A")
              )
            }

            // Chart + Shipping Locations
            HStack(alignment: .top, spacing: 16) {
              // Spend Over Time Chart
              VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                  VStack(alignment: .leading, spacing: 2) {
                    Text(selectedYear.isEmpty ? "Spend by Year" : "Monthly Spend · \(selectedYear)")
                      .font(.headline)
                    Text(selectedYear.isEmpty ? "All matching Amazon orders" : "Itemized totals by month")
                      .font(.caption)
                      .foregroundStyle(.secondary)
                  }
                  Spacer()
                  if let point = activeChartPoint {
                    HStack(spacing: 10) {
                      Text(point.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                      MoneyText(cents: point.totalCents, redacted: state.privacyMode, wholeDollars: true)
                        .font(.caption.weight(.semibold))
                      Text("\(point.orderCount) ord")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .glassEffect(.regular, in: .capsule)
                  }
                }

                if chartPoints.isEmpty {
                  Text("No Amazon items match the current filters.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 200)
                } else {
                  Chart(chartPoints) { point in
                    BarMark(
                      x: .value("Period", point.period),
                      y: .value("Spend", Double(max(0, point.totalCents)) / 100.0)
                    )
                    .foregroundStyle(AppTheme.expenseColor.opacity(hoveredPeriod == nil || hoveredPeriod == point.period ? 0.86 : 0.32))
                    .cornerRadius(4)
                  }
                  .chartXAxis {
                    AxisMarks(values: chartPoints.map(\.period)) { value in
                      AxisValueLabel {
                        if let period = value.as(String.self) {
                          Text(selectedYear.isEmpty ? period : String(DateHelpers.monthLabel(period).prefix(3)))
                            .font(.caption2)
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
                  .chartXSelection(value: $hoveredPeriod)
                  .frame(height: 220)
                }
              }
              .padding(18)
              .frame(maxWidth: .infinity, alignment: .topLeading)
              .cardSurface()

              // Shipping Locations Breakdown
              VStack(alignment: .leading, spacing: 10) {
                HStack {
                  Text("Shipping Locations")
                    .font(.headline)
                  Spacer()
                  if !selectedPlace.isEmpty {
                    Button("Show all") {
                      selectedPlace = ""
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                  }
                }

                if placeBreakdown.isEmpty {
                  Text("No locations.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                } else {
                  ForEach(placeBreakdown.prefix(6)) { entry in
                    let filterValue = entry.place.isEmpty ? "__unspecified__" : entry.place
                    let isActive = selectedPlace == filterValue
                    Button {
                      selectedPlace = isActive ? "" : filterValue
                    } label: {
                      VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                          Text(entry.displayLabel)
                            .font(.caption.weight(isActive ? .semibold : .regular))
                            .lineLimit(1)
                          Spacer()
                          MoneyText(cents: entry.totalCents, redacted: state.privacyMode, wholeDollars: true)
                            .font(.caption.weight(.medium))
                        }
                        GeometryReader { geo in
                          ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.06))
                            Capsule()
                              .fill(isActive ? AppTheme.incomeColor : AppTheme.neutralAccent.opacity(0.75))
                              .frame(width: max(4, geo.size.width * entry.share))
                          }
                        }
                        .frame(height: 4)
                      }
                    }
                    .buttonStyle(.plain)
                  }
                }
              }
              .padding(18)
              .frame(width: 280, alignment: .topLeading)
              .cardSurface()
            }

            // Items Table or Grouped Orders
            VStack(alignment: .leading, spacing: 0) {
              HStack {
                Picker("View Mode", selection: $viewMode) {
                  ForEach(AmazonViewMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                  }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)

                Spacer()

                Text(viewMode == .items ? "\(sortedItems.count) items" : "\(groupedOrders.count) orders")
                  .font(.caption)
                  .foregroundStyle(.secondary)
                  .monospacedDigit()
              }
              .padding(.horizontal, 16)
              .padding(.vertical, 12)

              Divider()

              if viewMode == .items {
                Table(sortedItems, selection: $selectedItemID, sortOrder: $sortOrder) {
                  TableColumn("Date", value: \.purchasedDate) { item in
                    Text(DateHelpers.shortDateLabel(item.purchasedDate))
                      .monospacedDigit()
                      .foregroundStyle(.secondary)
                  }
                  .width(min: 92, ideal: 105, max: 125)

                  TableColumn("Item", value: \.shortTitle) { item in
                    HStack(spacing: 6) {
                      Text(item.shortTitle)
                        .lineLimit(1)
                      if item.isSummary {
                        Text("Summary")
                          .font(.caption2.weight(.medium))
                          .padding(.horizontal, 5)
                          .padding(.vertical, 1)
                          .background(Capsule().fill(AppTheme.neutralAccent.opacity(0.14)))
                          .foregroundStyle(AppTheme.neutralAccent)
                      } else if let qty = item.quantity, qty > 1 {
                        Text("×\(qty)")
                          .font(.caption2.weight(.medium))
                          .padding(.horizontal, 5)
                          .padding(.vertical, 1)
                          .background(Capsule().fill(Color.primary.opacity(0.07)))
                          .foregroundStyle(.secondary)
                      }
                    }
                  }
                  .width(min: 230, ideal: 340)

                  TableColumn("Order ID", value: \.orderId) { item in
                    Text(item.orderId)
                      .font(.caption.monospaced())
                      .foregroundStyle(.secondary)
                      .lineLimit(1)
                  }
                  .width(min: 145, ideal: 165, max: 185)

                  TableColumn("Location", value: \.sortablePlace) { item in
                    Text(item.placeLabel)
                      .font(.caption)
                      .foregroundStyle(.secondary)
                      .lineLimit(1)
                  }
                  .width(min: 120, ideal: 190)

                  TableColumn("Amount", value: \.amountCents) { item in
                    HStack {
                      Spacer()
                      MoneyText(
                        cents: item.amountCents,
                        redacted: state.privacyMode,
                        showPlus: item.amountCents < 0,
                        colored: false
                      )
                      .fontWeight(.medium)
                      .opacity(item.amountCents == 0 ? 0.5 : 1.0)
                    }
                  }
                  .width(min: 86, ideal: 102, max: 125)
                }
                .frame(minHeight: 340)
              } else {
                LazyVStack(spacing: 0) {
                  ForEach(groupedOrders) { order in
                    let isExpanded = expandedOrderIDs.contains(order.orderId)
                    VStack(alignment: .leading, spacing: 0) {
                      Button {
                        if isExpanded {
                          expandedOrderIDs.remove(order.orderId)
                        } else {
                          expandedOrderIDs.insert(order.orderId)
                        }
                      } label: {
                        HStack(spacing: 12) {
                          Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .frame(width: 12)
                          Text(DateHelpers.shortDateLabel(order.purchasedDate))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 92, alignment: .leading)
                          VStack(alignment: .leading, spacing: 1) {
                            Text(order.items.count == 1 ? order.items[0].shortTitle : "\(order.items.count) items · \(order.items[0].shortTitle)")
                              .font(.callout.weight(.medium))
                              .lineLimit(1)
                            HStack(spacing: 8) {
                              Text(order.orderId)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.tertiary)
                              Text(order.placeLabel)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            }
                          }
                          Spacer()
                          MoneyText(cents: order.totalCents, redacted: state.privacyMode)
                            .font(.callout.weight(.semibold))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                      }
                      .buttonStyle(.plain)

                      if isExpanded {
                        VStack(spacing: 6) {
                          ForEach(order.items) { item in
                            HStack(alignment: .top, spacing: 10) {
                              Text(item.lineNumber.map { "#\($0)" } ?? "•")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                                .frame(width: 22, alignment: .trailing)
                              VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                  .font(.caption)
                                  .textSelection(.enabled)
                                HStack(spacing: 8) {
                                  Text(item.id)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.tertiary)
                                  if let qty = item.quantity {
                                    Text("Qty \(qty)")
                                      .font(.caption2)
                                      .foregroundStyle(.secondary)
                                  }
                                }
                              }
                              Spacer()
                              MoneyText(cents: item.amountCents, redacted: state.privacyMode)
                                .font(.caption.weight(.medium))
                            }
                            .padding(.vertical, 2)
                          }
                        }
                        .padding(.leading, 40)
                        .padding(.trailing, 18)
                        .padding(.bottom, 10)
                        .background(Color.primary.opacity(0.02))
                      }
                      Divider().opacity(0.5)
                    }
                  }
                }
              }
            }
            .cardSurface()
          }
          .padding(24)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)

        // Immutable Raw Item Inspector Footer (Items mode)
        if viewMode == .items, let item = selectedItem {
          Divider()
          VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
              Text("FULL AMAZON ITEM TITLE (IMMUTABLE)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
              Spacer()
              Text(item.id)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
            Text(item.title)
              .font(.caption)
              .textSelection(.enabled)
            HStack(spacing: 16) {
              if !item.rawDate.isEmpty {
                Label(item.rawDate, systemImage: "clock")
              }
              Label(item.quantity.map { "Quantity: \($0)" } ?? "Summary row (no quantity)", systemImage: "number")
              Label(item.place ?? "No shipping address recorded", systemImage: "mappin.and.ellipse")
                .lineLimit(1)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
          }
          .padding(.horizontal, 18)
          .padding(.vertical, 10)
          .background(Color(nsColor: .controlBackgroundColor))
        }
      }
    }
  }

  private var filterBar: some View {
    HStack(spacing: 12) {
      TextField("Search item title, order ID, or location…", text: $searchQuery)
        .textFieldStyle(.roundedBorder)
        .frame(maxWidth: 300)

      Picker("Year", selection: $selectedYear) {
        Text("All Years").tag("")
        ForEach(availableYears, id: \.self) { year in
          Text(year).tag(year)
        }
      }
      .frame(maxWidth: 115)

      Picker("Location", selection: $selectedPlace) {
        Text("All Locations").tag("")
        ForEach(availablePlaces, id: \.self) { place in
          Text(AmazonHistoryEngine.shortPlaceLabel(place)).tag(place)
        }
        if state.amazonItems.contains(where: { ($0.place ?? "").isEmpty }) {
          Divider()
          Text("Summary / Unspecified").tag("__unspecified__")
        }
      }
      .frame(maxWidth: 220)

      Toggle("Hide $0", isOn: $hideZeroAmount)
        .toggleStyle(.checkbox)
        .font(.caption)

      Spacer()

      if !selectedYear.isEmpty || !selectedPlace.isEmpty || !searchQuery.isEmpty {
        Button("Clear") {
          selectedYear = ""
          selectedPlace = ""
          searchQuery = ""
        }
        .buttonStyle(.link)
        .font(.caption)
      }
    }
    .padding(.horizontal, 18)
    .padding(.vertical, 10)
  }

  private var emptyState: some View {
    ContentUnavailableView {
      Label("No Amazon history imported", systemImage: "shippingbox")
    } description: {
      Text("Drop your Amazon Transactions CSV anywhere on this window or click Import CSV.\nOrders are stored locally and separately from bank accounts so nothing double-counts.")
    } actions: {
      Button {
        state.presentCSVImporter()
      } label: {
        Label("Import Amazon CSV…", systemImage: "square.and.arrow.down")
      }
      .buttonStyle(.glassProminent)
      .tint(AppTheme.incomeColor)
    }
  }

  private func amazonKPICard(title: String, subtitle: String, value: String, accent: Color) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Circle().fill(accent).frame(width: 7, height: 7)
        Text(title)
          .font(.caption.weight(.medium))
          .foregroundStyle(.secondary)
      }
      Text(value)
        .font(.title2.weight(.semibold))
        .monospacedDigit()
      Text(subtitle)
        .font(.caption2)
        .foregroundStyle(.tertiary)
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardSurface()
  }
}
