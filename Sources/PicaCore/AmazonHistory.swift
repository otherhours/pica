import Foundation

public struct AmazonItem: Identifiable, Codable, Equatable, Sendable {
  /// Unique Amazon line identifier (e.g. `112-5580398-7447437-LINE-02`).
  public var id: String
  /// Order identifier without the `-LINE-XX` suffix.
  public var orderId: String
  public var lineNumber: Int?
  /// Calendar purchase date in `YYYY-MM-DD` format (timezone-independent).
  public var purchasedDate: String
  /// Original exported timestamp string for inspection.
  public var rawDate: String
  /// Spend stored in exact integer cents (positive = charge, negative = refund).
  public var amountCents: Int64
  /// Immutable full product title from the CSV.
  public var title: String
  public var quantity: Int?
  public var place: String?
  /// True when both `Original Quantity` and `Place` were blank (order-level summary row).
  public var isSummary: Bool
  public var isHidden: Bool
  public var importBatchId: String

  public init(
    id: String,
    orderId: String,
    lineNumber: Int? = nil,
    purchasedDate: String,
    rawDate: String = "",
    amountCents: Int64,
    title: String,
    quantity: Int? = nil,
    place: String? = nil,
    isSummary: Bool = false,
    isHidden: Bool = false,
    importBatchId: String
  ) {
    self.id = id
    self.orderId = orderId
    self.lineNumber = lineNumber
    self.purchasedDate = purchasedDate
    self.rawDate = rawDate
    self.amountCents = amountCents
    self.title = title
    self.quantity = quantity
    self.place = place
    self.isSummary = isSummary
    self.isHidden = isHidden
    self.importBatchId = importBatchId
  }

  public var year: String {
    String(purchasedDate.prefix(4))
  }

  public var yearMonth: String {
    String(purchasedDate.prefix(7))
  }

  public var shortTitle: String {
    AmazonHistoryEngine.shortTitle(title)
  }

  public var placeLabel: String {
    guard let place, !place.isEmpty else {
      return isSummary ? "Order Summary" : "Unspecified"
    }
    return AmazonHistoryEngine.shortPlaceLabel(place)
  }

  public var sortablePlace: String {
    place ?? ""
  }
}

public struct AmazonImportBatch: Identifiable, Codable, Equatable, Sendable {
  public var id: String
  public var sourceFilename: String
  public var fileSha256: String
  public var importedAt: String
  public var totalRows: Int
  public var insertedCount: Int
  public var duplicateCount: Int
  public var collapsedSummaryCount: Int
  public var zeroAmountCount: Int
  public var skippedCount: Int

  public init(
    id: String = UUID().uuidString,
    sourceFilename: String,
    fileSha256: String,
    importedAt: String = DateHelpers.isoTimestampNow(),
    totalRows: Int,
    insertedCount: Int,
    duplicateCount: Int,
    collapsedSummaryCount: Int,
    zeroAmountCount: Int,
    skippedCount: Int
  ) {
    self.id = id
    self.sourceFilename = sourceFilename
    self.fileSha256 = fileSha256
    self.importedAt = importedAt
    self.totalRows = totalRows
    self.insertedCount = insertedCount
    self.duplicateCount = duplicateCount
    self.collapsedSummaryCount = collapsedSummaryCount
    self.zeroAmountCount = zeroAmountCount
    self.skippedCount = skippedCount
  }
}

public struct AmazonImportPreview: Equatable, Sendable {
  public var sourceFilename: String
  public var fileSha256: String
  public var totalRows: Int
  public var uniqueOrderCount: Int
  public var itemizedRowCount: Int
  public var summaryOnlyCount: Int
  public var collapsedSummaryCount: Int
  public var zeroAmountCount: Int
  public var skippedCount: Int
  public var dateRangeStart: String?
  public var dateRangeEnd: String?
  public var estimatedTotalCents: Int64
  public var places: [String]
  public var sampleItems: [AmazonItem]
}

public struct AmazonImportOutcome: Equatable, Sendable {
  public var batch: AmazonImportBatch
  public var alreadyImportedFile: Bool
  public var insertedCount: Int
  public var duplicateCount: Int
  public var collapsedSummaryCount: Int
  public var zeroAmountCount: Int
  public var skippedCount: Int
}

public struct AmazonOrderSummary: Identifiable, Equatable, Sendable {
  public var id: String { orderId }
  public var orderId: String
  public var purchasedDate: String
  public var items: [AmazonItem]
  public var totalCents: Int64
  public var place: String?
  public var isSummaryOnly: Bool

  public var placeLabel: String {
    guard let place, !place.isEmpty else {
      return isSummaryOnly ? "Order Summary" : "Unspecified"
    }
    return AmazonHistoryEngine.shortPlaceLabel(place)
  }

  public var totalUnits: Int {
    items.reduce(0) { partial, item in
      partial + (item.quantity ?? 1)
    }
  }
}

public struct AmazonSpendPoint: Identifiable, Equatable, Sendable {
  public var id: String { period }
  public var period: String
  public var label: String
  public var totalCents: Int64
  public var orderCount: Int
  public var itemCount: Int
}

public struct AmazonPlaceSpend: Identifiable, Equatable, Sendable {
  public var id: String { place.isEmpty ? "__unspecified__" : place }
  public var place: String
  public var displayLabel: String
  public var totalCents: Int64
  public var orderCount: Int
  public var itemCount: Int
  public var share: Double
}

public struct ParsedAmazonHistory: Equatable, Sendable {
  public var items: [AmazonItem]
  public var totalRows: Int
  public var uniqueOrderCount: Int
  public var itemizedRowCount: Int
  public var summaryOnlyCount: Int
  public var collapsedSummaryCount: Int
  public var zeroAmountCount: Int
  public var skippedCount: Int
  public var replacedOrderIds: Set<String>
}

public enum AmazonHistoryEngine {
  private static func normalizeHeader(_ header: String) -> String {
    header
      .lowercased()
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .components(separatedBy: CharacterSet.alphanumerics.inverted)
      .filter { !$0.isEmpty }
      .joined(separator: "_")
  }

  /// Detects Amazon transaction-history exports (`Transaction`, `Amount`, `Date`, `Transaction ID`,
  /// plus at least one Amazon-specific column like `Original Quantity`, `Place`, or `Hidden`).
  public static func isAmazonHistoryCSV(headers: [String]) -> Bool {
    let norm = Set(headers.map(normalizeHeader))
    let required: Set<String> = ["transaction", "amount", "date", "transaction_id"]
    let distinguishing: Set<String> = ["original_quantity", "place", "hidden"]
    return required.isSubset(of: norm) && !distinguishing.isDisjoint(with: norm)
  }

  public static func parseOrderIdAndLine(_ transactionId: String) -> (orderId: String, lineNumber: Int?) {
    let trimmed = transactionId.trimmingCharacters(in: .whitespacesAndNewlines)
    if let range = trimmed.range(of: "-LINE-", options: [.caseInsensitive, .backwards]) {
      let orderPart = String(trimmed[..<range.lowerBound])
      let linePart = String(trimmed[range.upperBound...])
      return (orderPart, Int(linePart))
    }
    return (trimmed, nil)
  }

  public static func parseDate(_ raw: String) -> String? {
    DateHelpers.parseBankDate(raw, preferredFormat: "MMMM d, yyyy h:mm a")
  }

  public static func shortTitle(_ raw: String, maxLength: Int = 74) -> String {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.isEmpty { return "Untitled Item" }

    // Trim long SEO tails after pipes when the prefix is already descriptive
    if let pipeIdx = s.firstIndex(of: "|") {
      let prefix = s[..<pipeIdx].trimmingCharacters(in: .whitespacesAndNewlines)
      if prefix.count >= 18 {
        s = prefix
      }
    }

    // If still long, trim trailing parenthetical or hyphenated spec wall if prefix is clear
    if s.count > maxLength {
      let delimiters = [" - ", ", "]
      for delim in delimiters {
        if let range = s.range(of: delim) {
          let prefix = String(s[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
          if prefix.count >= 24 && prefix.count <= maxLength {
            return prefix
          }
        }
      }
    }

    if s.count <= maxLength {
      return s
    }

    let cutoff = s.index(s.startIndex, offsetBy: maxLength)
    let slice = s[..<cutoff]
    if let lastSpace = slice.lastIndex(of: " "), s.distance(from: s.startIndex, to: lastSpace) > maxLength / 2 {
      return String(slice[..<lastSpace]).trimmingCharacters(in: CharacterSet(charactersIn: " ,;-/")) + "…"
    }
    return String(slice).trimmingCharacters(in: CharacterSet(charactersIn: " ,;-/")) + "…"
  }

  public static func shortPlaceLabel(_ raw: String) -> String {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.isEmpty { return "Unspecified" }
    s = s.replacingOccurrences(of: ", United States", with: "", options: [.caseInsensitive])
    s = s.replacingOccurrences(of: #",\s*USA$"#, with: "", options: [.regularExpression, .caseInsensitive])
    // Shorten ZIP+4 (`29492-8744` -> `29492`) for cleaner table display
    s = s.replacingOccurrences(of: #"\b(\d{5})-\d{4}\b"#, with: "$1", options: .regularExpression)
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public static func parse(
    data: Data,
    batchId: String
  ) throws -> ParsedAmazonHistory {
    let parsed = try CSVParser.parse(data: data)
    guard isAmazonHistoryCSV(headers: parsed.headers) else {
      throw CSVError.invalidColumnMapping("This CSV does not match the Amazon transaction history format.")
    }

    let idxMap: [String: Int] = Dictionary(
      parsed.headers.enumerated().map { (normalizeHeader($0.element), $0.offset) },
      uniquingKeysWith: { first, _ in first }
    )

    guard let titleIdx = idxMap["transaction"],
          let amountIdx = idxMap["amount"],
          let dateIdx = idxMap["date"],
          let idIdx = idxMap["transaction_id"] else {
      throw CSVError.invalidColumnMapping("Missing required Amazon columns (Transaction, Amount, Date, Transaction ID).")
    }
    let qtyIdx = idxMap["original_quantity"]
    let placeIdx = idxMap["place"]
    let hiddenIdx = idxMap["hidden"]

    var rawItems: [AmazonItem] = []
    var skipped = 0

    for row in parsed.rows {
      func cell(_ idx: Int?) -> String {
        guard let idx, idx >= 0, idx < row.count else { return "" }
        return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
      }

      let txId = cell(idIdx)
      let title = cell(titleIdx)
      let rawDate = cell(dateIdx)
      let rawAmount = cell(amountIdx)

      guard !txId.isEmpty,
            !title.isEmpty,
            let purchasedDate = parseDate(rawDate),
            let amountCents = MoneyFormatter.parseCents(rawAmount) else {
        skipped += 1
        continue
      }

      let rawQty = cell(qtyIdx)
      let rawPlace = cell(placeIdx)
      let rawHidden = cell(hiddenIdx).lowercased()

      let isSummary = rawQty.isEmpty && rawPlace.isEmpty
      let qty = rawQty.isEmpty ? nil : Int(rawQty)
      let place = rawPlace.isEmpty ? nil : rawPlace
      let isHidden = rawHidden == "yes" || rawHidden == "true" || rawHidden == "1"
      let (orderId, lineNum) = parseOrderIdAndLine(txId)

      rawItems.append(AmazonItem(
        id: txId,
        orderId: orderId,
        lineNumber: lineNum,
        purchasedDate: purchasedDate,
        rawDate: rawDate,
        amountCents: amountCents,
        title: title,
        quantity: qty,
        place: place,
        isSummary: isSummary,
        isHidden: isHidden,
        importBatchId: batchId
      ))
    }

    // Deduplicate rows that share the exact same transaction ID (preferring itemized over summary).
    var byId: [String: AmazonItem] = [:]
    for item in rawItems {
      if let existing = byId[item.id] {
        if existing.isSummary && !item.isSummary {
          byId[item.id] = item
        }
      } else {
        byId[item.id] = item
      }
    }

    // Collapse order-level summary rows whenever itemized lines exist for the same order ID.
    let grouped = Dictionary(grouping: byId.values) { $0.orderId }
    var kept: [AmazonItem] = []
    var collapsedSummaryCount = 0
    var itemizedRowCount = 0
    var summaryOnlyCount = 0
    var replacedOrderIds = Set<String>()

    for (orderId, orderItems) in grouped {
      let itemized = orderItems.filter { !$0.isSummary }
      let summaries = orderItems.filter { $0.isSummary }

      if !itemized.isEmpty {
        kept.append(contentsOf: itemized)
        itemizedRowCount += itemized.count
        if !summaries.isEmpty {
          collapsedSummaryCount += summaries.count
          replacedOrderIds.insert(orderId)
        }
        // Always mark itemized orders so previously imported summary-only rows get cleaned up.
        replacedOrderIds.insert(orderId)
      } else {
        kept.append(contentsOf: summaries)
        summaryOnlyCount += summaries.count
      }
    }

    kept.sort {
      if $0.purchasedDate != $1.purchasedDate { return $0.purchasedDate > $1.purchasedDate }
      if $0.orderId != $1.orderId { return $0.orderId > $1.orderId }
      return ($0.lineNumber ?? 0) < ($1.lineNumber ?? 0)
    }

    let zeroCount = kept.filter { $0.amountCents == 0 }.count

    return ParsedAmazonHistory(
      items: kept,
      totalRows: parsed.rows.count,
      uniqueOrderCount: grouped.count,
      itemizedRowCount: itemizedRowCount,
      summaryOnlyCount: summaryOnlyCount,
      collapsedSummaryCount: collapsedSummaryCount,
      zeroAmountCount: zeroCount,
      skippedCount: skipped,
      replacedOrderIds: replacedOrderIds
    )
  }

  public static func previewCSV(
    data: Data,
    sourceFilename: String
  ) throws -> AmazonImportPreview {
    let sha = CSVParser.sha256Hex(of: data)
    let parsed = try parse(data: data, batchId: "preview")
    let dates = parsed.items.map(\.purchasedDate).sorted()
    let places = availablePlaces(from: parsed.items)
    let totalCents = parsed.items.reduce(Int64(0)) { $0 + $1.amountCents }

    return AmazonImportPreview(
      sourceFilename: sourceFilename,
      fileSha256: sha,
      totalRows: parsed.totalRows,
      uniqueOrderCount: parsed.uniqueOrderCount,
      itemizedRowCount: parsed.itemizedRowCount,
      summaryOnlyCount: parsed.summaryOnlyCount,
      collapsedSummaryCount: parsed.collapsedSummaryCount,
      zeroAmountCount: parsed.zeroAmountCount,
      skippedCount: parsed.skippedCount,
      dateRangeStart: dates.first,
      dateRangeEnd: dates.last,
      estimatedTotalCents: totalCents,
      places: places,
      sampleItems: Array(parsed.items.prefix(6))
    )
  }

  public static func importCSV(
    data: Data,
    sourceFilename: String,
    store: SQLiteStore
  ) throws -> AmazonImportOutcome {
    let sha = CSVParser.sha256Hex(of: data)
    if let existing = try store.hasImportedAmazonBatch(fileSha256: sha) {
      return AmazonImportOutcome(
        batch: existing,
        alreadyImportedFile: true,
        insertedCount: 0,
        duplicateCount: existing.totalRows,
        collapsedSummaryCount: existing.collapsedSummaryCount,
        zeroAmountCount: existing.zeroAmountCount,
        skippedCount: existing.skippedCount
      )
    }

    let batchId = UUID().uuidString
    let parsed = try parse(data: data, batchId: batchId)
    let result = try store.commitAmazonImport(
      batch: AmazonImportBatch(
        id: batchId,
        sourceFilename: sourceFilename,
        fileSha256: sha,
        totalRows: parsed.totalRows,
        insertedCount: 0,
        duplicateCount: 0,
        collapsedSummaryCount: parsed.collapsedSummaryCount,
        zeroAmountCount: parsed.zeroAmountCount,
        skippedCount: parsed.skippedCount
      ),
      items: parsed.items,
      itemizedOrderIds: parsed.replacedOrderIds
    )

    return AmazonImportOutcome(
      batch: result.batch,
      alreadyImportedFile: false,
      insertedCount: result.batch.insertedCount,
      duplicateCount: result.batch.duplicateCount,
      collapsedSummaryCount: result.batch.collapsedSummaryCount,
      zeroAmountCount: result.batch.zeroAmountCount,
      skippedCount: result.batch.skippedCount
    )
  }

  // MARK: - Analytics & Grouping

  public static func orders(from items: [AmazonItem]) -> [AmazonOrderSummary] {
    let grouped = Dictionary(grouping: items) { $0.orderId }
    return grouped.map { orderId, group in
      let sorted = group.sorted { ($0.lineNumber ?? 0) < ($1.lineNumber ?? 0) }
      let first = sorted[0]
      return AmazonOrderSummary(
        orderId: orderId,
        purchasedDate: sorted.map(\.purchasedDate).max() ?? first.purchasedDate,
        items: sorted,
        totalCents: sorted.reduce(0) { $0 + $1.amountCents },
        place: sorted.compactMap(\.place).first,
        isSummaryOnly: sorted.allSatisfy(\.isSummary)
      )
    }
    .sorted {
      if $0.purchasedDate != $1.purchasedDate { return $0.purchasedDate > $1.purchasedDate }
      return $0.orderId > $1.orderId
    }
  }

  public static func spendByYear(from items: [AmazonItem]) -> [AmazonSpendPoint] {
    let grouped = Dictionary(grouping: items) { $0.year }
    return grouped.keys.sorted().map { year in
      let list = grouped[year] ?? []
      let orderIds = Set(list.filter { $0.amountCents != 0 }.map(\.orderId))
      return AmazonSpendPoint(
        period: year,
        label: year,
        totalCents: list.reduce(0) { $0 + $1.amountCents },
        orderCount: orderIds.count,
        itemCount: list.count
      )
    }
  }

  public static func spendByMonth(from items: [AmazonItem]) -> [AmazonSpendPoint] {
    let grouped = Dictionary(grouping: items) { $0.yearMonth }
    return grouped.keys.sorted().map { ym in
      let list = grouped[ym] ?? []
      let orderIds = Set(list.filter { $0.amountCents != 0 }.map(\.orderId))
      return AmazonSpendPoint(
        period: ym,
        label: DateHelpers.monthLabel(ym),
        totalCents: list.reduce(0) { $0 + $1.amountCents },
        orderCount: orderIds.count,
        itemCount: list.count
      )
    }
  }

  public static func spendByPlace(from items: [AmazonItem]) -> [AmazonPlaceSpend] {
    let grouped = Dictionary(grouping: items) { $0.place ?? "" }
    let grandTotal = items.reduce(Int64(0)) { $0 + max(0, $1.amountCents) }

    return grouped.map { place, list in
      let total = list.reduce(Int64(0)) { $0 + $1.amountCents }
      let orders = Set(list.filter { $0.amountCents != 0 }.map(\.orderId))
      let display = place.isEmpty
        ? (list.allSatisfy(\.isSummary) ? "Order Summary" : "Unspecified")
        : shortPlaceLabel(place)
      let share = grandTotal > 0 ? Double(max(0, total)) / Double(grandTotal) : 0
      return AmazonPlaceSpend(
        place: place,
        displayLabel: display,
        totalCents: total,
        orderCount: orders.count,
        itemCount: list.count,
        share: share
      )
    }
    .sorted { $0.totalCents > $1.totalCents }
  }

  public static func availableYears(from items: [AmazonItem]) -> [String] {
    Array(Set(items.map(\.year))).sorted(by: >)
  }

  public static func availablePlaces(from items: [AmazonItem]) -> [String] {
    Array(Set(items.compactMap(\.place).filter { !$0.isEmpty })).sorted()
  }
}
