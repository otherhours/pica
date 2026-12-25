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

public enum AmazonCSVFormat: String, Equatable, Sendable {
  case transactionHistory
  case orderHistory
}

public enum AmazonHistoryEngine {
  private static let unavailableSentinels: Set<String> = [
    "not available",
    "not applicable",
    "n/a",
    "na",
  ]

  private static let usStateAbbreviations: [String: String] = [
    "alabama": "AL", "alaska": "AK", "arizona": "AZ", "arkansas": "AR",
    "california": "CA", "colorado": "CO", "connecticut": "CT", "delaware": "DE",
    "district of columbia": "DC", "florida": "FL", "georgia": "GA", "hawaii": "HI",
    "idaho": "ID", "illinois": "IL", "indiana": "IN", "iowa": "IA",
    "kansas": "KS", "kentucky": "KY", "louisiana": "LA", "maine": "ME",
    "maryland": "MD", "massachusetts": "MA", "michigan": "MI", "minnesota": "MN",
    "mississippi": "MS", "missouri": "MO", "montana": "MT", "nebraska": "NE",
    "nevada": "NV", "new hampshire": "NH", "new jersey": "NJ", "new mexico": "NM",
    "new york": "NY", "north carolina": "NC", "north dakota": "ND", "ohio": "OH",
    "oklahoma": "OK", "oregon": "OR", "pennsylvania": "PA", "rhode island": "RI",
    "south carolina": "SC", "south dakota": "SD", "tennessee": "TN", "texas": "TX",
    "utah": "UT", "vermont": "VT", "virginia": "VA", "washington": "WA",
    "west virginia": "WV", "wisconsin": "WI", "wyoming": "WY",
  ]

  private static func normalizeHeader(_ header: String) -> String {
    header
      .lowercased()
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .components(separatedBy: CharacterSet.alphanumerics.inverted)
      .filter { !$0.isEmpty }
      .joined(separator: "_")
  }

  private static func isUnavailable(_ raw: String) -> Bool {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty || unavailableSentinels.contains(trimmed.lowercased())
  }

  private static func parseAmountCents(_ raw: String) -> Int64? {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    // Amazon Order History exports sometimes wrap negative numbers in single quotes (e.g. `'-120.01'`).
    if s.count >= 2 && s.hasPrefix("'") && s.hasSuffix("'") {
      s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    guard !isUnavailable(s) else { return nil }
    return MoneyFormatter.parseCents(s)
  }

  /// Identifies which supported Amazon CSV export format matches the provided headers.
  public static func detectFormat(headers: [String]) -> AmazonCSVFormat? {
    let norm = Set(headers.map(normalizeHeader))

    let txRequired: Set<String> = ["transaction", "amount", "date", "transaction_id"]
    let txDistinguishing: Set<String> = ["original_quantity", "place", "hidden"]
    if txRequired.isSubset(of: norm) && !txDistinguishing.isDisjoint(with: norm) {
      return .transactionHistory
    }

    let orderRequired: Set<String> = ["order_id", "order_date", "product_name", "total_amount"]
    let orderDistinguishing: Set<String> = ["asin", "shipping_address", "order_status", "shipment_status", "unit_price"]
    if orderRequired.isSubset(of: norm) && !orderDistinguishing.isDisjoint(with: norm) {
      return .orderHistory
    }

    return nil
  }

  /// Detects either legacy Amazon transaction-history exports (`Transaction`, `Amount`, `Date`,
  /// `Transaction ID`) or Amazon Privacy Central `Order History.csv` exports (`Order ID`,
  /// `Order Date`, `Product Name`, `Total Amount`, `ASIN`, ...).
  public static func isAmazonHistoryCSV(headers: [String]) -> Bool {
    detectFormat(headers: headers) != nil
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
    s = s.replacingOccurrences(of: #",?\s+United States$"#, with: "", options: [.regularExpression, .caseInsensitive])
    s = s.replacingOccurrences(of: #",?\s+USA$"#, with: "", options: [.regularExpression, .caseInsensitive])
    // Shorten ZIP+4 (`29492-8744` -> `29492`) for cleaner table display
    s = s.replacingOccurrences(of: #"\b(\d{5})-\d{4}\b"#, with: "$1", options: .regularExpression)
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public static func cityLabel(for rawPlace: String?) -> String {
    guard let rawPlace, !isUnavailable(rawPlace) else {
      return "No address recorded"
    }
    let cleaned = shortPlaceLabel(rawPlace)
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

    // Handle comma-free Amazon Order History addresses (e.g.
    // `Alex Rivera 100 OAKWOOD CT 01000 TRAVELERS REST SC 29690` or
    // `Sam Jordan 200 MAPLE RD SPRINGFIELD SOUTH CAROLINA 29000`).
    var normalized = cleaned
    if let zipRange = normalized.range(of: #"\s+\d{5}$"#, options: .regularExpression) {
      let beforeZip = String(normalized[..<zipRange.lowerBound])
      let lowerBeforeZip = beforeZip.lowercased()
      for (fullName, abbr) in usStateAbbreviations.sorted(by: { $0.key.count > $1.key.count }) {
        if lowerBeforeZip.hasSuffix(" " + fullName) {
          let cut = beforeZip.index(beforeZip.endIndex, offsetBy: -fullName.count)
          normalized = String(beforeZip[..<cut]) + abbr + String(normalized[zipRange])
          break
        }
      }
    }

    if let regex = try? NSRegularExpression(pattern: #"^(.+?)\s+([A-Za-z]{2})\s+\d{5}$"#),
       let match = regex.firstMatch(in: normalized, range: NSRange(normalized.startIndex..., in: normalized)),
       let beforeRange = Range(match.range(at: 1), in: normalized),
       let stateRange = Range(match.range(at: 2), in: normalized) {
      let beforeState = String(normalized[beforeRange]).trimmingCharacters(in: .whitespacesAndNewlines)
      let state = String(normalized[stateRange]).uppercased()

      let cityPatterns = [
        // Unit markers (APT 448, UNIT A, STE 200) take precedence so cities matching street names work cleanly.
        #"\b(?:APT|APARTMENT|UNIT|STE|SUITE|FL|FLOOR|BLDG|BUILDING|RM|ROOM)\s+#?[A-Za-z0-9-]+\s+(.+)$"#,
        // PO Box addresses.
        #"\bP\.?\s*O\.?\s*BOX\s+[A-Za-z0-9-]+\s+(.+)$"#,
        // First street suffix after the street number (skipping an optional stray 5-digit duplicate zip).
        #"\d+\s+.*?\b(?:ST|STREET|RD|ROAD|DR|DRIVE|CT|COURT|AVE|AVENUE|BLVD|BOULEVARD|LN|LANE|PL|PLACE|HWY|HIGHWAY|WAY|PKWY|PARKWAY|CIR|CIRCLE|TRL|TRAIL|LOOP|TER|TERRACE|SQ|SQUARE|CV|COVE|RUN|PASS|PATH|BND|BEND|XING|PT|POINT|ROW|EXT)\b\.?(?:\s+\d{5})?\s+(.+)$"#,
      ]

      for pattern in cityPatterns {
        if let cityRegex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
           let cityMatch = cityRegex.firstMatch(in: beforeState, range: NSRange(beforeState.startIndex..., in: beforeState)),
           let cityRange = Range(cityMatch.range(at: 1), in: beforeState) {
          let rawCity = String(beforeState[cityRange]).trimmingCharacters(in: .whitespacesAndNewlines)
          if !rawCity.isEmpty {
            let formattedCity = (rawCity == rawCity.uppercased() || rawCity == rawCity.lowercased())
              ? rawCity.capitalized
              : rawCity
            return "\(formattedCity), \(state)"
          }
        }
      }
    }

    return cleaned
  }

  public static func parse(
    data: Data,
    batchId: String
  ) throws -> ParsedAmazonHistory {
    let parsed = try CSVParser.parse(data: data)
    guard let format = detectFormat(headers: parsed.headers) else {
      throw CSVError.invalidColumnMapping("This CSV does not match a supported Amazon order or transaction history format.")
    }

    switch format {
    case .transactionHistory:
      return try parseTransactionHistory(parsed: parsed, batchId: batchId)
    case .orderHistory:
      return try parseOrderHistory(parsed: parsed, batchId: batchId)
    }
  }

  private static func parseTransactionHistory(
    parsed: ParsedCSV,
    batchId: String
  ) throws -> ParsedAmazonHistory {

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

  private static func parseOrderHistory(
    parsed: ParsedCSV,
    batchId: String
  ) throws -> ParsedAmazonHistory {
    let idxMap: [String: Int] = Dictionary(
      parsed.headers.enumerated().map { (normalizeHeader($0.element), $0.offset) },
      uniquingKeysWith: { first, _ in first }
    )

    guard let orderIdIdx = idxMap["order_id"],
          let dateIdx = idxMap["order_date"],
          let titleIdx = idxMap["product_name"],
          let amountIdx = idxMap["total_amount"] else {
      throw CSVError.invalidColumnMapping("Missing required Amazon Order History columns (Order ID, Order Date, Product Name, Total Amount).")
    }

    let asinIdx = idxMap["asin"]
    let qtyIdx = idxMap["original_quantity"]
    let placeIdx = idxMap["shipping_address"]
    let orderStatusIdx = idxMap["order_status"]
    let shipmentStatusIdx = idxMap["shipment_status"]
    let shipDateIdx = idxMap["ship_date"]

    struct DraftLine {
      let orderId: String
      let baseKey: String
      let purchasedDate: String
      let rawDate: String
      let amountCents: Int64
      let title: String
      let quantity: Int?
      let place: String?
      let shipDateSort: String
    }

    var drafts: [DraftLine] = []
    var skipped = 0

    for row in parsed.rows {
      func cell(_ idx: Int?) -> String {
        guard let idx, idx >= 0, idx < row.count else { return "" }
        return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
      }

      let orderId = cell(orderIdIdx)
      let rawDate = cell(dateIdx)
      let title = cell(titleIdx)
      let rawAmount = cell(amountIdx)
      let orderStatus = cell(orderStatusIdx).lowercased()
      let shipmentStatus = cell(shipmentStatusIdx).lowercased()

      // Skip cancelled orders (some historical cancelled rows still carry a non-zero Total Amount).
      if orderStatus == "cancelled" || orderStatus == "canceled" {
        skipped += 1
        continue
      }

      guard !isUnavailable(orderId),
            !isUnavailable(title),
            let purchasedDate = parseDate(rawDate),
            let amountCents = parseAmountCents(rawAmount) else {
        skipped += 1
        continue
      }

      let rawQty = cell(qtyIdx)
      let qty: Int? = isUnavailable(rawQty) ? nil : Int(rawQty)

      // Skip unshipped zero-quantity, zero-total item lines inside closed orders.
      if qty == 0 && amountCents == 0 && (shipmentStatus.isEmpty || isUnavailable(shipmentStatus)) {
        skipped += 1
        continue
      }

      let rawPlace = cell(placeIdx)
      let place: String? = isUnavailable(rawPlace) ? nil : rawPlace
      let rawAsin = cell(asinIdx)
      let baseKey: String
      if !isUnavailable(rawAsin) {
        baseKey = rawAsin.uppercased()
      } else {
        let slug = title
          .uppercased()
          .components(separatedBy: CharacterSet.alphanumerics.inverted)
          .filter { !$0.isEmpty }
          .joined()
        baseKey = String(slug.prefix(16)).isEmpty ? "ITEM" : String(slug.prefix(16))
      }

      drafts.append(DraftLine(
        orderId: orderId,
        baseKey: baseKey,
        purchasedDate: purchasedDate,
        rawDate: rawDate,
        amountCents: amountCents,
        title: title,
        quantity: qty,
        place: place,
        shipDateSort: cell(shipDateIdx)
      ))
    }

    // Group by order ID so line numbers and duplicate-(Order ID, ASIN) suffixes are deterministic.
    let byOrder = Dictionary(grouping: drafts) { $0.orderId }
    var kept: [AmazonItem] = []
    var replacedOrderIds = Set<String>()

    for (orderId, lines) in byOrder {
      replacedOrderIds.insert(orderId)
      let ordered = lines.sorted {
        if $0.baseKey != $1.baseKey { return $0.baseKey < $1.baseKey }
        if $0.shipDateSort != $1.shipDateSort { return $0.shipDateSort < $1.shipDateSort }
        if $0.amountCents != $1.amountCents { return $0.amountCents < $1.amountCents }
        return $0.title < $1.title
      }

      var keyOccurrences: [String: Int] = [:]
      for (index, line) in ordered.enumerated() {
        let occurrence = (keyOccurrences[line.baseKey] ?? 0) + 1
        keyOccurrences[line.baseKey] = occurrence
        let itemId = occurrence == 1
          ? "\(orderId)-\(line.baseKey)"
          : "\(orderId)-\(line.baseKey)-\(occurrence)"

        kept.append(AmazonItem(
          id: itemId,
          orderId: orderId,
          lineNumber: index + 1,
          purchasedDate: line.purchasedDate,
          rawDate: line.rawDate,
          amountCents: line.amountCents,
          title: line.title,
          quantity: line.quantity,
          place: line.place,
          isSummary: false,
          isHidden: false,
          importBatchId: batchId
        ))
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
      uniqueOrderCount: byOrder.count,
      itemizedRowCount: kept.count,
      summaryOnlyCount: 0,
      collapsedSummaryCount: 0,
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
