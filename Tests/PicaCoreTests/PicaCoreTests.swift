import AppKit
import CryptoKit
import Foundation
import SQLite3
import XCTest
@testable import PicaCore

final class PicaCoreTests: XCTestCase {
  private func fixtureData(_ name: String) throws -> Data {
    let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "csv", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
  }

  func testMoneyParsingExactCents() {
    XCTAssertEqual(MoneyFormatter.parseCents("$1,234.56"), 123_456)
    XCTAssertEqual(MoneyFormatter.parseCents("-$42.10"), -4_210)
    XCTAssertEqual(MoneyFormatter.parseCents("($42.10)"), -4_210)
    XCTAssertEqual(MoneyFormatter.parseCents("\u{2212}19.99"), -1_999)
    XCTAssertEqual(MoneyFormatter.parseCents("45.00-"), -4_500)
    XCTAssertEqual(MoneyFormatter.parseCents("+100"), 10_000)
    XCTAssertEqual(MoneyFormatter.parseCents("12,50"), 1_250)
    XCTAssertNil(MoneyFormatter.parseCents(""))
  }

  func testCSVParserHandlesBOMQuotedCommasEscapesAndSkipRows() throws {
    let raw = "\u{FEFF}Preamble line\r\nDate,Description,Amount\r\n2026-12-01,\"ACME, \"\"INC\"\"\",12.34\r\n"
    let parsed = try CSVParser.parse(data: Data(raw.utf8), skipRows: 1)
    XCTAssertEqual(parsed.headers, ["Date", "Description", "Amount"])
    XCTAssertEqual(parsed.rows.count, 1)
    XCTAssertEqual(parsed.rows[0][1], "ACME, \"INC\"")
    XCTAssertEqual(parsed.rows[0][2], "12.34")
  }

  func testSameDayIdenticalChargesKeptAndOverlapDeduped() throws {
    let store = try SQLiteStore(url: nil)
    let checking = Account(name: "Checking", kind: .checking, signConvention: .positiveIsInflow)
    try store.upsertAccount(checking)

    let data = try fixtureData("checking")
    let profile = BankProfile(
      name: "Checking Profile",
      headerFingerprint: CSVParser.fingerprint(headers: ["Date", "Description", "Amount"]),
      dateColumn: "Date",
      dateFormat: "MM/dd/yyyy",
      descriptionColumn: "Description",
      amountColumn: "Amount",
      signConvention: .positiveIsInflow
    )

    let first = try LedgerEngine.importCSV(
      data: data,
      sourceFilename: "checking-dec.csv",
      account: checking,
      profile: profile,
      store: store
    )
    XCTAssertFalse(first.alreadyImportedFile)
    XCTAssertEqual(first.insertedCount, 5)

    // Both $5.00 coffees on 2026-12-03 must survive!
    let allTx = try store.fetchTransactions()
    let coffees = allTx.filter { $0.postedDate == "2026-12-03" && $0.amountCents == -500 }
    XCTAssertEqual(coffees.count, 2)

    // Exact same file re-import is blocked by SHA-256 guard
    let exactReplay = try LedgerEngine.importCSV(
      data: data,
      sourceFilename: "checking-dec.csv",
      account: checking,
      profile: profile,
      store: store
    )
    XCTAssertTrue(exactReplay.alreadyImportedFile)
    XCTAssertEqual(exactReplay.insertedCount, 0)

    // Overlapping export with a different SHA-256 (adds 1 new row, keeps the 2 coffees)
    let overlapCSV = """
    Date,Description,Amount
    12/03/2026,CORNER COFFEE,-5.00
    12/03/2026,CORNER COFFEE,-5.00
    12/20/2026,NEW BAKERY,-8.75
    """
    let overlap = try LedgerEngine.importCSV(
      data: Data(overlapCSV.utf8),
      sourceFilename: "checking-overlap.csv",
      account: checking,
      profile: profile,
      store: store
    )
    XCTAssertEqual(overlap.insertedCount, 1)
    XCTAssertEqual(overlap.duplicateCount, 2)
    XCTAssertEqual(try store.fetchTransactions().count, 6)

    // Undo the second batch cleanly removes only its row
    try store.deleteImportBatch(id: overlap.batch.id)
    XCTAssertEqual(try store.fetchTransactions().count, 5)
  }

  func testInvertedCreditCardAndSplitDebitCreditImport() throws {
    let store = try SQLiteStore(url: nil)
    let checking = Account(name: "Checking", kind: .checking)
    let card = Account(name: "Card", kind: .credit, signConvention: .positiveIsOutflow)
    try store.upsertAccount(checking)
    try store.upsertAccount(card)

    let cardData = try fixtureData("credit_inverted")
    let cardProfile = BankProfile(
      name: "Card",
      headerFingerprint: CSVParser.fingerprint(headers: ["Transaction Date", "Description", "Category", "Amount"]),
      dateColumn: "Transaction Date",
      dateFormat: "yyyy-MM-dd",
      descriptionColumn: "Description",
      amountColumn: "Amount",
      signConvention: .positiveIsOutflow
    )
    let cardOutcome = try LedgerEngine.importCSV(
      data: cardData,
      sourceFilename: "card.csv",
      account: card,
      profile: cardProfile,
      store: store
    )
    XCTAssertEqual(cardOutcome.insertedCount, 4)
    let groceries = try store.fetchTransactions().first { $0.rawDescription.contains("TRADER JOE") }
    XCTAssertEqual(groceries?.amountCents, -8_240)

    let payment = try store.fetchTransactions().first { $0.rawDescription.contains("AUTOMATIC PAYMENT") }
    XCTAssertEqual(payment?.amountCents, 12_050)
    XCTAssertEqual(payment?.kind, .income)

    let splitData = try fixtureData("split_debit_credit")
    let splitProfile = BankProfile(
      name: "Split",
      headerFingerprint: CSVParser.fingerprint(headers: ["Posted Date", "Merchant", "Debit", "Credit"]),
      dateColumn: "Posted Date",
      dateFormat: "MM/dd/yyyy",
      descriptionColumn: "Merchant",
      debitColumn: "Debit",
      creditColumn: "Credit",
      signConvention: .positiveIsInflow,
      skipRows: 1
    )
    let splitOutcome = try LedgerEngine.importCSV(
      data: splitData,
      sourceFilename: "split.csv",
      account: checking,
      profile: splitProfile,
      store: store
    )
    XCTAssertEqual(splitOutcome.insertedCount, 3)
    let txByMerchant = Dictionary(uniqueKeysWithValues: try store.fetchTransactions().filter { $0.accountId == checking.id }.map { ($0.rawDescription, $0.amountCents) })
    XCTAssertEqual(txByMerchant["CITY POWER ELECTRIC"], -9_420)
    XCTAssertEqual(txByMerchant["FREELANCE INVOICE"], 65_000)
    XCTAssertEqual(txByMerchant["BOOKSHOP DOWNTOWN"], -2_450)
  }

  func testTransferDetectionAndCashFlowExclusion() throws {
    let store = try SQLiteStore(url: nil)
    let checking = Account(name: "Checking", kind: .checking)
    let card = Account(name: "Card", kind: .credit, signConvention: .positiveIsOutflow)
    try store.upsertAccount(checking)
    try store.upsertAccount(card)

    let checkingProfile = BankProfile(
      name: "Chk",
      headerFingerprint: CSVParser.fingerprint(headers: ["Date", "Description", "Amount"]),
      dateColumn: "Date",
      dateFormat: "MM/dd/yyyy",
      descriptionColumn: "Description",
      amountColumn: "Amount",
      signConvention: .positiveIsInflow
    )
    let cardProfile = BankProfile(
      name: "Crd",
      headerFingerprint: CSVParser.fingerprint(headers: ["Transaction Date", "Description", "Category", "Amount"]),
      dateColumn: "Transaction Date",
      dateFormat: "yyyy-MM-dd",
      descriptionColumn: "Description",
      amountColumn: "Amount",
      signConvention: .positiveIsOutflow
    )

    _ = try LedgerEngine.importCSV(data: try fixtureData("checking"), sourceFilename: "checking.csv", account: checking, profile: checkingProfile, store: store)
    _ = try LedgerEngine.importCSV(data: try fixtureData("credit_inverted"), sourceFilename: "credit.csv", account: card, profile: cardProfile, store: store)

    let candidates = LedgerEngine.detectTransferCandidates(transactions: try store.fetchTransactions())
    XCTAssertEqual(candidates.count, 1)
    let match = candidates[0]
    XCTAssertEqual(match.daysApart, 1)
    XCTAssertEqual(match.outflowTx.amountCents, -12_050)
    XCTAssertEqual(match.inflowTx.amountCents, 12_050)

    let beforeLink = LedgerEngine.monthlyCashFlow(transactions: try store.fetchTransactions())
    XCTAssertEqual(beforeLink.first?.incomeCents, 350_000 + 12_050 + 1_525)

    try store.linkTransferPair(outflowId: match.outflowTx.id, inflowId: match.inflowTx.id)
    let afterLink = LedgerEngine.monthlyCashFlow(transactions: try store.fetchTransactions())
    XCTAssertEqual(afterLink.first?.incomeCents, 350_000 + 1_525)
  }

  func testRulePrecedenceAndRegexAndSignFilter() {
    let tx = Transaction(
      accountId: "acc-1",
      importBatchId: "b-1",
      postedDate: "2026-12-01",
      amountCents: -1_499,
      rawDescription: "AMZN MKTP US*12AB",
      cleanMerchant: "AMZN MKTP US",
      kind: .expense,
      dedupeKey: "k1"
    )
    let rules: [Rule] = [
      Rule(priority: 10, matchType: .contains, pattern: "AMZN", amountSignFilter: .inflow, setMerchant: "Amazon Refund", setKind: .refund),
      Rule(priority: 20, matchType: .regex, pattern: "^AMZN\\s+MKTP", setMerchant: "Amazon", setKind: .expense),
      Rule(priority: 30, matchType: .contains, pattern: "AMZN", setMerchant: "Ignored Lower Priority", setKind: .ignored),
    ]
    let applied = LedgerEngine.applyRules(to: tx, rules: rules)
    XCTAssertEqual(applied.cleanMerchant, "Amazon")
    XCTAssertEqual(applied.kind, .expense)
  }

  func testRecurringDetectionFindsMonthlySubscriptions() throws {
    let store = try SQLiteStore(url: nil)
    try SampleData.loadInto(store: store)
    let recurring = LedgerEngine.detectRecurringSeries(transactions: try store.fetchTransactions())
    let names = Set(recurring.map { $0.merchant })
    XCTAssertTrue(names.contains("Spotify"))
    XCTAssertTrue(names.contains("Oakwood Apartments"))
    XCTAssertTrue(names.contains("FiberNet Internet"))
    XCTAssertFalse(names.contains("Harbor Bookshop"))
  }

  func testAmazonDateParsingAndHeaderDetection() {
    XCTAssertEqual(DateHelpers.parseBankDate("December 13, 2016 12:32 PM (EST)", preferredFormat: nil), "2016-12-13")
    XCTAssertEqual(DateHelpers.parseBankDate("July 18, 2011 3:57 PM (EDT)", preferredFormat: nil), "2011-07-18")
    XCTAssertEqual(
      DateHelpers.detectDateFormat(from: ["December 13, 2016 12:32 PM (EST)", "July 18, 2011 3:57 PM (EDT)"]),
      "MMMM d, yyyy h:mm a"
    )

    XCTAssertTrue(AmazonHistoryEngine.isAmazonHistoryCSV(headers: [
      "Transaction", "Amount", "Created", "Date", "Hidden", "Original Quantity", "Place", "Transaction ID",
    ]))
    XCTAssertFalse(AmazonHistoryEngine.isAmazonHistoryCSV(headers: ["Date", "Description", "Amount"]))
  }

  func testAmazonImportCollapsesOverlappingSummariesAndIsolatesFromLedger() throws {
    let store = try SQLiteStore(url: nil)
    let csv = """
    Transaction,Amount,Created,Date,Hidden,Original Quantity,Place,Transaction ID
    "Item Summary A, Item Summary B",$125.86,"February 6, 2026 12:18 AM","February 4, 2026 3:37 AM (EST)",No,,,112-5580398-7447437-LINE-01
    "Item A",$75.86,"February 18, 2026 8:35 PM","February 4, 2026 2:01 AM (EST)",No,1,"123 Main St, Greenville, SC 29601-1808, United States",112-5580398-7447437-LINE-02
    "Item B",$50.00,"February 18, 2026 8:35 PM","February 4, 2026 2:01 AM (EST)",No,2,"123 Main St, Greenville, SC 29601-1808, United States",112-5580398-7447437-LINE-03
    "Solo Robot Vacuum","$1,239.14","February 16, 2026 2:03 PM","February 8, 2026 3:16 PM (EST)",No,,,112-2848695-8876247-LINE-01
    "Free Promo Item",$0.00,"February 18, 2026 8:35 PM","February 7, 2026 5:27 PM (EST)",No,0,"456 Oak Ave, Elloree, SC 29047, United States",112-4527102-3701060-LINE-01
    """
    let data = Data(csv.utf8)

    let preview = try AmazonHistoryEngine.previewCSV(data: data, sourceFilename: "amazon.csv")
    XCTAssertEqual(preview.totalRows, 5)
    XCTAssertEqual(preview.uniqueOrderCount, 3)
    XCTAssertEqual(preview.itemizedRowCount, 3)
    XCTAssertEqual(preview.summaryOnlyCount, 1)
    XCTAssertEqual(preview.collapsedSummaryCount, 1)
    XCTAssertEqual(preview.zeroAmountCount, 1)
    XCTAssertEqual(preview.estimatedTotalCents, 136_500) // $125.86 + $1,239.14 (no double-count)

    let outcome = try AmazonHistoryEngine.importCSV(data: data, sourceFilename: "amazon.csv", store: store)
    XCTAssertFalse(outcome.alreadyImportedFile)
    XCTAssertEqual(outcome.insertedCount, 4)
    XCTAssertEqual(outcome.collapsedSummaryCount, 1)

    // Bank ledger stays completely untouched (zero double-counting!)
    XCTAssertTrue(try store.fetchTransactions().isEmpty)
    XCTAssertTrue(try store.fetchAccounts().isEmpty)

    // Re-importing the exact file hits the SHA-256 guard
    let replay = try AmazonHistoryEngine.importCSV(data: data, sourceFilename: "amazon.csv", store: store)
    XCTAssertTrue(replay.alreadyImportedFile)
    XCTAssertEqual(replay.insertedCount, 0)

    // Later export with itemized lines replaces the earlier summary-only order
    let backfillCSV = """
    Transaction,Amount,Created,Date,Hidden,Original Quantity,Place,Transaction ID
    "Solo Robot Vacuum (Itemized)","$1,239.14","February 20, 2026 1:00 PM","February 8, 2026 3:16 PM (EST)",No,1,"Greenville, SC, United States",112-2848695-8876247-LINE-01
    """
    let backfill = try AmazonHistoryEngine.importCSV(
      data: Data(backfillCSV.utf8),
      sourceFilename: "amazon-backfill.csv",
      store: store
    )
    XCTAssertEqual(backfill.insertedCount, 1)
    XCTAssertEqual(backfill.collapsedSummaryCount, 1)

    let vacuum = try store.fetchAmazonItems().filter { $0.orderId == "112-2848695-8876247" }
    XCTAssertEqual(vacuum.count, 1)
    XCTAssertFalse(vacuum[0].isSummary)
    XCTAssertEqual(vacuum[0].title, "Solo Robot Vacuum (Itemized)")

    // Analytics check
    let allItems = try store.fetchAmazonItems()
    let orders = AmazonHistoryEngine.orders(from: allItems)
    XCTAssertEqual(orders.count, 3)
    let byYear = AmazonHistoryEngine.spendByYear(from: allItems)
    XCTAssertEqual(byYear.first?.period, "2026")
    XCTAssertEqual(byYear.first?.totalCents, 136_500)

    // Wipe cleans Amazon tables too
    try store.wipeAllData()
    XCTAssertTrue(try store.fetchAmazonItems().isEmpty)
    XCTAssertTrue(try store.fetchAmazonImportBatches().isEmpty)
  }

  func testAmazonShortLabels() {
    XCTAssertEqual(
      AmazonHistoryEngine.shortPlaceLabel("305 Shoremont Dr, Charleston, SC 29492-8744, United States"),
      "305 Shoremont Dr, Charleston, SC 29492"
    )
    XCTAssertEqual(
      AmazonHistoryEngine.shortPlaceLabel("Alex Rivera 100 SHOREMONT DR UNIT A CHARLESTON SC 29492-8745 United States"),
      "Alex Rivera 100 SHOREMONT DR UNIT A CHARLESTON SC 29492"
    )
    XCTAssertEqual(
      AmazonHistoryEngine.shortTitle("Purple Harmony Pillow | The Greatest Pillow Ever Invented, Hex Grid, No Pressure Support"),
      "Purple Harmony Pillow"
    )

    // City extraction across legacy comma-separated and new comma-free Order History addresses
    XCTAssertEqual(
      AmazonHistoryEngine.cityLabel(for: "305 Shoremont Dr, Charleston, SC 29492-8744, United States"),
      "Charleston, SC"
    )
    XCTAssertEqual(
      AmazonHistoryEngine.cityLabel(for: "Alex Rivera 200 OAKWOOD CT 02000 TRAVELERS REST SC 29690-1969 United States"),
      "Travelers Rest, SC"
    )
    XCTAssertEqual(
      AmazonHistoryEngine.cityLabel(for: "Sam Jordan 300 MAPLE RD SPRINGFIELD SOUTH CAROLINA 29000-1234 United States"),
      "Springfield, SC"
    )
    XCTAssertEqual(
      AmazonHistoryEngine.cityLabel(for: "A R 400 RIVER VIEW DR APT 448 GREENVILLE SC 29601-1876 United States"),
      "Greenville, SC"
    )
    XCTAssertEqual(
      AmazonHistoryEngine.cityLabel(for: "Pat Lee 500 DULUTH HWY APT 5206 DULUTH GA 30096-3447 United States"),
      "Duluth, GA"
    )
    XCTAssertEqual(
      AmazonHistoryEngine.cityLabel(for: "Jordan Doe 600 Main Street Springfield South Carolina 29000 United States"),
      "Springfield, SC"
    )
    XCTAssertEqual(
      AmazonHistoryEngine.cityLabel(for: "Not Available"),
      "No address recorded"
    )
  }

  func testAmazonOrderHistoryFormatParsingAndBackfill() throws {
    let store = try SQLiteStore(url: nil)
    let orderHistoryHeaders = [
      "ASIN", "Billing Address", "Carrier Name & Tracking Number", "Currency", "Department",
      "Gift Message", "Gift Recipient Contact", "Gift Sender Name", "Item Serial Number",
      "Order Date", "Order ID", "Order Status", "Original Quantity", "Payment Method Type",
      "Product Condition", "Product Name", "Purchase Order Number", "Ship Date",
      "Shipment Item Subtotal", "Shipment Item Subtotal Tax", "Shipment Status",
      "Shipping Address", "Shipping Charge", "Total Amount", "Total Discounts",
      "Unit Price", "Unit Price Tax", "Website",
    ]
    XCTAssertEqual(AmazonHistoryEngine.detectFormat(headers: orderHistoryHeaders), .orderHistory)
    XCTAssertTrue(AmazonHistoryEngine.isAmazonHistoryCSV(headers: orderHistoryHeaders))

    // Seed a legacy summary-only row for an order that will be itemized by the new Order History import.
    let legacySummaryCSV = """
    Transaction,Amount,Created,Date,Hidden,Original Quantity,Place,Transaction ID
    "Legacy Summary",$96.02,"January 15, 2023 12:00 PM","January 14, 2023 3:20 PM (EST)",No,,,114-0000001-0000001-LINE-01
    """
    let legacyOutcome = try AmazonHistoryEngine.importCSV(
      data: Data(legacySummaryCSV.utf8),
      sourceFilename: "legacy.csv",
      store: store
    )
    XCTAssertEqual(legacyOutcome.insertedCount, 1)

    let orderHistoryCSV = """
    ASIN,"Billing Address","Carrier Name & Tracking Number",Currency,Department,"Gift Message","Gift Recipient Contact","Gift Sender Name","Item Serial Number","Order Date","Order ID","Order Status","Original Quantity","Payment Method Type","Product Condition","Product Name","Purchase Order Number","Ship Date","Shipment Item Subtotal","Shipment Item Subtotal Tax","Shipment Status","Shipping Address","Shipping Charge","Total Amount","Total Discounts","Unit Price","Unit Price Tax",Website
    B008L0AI3U,"Alex Rivera 100 Elm St Town SC 29000 United States","AMZN_US(TBA1)",USD,"Health and Beauty","Not Available","Not Available","Not Available","Not Available",2023-01-14T20:20:22Z,114-0000001-0000001,Closed,1,"Visa - 1234",New,"Wax Beads 8.8"" Bag","Not Applicable",2023-01-19T03:01:07Z,91.78,4.24,Shipped,"Alex Rivera 100 SHOREMONT DR UNIT A CHARLESTON SC 29492-8745 United States",0,43.19,0,39.99,3.2,Amazon.com
    B0B193Y337,"Alex Rivera 100 Elm St Town SC 29000 United States","AMZN_US(TBA1)",USD,"Not Available","Not Available","Not Available","Not Available","Not Available",2023-01-14T20:20:22Z,114-0000001-0000001,Closed,1,"Visa - 1234",New,"Coffee Pods Variety Pack","Not Applicable",2023-01-19T03:01:07Z,91.78,4.24,Shipped,"Alex Rivera 100 SHOREMONT DR UNIT A CHARLESTON SC 29492-8745 United States",0,52.83,0,51.79,1.04,Amazon.com
    B06XSH2QTJ,"Alex Rivera 100 Elm St Town SC 29000 United States","AMZN_US(TBA2)",USD,"Health and Beauty","Not Available","Not Available","Not Available","Not Available",2026-07-13T13:06:33.169Z,112-0000002-0000002,Closed,1,"Visa - 1234",New,"Discounted Robot Vacuum","Not Applicable",2026-07-13T23:31:26.363Z,"1,359.15",0,Shipped,"Alex Rivera 200 OAKWOOD CT 02000 TRAVELERS REST SC 29690-1969 United States",0,"1,239.14","'-120.01'","1,359.15",0,Amazon.com
    B00CANCEL1,"Alex Rivera 100 Elm St Town SC 29000 United States","Not Available",USD,Paperback,"Not Available","Not Available","Not Available","Not Available",2016-01-05T16:46:20Z,107-0000003-0000003,Cancelled,0,"Discover - 0000",Used,"Cancelled Book With Amount","Not Applicable","Not Available","Not Available","Not Available","Not Available","Alex Rivera 700 MARKET ST APT A CHARLESTON SC 29401-1752 United States",0,5,0,5,0,Amazon.com
    B00UNSHIP1,"Alex Rivera 100 Elm St Town SC 29000 United States","Not Available",USD,Grocery,"Not Available","Not Available","Not Available","Not Available",2025-05-01T12:00:00Z,112-0000004-0000004,Closed,0,"Visa - 1234",New,"Unshipped Zero Qty Item","Not Applicable","Not Available","Not Available","Not Available","Not Available","Alex Rivera 100 Elm St Town SC 29000 United States",0,0,0,18.59,0,Amazon.com
    B00FREEBIE,"Alex Rivera 100 Elm St Town SC 29000 United States","AMZN_US(TBA3)",USD,"Not Available","Not Available","Not Available","Not Available","Not Available",2025-08-04T12:00:00Z,112-0000005-0000005,Closed,1,"Visa - 1234",New,"Kindle Unlimited","Not Applicable",2025-08-04T12:00:00Z,0,0,Shipped,"Not Available",0,0,0,0,0,Amazon.com
    B00SPLIT01,"Alex Rivera 100 Elm St Town SC 29000 United States","USPS(1) and USPS(2)",USD,Grocery,"Not Available","Not Available","Not Available","Not Available",2024-09-14T12:00:00Z,111-0000006-0000006,Closed,2,"Visa - 1234",New,"Split Shipment Chai Latte","Not Applicable","2024-09-15T06:13:31.739Z and 2024-09-14T23:33:18.699Z",29.98,0,"Shipped and Shipped","Alex Rivera 100 Elm St Town SC 29000 United States",0,29.98,0,14.99,0,Amazon.com
    B00DUPASIN,"Alex Rivera 100 Elm St Town SC 29000 United States","AMZN_US(TBA4)",USD,Grocery,"Not Available","Not Available","Not Available","Not Available",2024-10-01T12:00:00Z,111-9999999-1111111,Closed,1,"Visa - 1234",New,"Duplicate ASIN Line","Not Applicable",2024-10-02T00:00:00Z,10,0,Shipped,"Alex Rivera 100 Elm St Town SC 29000 United States",0,10,0,10,0,Amazon.com
    B00DUPASIN,"Alex Rivera 100 Elm St Town SC 29000 United States","AMZN_US(TBA5)",USD,Grocery,"Not Available","Not Available","Not Available","Not Available",2024-10-01T12:00:00Z,111-9999999-1111111,Closed,1,"Visa - 1234",New,"Duplicate ASIN Line","Not Applicable",2024-10-03T00:00:00Z,10,0,Shipped,"Alex Rivera 100 Elm St Town SC 29000 United States",0,10,0,10,0,Amazon.com
    """
    let data = Data(orderHistoryCSV.utf8)
    let preview = try AmazonHistoryEngine.previewCSV(data: data, sourceFilename: "Order History.csv")
    XCTAssertEqual(preview.totalRows, 9)
    XCTAssertEqual(preview.itemizedRowCount, 7)
    XCTAssertEqual(preview.skippedCount, 2) // Cancelled non-zero + closed unshipped zero-qty
    XCTAssertEqual(preview.zeroAmountCount, 1) // Kindle Unlimited (shipped $0.00)
    XCTAssertEqual(preview.uniqueOrderCount, 5)
    XCTAssertEqual(preview.estimatedTotalCents, 138_514) // 43.19 + 52.83 + 1239.14 + 29.98 + 10 + 10
    XCTAssertEqual(preview.dateRangeStart, "2023-01-14")
    XCTAssertEqual(preview.dateRangeEnd, "2026-07-13")

    let outcome = try AmazonHistoryEngine.importCSV(data: data, sourceFilename: "Order History.csv", store: store)
    XCTAssertFalse(outcome.alreadyImportedFile)
    XCTAssertEqual(outcome.insertedCount, 7)
    XCTAssertEqual(outcome.collapsedSummaryCount, 1) // Replaced legacy summary row for 114-0000001-0000001
    XCTAssertEqual(outcome.skippedCount, 2)

    let allItems = try store.fetchAmazonItems()
    XCTAssertEqual(allItems.count, 7)
    let legacyOrderItems = allItems.filter { $0.orderId == "114-0000001-0000001" }
    XCTAssertEqual(legacyOrderItems.count, 2)
    XCTAssertTrue(legacyOrderItems.allSatisfy { !$0.isSummary })
    XCTAssertTrue(legacyOrderItems.contains { $0.title == "Wax Beads 8.8\" Bag" })

    let freebie = allItems.first { $0.orderId == "112-0000005-0000005" }
    XCTAssertNil(freebie?.place)

    let dupItems = allItems.filter { $0.orderId == "111-9999999-1111111" }
    XCTAssertEqual(Set(dupItems.map(\.id)), ["111-9999999-1111111-B00DUPASIN", "111-9999999-1111111-B00DUPASIN-2"])

    // Re-import hits SHA-256 guard
    let replay = try AmazonHistoryEngine.importCSV(data: data, sourceFilename: "Order History.csv", store: store)
    XCTAssertTrue(replay.alreadyImportedFile)
    XCTAssertEqual(replay.insertedCount, 0)
  }

  func testFidelityBalancesDetectionParsingAndSnapshotForwardFill() throws {
    let csv = """
    ,Balance,Day change
    Total account value,15000.50,120.25
    AVAILABLE TO TRADE,,
    Available to trade (all settled),5000.50,
    HOLDINGS,,
    Cash and credits,5000.50,
    Value of your investments,10000.00,120.25

    "The data and information in this spreadsheet is provided to you solely for your use."
    "Brokerage services are provided by Fidelity Brokerage Services LLC."

    Date downloaded 12/24/2026 11:18 PM ET
    """
    let data = Data(csv.utf8)
    XCTAssertTrue(BalanceSnapshotEngine.isFidelityBalancesCSV(data: data))
    XCTAssertFalse(BalanceSnapshotEngine.isFidelityBalancesCSV(data: Data("Date,Description,Amount\n2026-12-01,Test,10.00".utf8)))

    let preview = try BalanceSnapshotEngine.previewFidelityBalances(
      data: data,
      sourceFilename: "Balances_for_Account_X12345678.csv"
    )
    XCTAssertEqual(preview.accountHint, "X12345678")
    XCTAssertEqual(preview.asOfDate, "2026-12-24")
    XCTAssertEqual(preview.totalBalanceCents, 1_500_050)
    XCTAssertEqual(preview.cashCents, 500_050)
    XCTAssertEqual(preview.investmentCents, 1_000_000)
    XCTAssertEqual(preview.dayChangeCents, 12_025)

    // SQLite upsert + forward-fill test
    let store = try SQLiteStore(url: nil)
    let checking = Account(name: "Checking", kind: .checking)
    let brokerage = Account(name: "Brokerage", kind: .investment)
    let card = Account(name: "Card", kind: .credit, signConvention: .positiveIsOutflow)
    try store.upsertAccount(checking)
    try store.upsertAccount(brokerage)
    try store.upsertAccount(card)

    try store.upsertAccountSnapshot(AccountSnapshot(
      accountId: checking.id, asOfDate: "2026-11-30", balanceCents: 1_000_000, sourceKind: .manual
    ))
    try store.upsertAccountSnapshot(AccountSnapshot(
      accountId: card.id, asOfDate: "2026-11-30", balanceCents: -100_000, sourceKind: .manual
    ))
    try store.upsertAccountSnapshot(AccountSnapshot(
      accountId: brokerage.id, asOfDate: "2026-12-24",
      balanceCents: preview.totalBalanceCents, cashCents: preview.cashCents,
      investmentCents: preview.investmentCents, sourceFilename: preview.sourceFilename,
      sourceKind: .fidelityBalances
    ))
    // Upserting same (account, date, sourceKind) updates in place instead of duplicating
    try store.upsertAccountSnapshot(AccountSnapshot(
      accountId: checking.id, asOfDate: "2026-11-30", balanceCents: 1_050_000, sourceKind: .manual
    ))

    let stored = try store.fetchAccountSnapshots()
    XCTAssertEqual(stored.count, 3)

    let trend = BalanceSnapshotEngine.buildTrendSeries(snapshots: stored, accounts: [checking, brokerage, card])
    XCTAssertEqual(trend.count, 2)
    XCTAssertEqual(trend[0].totalCents, 950_000) // 10,500 - 1,000
    XCTAssertEqual(trend[1].totalCents, 2_450_050) // 10,500 - 1,000 + 15,000.50 (forward-filled!)
    XCTAssertEqual(trend[1].cashCents, 1_550_050) // 10,500 checking + 5,000.50 brokerage cash
    XCTAssertEqual(trend[1].investmentCents, 1_000_000)
    XCTAssertEqual(trend[1].debtCents, -100_000)
  }

  func testSmartCreditCardSignDetectionEvenWithoutCreditKind() {
    let headers = ["Date", "Description", "Amount"]
    let sampleRows: [[String]] = [
      ["2026-12-01", "COFFEE", "5.50"],
      ["2026-12-02", "GROCERY", "62.10"],
      ["2026-12-03", "DINING", "41.00"],
      ["2026-12-04", "FUEL", "48.20"],
      ["2026-12-05", "BOOKSHOP", "24.00"],
      ["2026-12-06", "STREAMING", "14.99"],
      ["2026-12-07", "PAYMENT THANK YOU", "-850.00"],
    ]
    let suggested = CSVParser.suggestProfile(
      headers: headers,
      sampleRows: sampleRows,
      accountKind: .checking,
      suggestedName: "statement-export"
    )
    XCTAssertEqual(suggested.signConvention, .positiveIsOutflow)
  }

  func testTrendSeriesVarianceAndMoneyFlowWorkOutOfTheBox() throws {
    let store = try SQLiteStore(url: nil)
    try SampleData.loadInto(store: store)
    let txs = try store.fetchTransactions()
    let accounts = try store.fetchAccounts()
    let snapshots = try store.fetchAccountSnapshots()

    // Sample data should auto-link checking <-> card payment transfers
    let linkedTransfers = txs.filter { $0.kind == .transfer }
    XCTAssertEqual(linkedTransfers.count, 12) // 6 monthly pairs
    XCTAssertGreaterThanOrEqual(snapshots.count, 18)

    let trends = LedgerEngine.monthlyTrendSeries(transactions: txs, rollingWindow: 3)
    XCTAssertEqual(trends.count, 6)
    XCTAssertNil(trends[0].momNetDeltaCents)
    XCTAssertNotNil(trends[1].momNetDeltaCents)

    let expectedRolling = (trends[3].netCents + trends[4].netCents + trends[5].netCents) / 3
    XCTAssertEqual(abs(trends[5].rollingNetCents - expectedRolling) <= 1, true)

    let variance = try XCTUnwrap(LedgerEngine.monthVariance(
      transactions: txs, yearMonth: "2026-12", accounts: accounts
    ))
    XCTAssertEqual(variance.topDrivers.count, 5)
    XCTAssertNotNil(variance.baselineNetCents)

    let flow = LedgerEngine.moneyFlowSummary(
      transactions: txs, accounts: accounts, yearMonth: nil
    )
    XCTAssertGreaterThan(flow.totalInflowCents, 0)
    XCTAssertGreaterThan(flow.totalOutflowCents, 0)
    XCTAssertGreaterThan(flow.internalTransferVolumeCents, 0)
    XCTAssertEqual(flow.transferFlows.count, 1)
    XCTAssertFalse(flow.outflowBuckets.isEmpty)

    let merchants = LedgerEngine.merchantBreakdown(transactions: txs, yearMonth: nil)
    XCTAssertEqual(merchants.first?.merchant, "Oakwood Apartments")
    XCTAssertGreaterThan(merchants.count, 1)
    let totalShare = merchants.reduce(0.0) { $0 + $1.share }
    XCTAssertEqual(totalShare, 1.0, accuracy: 0.001)
  }

  private func makeSyntheticPDF(lines: [String]) -> Data {
    let data = NSMutableData()
    var pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let consumer = CGDataConsumer(data: data as CFMutableData),
          let ctx = CGContext(consumer: consumer, mediaBox: &pageRect, nil) else {
      XCTFail("Failed to create PDF CGContext")
      return Data()
    }
    ctx.beginPDFPage(nil)
    let graphicsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphicsCtx

    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 12),
      .foregroundColor: NSColor.black,
    ]
    var y: CGFloat = 740
    for line in lines {
      (line as NSString).draw(at: NSPoint(x: 40, y: y), withAttributes: attrs)
      y -= 20
    }

    NSGraphicsContext.restoreGraphicsState()
    ctx.endPDFPage()
    ctx.closePDF()
    return data as Data
  }

  func testPDFStatementParsingCheckingCreditAndBrokerage() throws {
    // 1. Bank checking statement
    let bankPDF = makeSyntheticPDF(lines: [
      "SoFi Checking Account Statement",
      "Statement Period: 11/01/2026 - 11/30/2026",
      "Beginning Balance $12,345.67",
      "Deposits and Other Additions $4,200.00",
      "Withdrawals and Other Subtractions -$1,800.50",
      "Ending Balance $14,745.17",
    ])
    XCTAssertTrue(StatementPDFParser.isPDF(url: URL(fileURLWithPath: "/tmp/sofi.pdf"), data: bankPDF))
    let bankPreview = try StatementPDFParser.parse(data: bankPDF, sourceFilename: "sofi-nov.pdf")
    XCTAssertEqual(bankPreview.detectedInstitution, "SoFi")
    XCTAssertEqual(bankPreview.detectedAccountKind, .checking)
    XCTAssertEqual(bankPreview.statementDate, "2026-11-30")
    XCTAssertTrue(bankPreview.didDetectDate)
    XCTAssertEqual(bankPreview.endingBalanceCents, 1_474_517)
    XCTAssertEqual(bankPreview.beginningBalanceCents, 1_234_567)
    XCTAssertEqual(bankPreview.depositsCents, 420_000)
    XCTAssertEqual(bankPreview.withdrawalsCents, -180_050)

    // 2. Credit card statement (normalizes New Balance to negative debt)
    let cardPDF = makeSyntheticPDF(lines: [
      "Alliant Credit Card Statement",
      "Statement Closing Date: December 18, 2026",
      "Previous Balance $1,200.00",
      "Payments and Credits -$1,200.00",
      "New Balance $845.32",
      "Minimum Payment Due $25.00",
    ])
    let cardPreview = try StatementPDFParser.parse(data: cardPDF, sourceFilename: "alliant-cc.pdf")
    XCTAssertEqual(cardPreview.detectedInstitution, "Alliant")
    XCTAssertEqual(cardPreview.detectedAccountKind, .credit)
    XCTAssertEqual(cardPreview.statementDate, "2026-12-18")
    XCTAssertEqual(cardPreview.endingBalanceCents, -84_532)
    XCTAssertEqual(cardPreview.beginningBalanceCents, -120_000)

    // 3. Brokerage statement
    let brokeragePDF = makeSyntheticPDF(lines: [
      "Fidelity Brokerage Statement",
      "November 1, 2026 - November 30, 2026",
      "Beginning Account Value $21,000.00",
      "Ending Account Value $24,839.73",
    ])
    let brokPreview = try StatementPDFParser.parse(data: brokeragePDF, sourceFilename: "fidelity-nov.pdf")
    XCTAssertEqual(brokPreview.detectedInstitution, "Fidelity")
    XCTAssertEqual(brokPreview.detectedAccountKind, .investment)
    XCTAssertEqual(brokPreview.statementDate, "2026-11-30")
    XCTAssertEqual(brokPreview.endingBalanceCents, 2_483_973)

    // 4. Rejects non-PDF bytes cleanly
    XCTAssertThrowsError(try StatementPDFParser.parse(data: Data("not a pdf".utf8), sourceFilename: "bad.pdf"))
  }

  func testCombinedCheckingAndSavingsPDFSplitsIntoSeparateAccounts() throws {
    // Stacked sections (SoFi / credit union style)
    let stacked = makeSyntheticPDF(lines: [
      "SoFi Monthly Statement",
      "Statement Period: 11/01/2026 - 11/30/2026",
      "SoFi Checking Account Summary",
      "Beginning Balance $4,000.00",
      "Ending Balance $5,125.40",
      "SoFi Savings Account Summary",
      "Beginning Balance $20,000.00",
      "Ending Balance $25,300.00",
      "Total Ending Balance $30,425.40",
    ])
    let stackedPreview = try StatementPDFParser.parse(data: stacked, sourceFilename: "sofi-combined.pdf")
    XCTAssertEqual(stackedPreview.detectedInstitution, "SoFi")
    XCTAssertEqual(stackedPreview.statementDate, "2026-11-30")
    let checkingRow = stackedPreview.candidates.first { $0.suggestedKind == .checking }
    let savingsRow = stackedPreview.candidates.first { $0.suggestedKind == .savings }
    let totalRow = stackedPreview.candidates.first { $0.isAggregateTotal }
    XCTAssertEqual(checkingRow?.amountCents, 512_540)
    XCTAssertEqual(savingsRow?.amountCents, 2_530_000)
    XCTAssertEqual(totalRow?.amountCents, 3_042_540)

    // Inline combined summary table (Alliant style)
    let inline = makeSyntheticPDF(lines: [
      "Alliant Credit Union Statement",
      "Statement Period: 11/01/2026 - 11/30/2026",
      "Account Summary",
      "High-Rate Checking $1,200.00 $2,400.00 $1,950.25",
      "High-Rate Savings $2,100.00 $300.00 $2,400.00",
    ])
    let inlinePreview = try StatementPDFParser.parse(data: inline, sourceFilename: "alliant-combined.pdf")
    XCTAssertEqual(inlinePreview.detectedInstitution, "Alliant")
    XCTAssertEqual(inlinePreview.candidates.first { $0.suggestedKind == .checking }?.amountCents, 195_025)
    XCTAssertEqual(inlinePreview.candidates.first { $0.suggestedKind == .savings }?.amountCents, 240_000)
  }

  func testSoFiConcatenatedMultiPageCurrentBalancePDF() throws {
    let sofiTextPDF = makeSyntheticPDF(lines: [
      "SoFi Monthly Statement Period",
      "Nov 1, 2026 - Nov 30, 2026",
      "Checking Account - 9855",
      "Current Balance  Monthly Interest Paid  Annual Percentage Yield Earned",
      "$9,496.02  $3.94  0.50%",
      "Beginning Balance  Year-to-date Interest Paid",
      "$10,403.77  $41.96",
      "Savings Account - 3966",
      "Current Balance  Monthly Interest Paid  Annual Percentage Yield Earned",
      "$16,823.52  $34.18  3.30%",
      "Beginning Balance  Year-to-date Interest Paid",
      "$11,789.34  $313.29",
    ])
    let preview = try StatementPDFParser.parse(data: sofiTextPDF, sourceFilename: "sofi-statement.pdf")
    XCTAssertEqual(preview.detectedInstitution, "SoFi")
    XCTAssertEqual(preview.statementDate, "2026-11-30")
    XCTAssertEqual(preview.candidates.first { $0.suggestedKind == .checking }?.amountCents, 949_602)
    XCTAssertEqual(preview.candidates.first { $0.suggestedKind == .savings }?.amountCents, 1_682_352)
  }

  func testLegacySchemaWithCategoryColumnsAndRuleJSONRemainCompatible() throws {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }
    let dbURL = tempDir.appendingPathComponent("legacy.sqlite")

    var handle: OpaquePointer?
    XCTAssertEqual(sqlite3_open(dbURL.path, &handle), SQLITE_OK)
    let legacySQL = """
    PRAGMA foreign_keys = ON;
    CREATE TABLE categories (id TEXT PRIMARY KEY, name TEXT NOT NULL, grp TEXT NOT NULL, color_hex TEXT NOT NULL, monthly_budget_cents INTEGER, is_system INTEGER NOT NULL DEFAULT 0);
    INSERT INTO categories VALUES ('cat-groceries', 'Groceries', 'essentials', '#3A7D5C', NULL, 1);
    CREATE TABLE bank_profiles (id TEXT PRIMARY KEY, name TEXT NOT NULL, header_fingerprint TEXT NOT NULL, date_column TEXT NOT NULL, date_format TEXT NOT NULL, description_column TEXT NOT NULL, amount_column TEXT, debit_column TEXT, credit_column TEXT, category_hint_column TEXT, sign_convention TEXT NOT NULL, skip_rows INTEGER NOT NULL DEFAULT 0);
    CREATE TABLE accounts (id TEXT PRIMARY KEY, name TEXT NOT NULL, kind TEXT NOT NULL, institution TEXT NOT NULL, sign_convention TEXT NOT NULL, profile_id TEXT REFERENCES bank_profiles(id) ON DELETE SET NULL, created_at TEXT NOT NULL);
    CREATE TABLE import_batches (id TEXT PRIMARY KEY, account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE, source_filename TEXT NOT NULL, file_sha256 TEXT NOT NULL, imported_at TEXT NOT NULL, row_count INTEGER NOT NULL, duplicate_count INTEGER NOT NULL, skipped_count INTEGER NOT NULL);
    CREATE TABLE transactions (id TEXT PRIMARY KEY, account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE, import_batch_id TEXT NOT NULL REFERENCES import_batches(id) ON DELETE CASCADE, posted_date TEXT NOT NULL, amount_cents INTEGER NOT NULL, raw_description TEXT NOT NULL, clean_merchant TEXT NOT NULL, category_id TEXT REFERENCES categories(id) ON DELETE SET NULL, kind TEXT NOT NULL, transfer_pair_id TEXT, dedupe_key TEXT NOT NULL UNIQUE, notes TEXT, is_reviewed INTEGER NOT NULL DEFAULT 0);
    CREATE TABLE rules (id TEXT PRIMARY KEY, priority INTEGER NOT NULL, match_type TEXT NOT NULL, pattern TEXT NOT NULL, account_filter TEXT, amount_sign_filter TEXT, set_merchant TEXT, set_category_id TEXT REFERENCES categories(id) ON DELETE SET NULL, set_kind TEXT);
    INSERT INTO accounts VALUES ('acc-1', 'Legacy Checking', 'checking', 'Bank', 'positiveIsInflow', NULL, '2026-01-01T00:00:00Z');
    INSERT INTO import_batches VALUES ('b-1', 'acc-1', 'old.csv', 'sha', '2026-01-01T00:00:00Z', 1, 0, 0);
    INSERT INTO transactions VALUES ('tx-1', 'acc-1', 'b-1', '2026-01-02', -4250, 'TRADER JOE', 'Trader Joe''s', 'cat-groceries', 'expense', NULL, 'dk-1', NULL, 0);
    INSERT INTO rules VALUES ('r-1', 50, 'contains', 'TRADER JOE', NULL, NULL, 'Trader Joe''s', 'cat-groceries', 'expense');
    """
    XCTAssertEqual(sqlite3_exec(handle, legacySQL, nil, nil, nil), SQLITE_OK)
    sqlite3_close(handle)

    let key = LedgerCipher.randomMasterKey()
    let store = try SQLiteStore(url: dbURL, encryptionKey: key)
    XCTAssertEqual(try store.fetchTransactions().count, 1)
    XCTAssertEqual(try store.fetchRules().first?.setMerchant, "Trader Joe's")

    let oldRuleJSON = Data(#"[{"id":"r-2","priority":50,"matchType":"contains","pattern":"COFFEE","setMerchant":"Coffee Shop","setCategoryId":"cat-dining","setKind":"expense"}]"#.utf8)
    XCTAssertEqual(try store.importRulesJSON(oldRuleJSON), 1)
    XCTAssertEqual(try store.fetchRules().count, 2)

    let profile = BankProfile(
      name: "New Profile",
      headerFingerprint: "fp-1",
      dateColumn: "Date",
      descriptionColumn: "Description",
      amountColumn: "Amount"
    )
    try store.upsertBankProfile(profile)
    XCTAssertEqual(try store.fetchBankProfiles().count, 1)

    let imported = try LedgerEngine.importCSV(
      data: Data("Date,Description,Amount\n2026-01-03,COFFEE SHOP,-5.00".utf8),
      sourceFilename: "jan.csv",
      account: try XCTUnwrap(try store.fetchAccounts().first),
      profile: profile,
      store: store
    )
    XCTAssertEqual(imported.insertedCount, 1)
    XCTAssertEqual(try store.fetchTransactions().count, 2)

    // Verify legacy plaintext values were scrubbed from disk after migration + VACUUM.
    let rawBytes = try Data(contentsOf: dbURL)
    for secret in ["Legacy Checking", "TRADER JOE", "Trader Joe's", "COFFEE SHOP", "old.csv", "-4250", "2026-01-02"] {
      XCTAssertNil(
        rawBytes.range(of: Data(secret.utf8)),
        "Plaintext '\(secret)' should not appear in migrated SQLite file"
      )
    }

    try store.wipeAllData()
    XCTAssertTrue(try store.fetchTransactions().isEmpty)
  }

  func testDiscretionarySummarySeparatesCreditCardsFixedAndSpikes() throws {
    let store = try SQLiteStore(url: nil)
    try SampleData.loadInto(store: store)
    let txs = try store.fetchTransactions()
    let accounts = try store.fetchAccounts()

    // Credit Cards lens matches card spend only (never checking rent)
    let cardSummary = DiscretionaryAnalytics.buildSummary(
      transactions: txs,
      allHistoryForRecurring: txs,
      accounts: accounts,
      lens: .creditCards,
      referenceDateISO: "2026-12-25"
    )
    XCTAssertEqual(cardSummary.points.count, 6)
    XCTAssertGreaterThan(cardSummary.typicalMonthlyCents, 0)

    let oct = try XCTUnwrap(cardSummary.points.first { $0.yearMonth == "2026-10" })
    XCTAssertTrue(oct.isSpike, "October travel/gear surge should be flagged as a spike")
    XCTAssertGreaterThan(oct.deltaFromTypicalCents ?? 0, 50_000)

    let nov = try XCTUnwrap(cardSummary.points.first { $0.yearMonth == "2026-11" })
    XCTAssertEqual(nov.refundCents, 14_500, "November REI return should be netted as a refund")

    // Card merchant breakdown excludes checking rent (Oakwood Apartments)
    let cardMerchants = DiscretionaryAnalytics.merchantBreakdown(
      transactions: txs,
      allHistoryForRecurring: txs,
      accounts: accounts,
      lens: .creditCards,
      yearMonth: "2026-10"
    )
    XCTAssertFalse(cardMerchants.contains { $0.merchant == "Oakwood Apartments" })
    XCTAssertTrue(cardMerchants.contains { $0.merchant == "Delta Air Lines" })

    // Discretionary lens across all accounts strips out recurring fixed bills (rent, internet, Spotify)
    let discMerchants = DiscretionaryAnalytics.merchantBreakdown(
      transactions: txs,
      allHistoryForRecurring: txs,
      accounts: accounts,
      lens: .discretionary,
      yearMonth: "2026-10"
    )
    XCTAssertFalse(discMerchants.contains { $0.merchant == "Oakwood Apartments" })
    XCTAssertFalse(discMerchants.contains { $0.merchant == "FiberNet Internet" })
    XCTAssertFalse(discMerchants.contains { $0.merchant == "Spotify" })
    XCTAssertTrue(discMerchants.contains { $0.merchant == "Delta Air Lines" })

    // All Spend keeps both fixed floor and discretionary top populated
    let allSummary = DiscretionaryAnalytics.buildSummary(
      transactions: txs,
      allHistoryForRecurring: txs,
      accounts: accounts,
      lens: .allSpend,
      referenceDateISO: "2026-12-25"
    )
    let allOct = try XCTUnwrap(allSummary.points.first { $0.yearMonth == "2026-10" })
    XCTAssertGreaterThan(allOct.fixedCents, 180_000)
    XCTAssertGreaterThan(allOct.discretionaryCents, 100_000)
  }

  func testMonthPaceCumulativeCurveAndInProgressCutoff() throws {
    let store = try SQLiteStore(url: nil)
    try SampleData.loadInto(store: store)
    let txs = try store.fetchTransactions()
    let accounts = try store.fetchAccounts()

    // In-progress December at Day 25 stops actual curve at Day 25 while typical extends to Day 31
    let decPace = try XCTUnwrap(DiscretionaryAnalytics.buildMonthPace(
      transactions: txs,
      allHistoryForRecurring: txs,
      accounts: accounts,
      lens: .creditCards,
      targetMonth: "2026-12",
      referenceDateISO: "2026-12-25"
    ))
    XCTAssertTrue(decPace.isInProgress)
    XCTAssertEqual(decPace.asOfDay, 25)
    XCTAssertEqual(decPace.daysInMonth, 31)
    XCTAssertEqual(decPace.baselineMonthCount, 5)
    XCTAssertNotNil(decPace.points[24].actualCents)
    XCTAssertNil(decPace.points[25].actualCents)
    XCTAssertNotNil(decPace.points[30].typicalCents)
    XCTAssertGreaterThan(decPace.paceDeltaCents ?? 0, 0)

    // Completed October spike runs through Day 31
    let octPace = try XCTUnwrap(DiscretionaryAnalytics.buildMonthPace(
      transactions: txs,
      allHistoryForRecurring: txs,
      accounts: accounts,
      lens: .creditCards,
      targetMonth: "2026-10",
      referenceDateISO: "2026-12-25"
    ))
    XCTAssertFalse(octPace.isInProgress)
    XCTAssertEqual(octPace.asOfDay, 31)
    XCTAssertNotNil(octPace.points[30].actualCents)
    XCTAssertGreaterThan(octPace.paceDeltaCents ?? 0, 50_000)
  }

  func testMonthDriversSurfaceOneOffsAndOverTypicalMerchants() throws {
    let store = try SQLiteStore(url: nil)
    try SampleData.loadInto(store: store)
    let txs = try store.fetchTransactions()
    let accounts = try store.fetchAccounts()

    let drivers = try XCTUnwrap(DiscretionaryAnalytics.monthDrivers(
      transactions: txs,
      allHistoryForRecurring: txs,
      accounts: accounts,
      lens: .creditCards,
      targetMonth: "2026-10",
      referenceDateISO: "2026-12-25"
    ))

    let topAnomaly = try XCTUnwrap(drivers.merchantAnomalies.first)
    XCTAssertEqual(topAnomaly.merchant, "Delta Air Lines")
    XCTAssertEqual(topAnomaly.monthCents, 46_800)
    XCTAssertTrue(topAnomaly.isOneOff)

    let topCharge = try XCTUnwrap(drivers.largestCharges.first)
    XCTAssertEqual(topCharge.transaction.cleanMerchant, "Delta Air Lines")
    XCTAssertEqual(topCharge.transaction.amountCents, -46_800)
  }

  func testSpendClassOverrideRulePersistenceMultiCardScopeAndRefundNetting() throws {
    let store = try SQLiteStore(url: nil)
    let checking = Account(name: "Checking", kind: .checking)
    let cardA = Account(name: "Sapphire", kind: .credit, signConvention: .positiveIsOutflow)
    let cardB = Account(name: "Amex Gold", kind: .credit, signConvention: .positiveIsOutflow)
    try store.upsertAccount(checking)
    try store.upsertAccount(cardA)
    try store.upsertAccount(cardB)

    // Multi-card AccountScope matches both credit cards and excludes checking
    let map = Dictionary(uniqueKeysWithValues: [checking, cardA, cardB].map { ($0.id, $0) })
    XCTAssertTrue(AccountScope.creditCards.matches(accountId: cardA.id, accountMap: map))
    XCTAssertTrue(AccountScope.creditCards.matches(accountId: cardB.id, accountMap: map))
    XCTAssertFalse(AccountScope.creditCards.matches(accountId: checking.id, accountMap: map))
    XCTAssertTrue(AccountScope.bankAccounts.matches(accountId: checking.id, accountMap: map))

    // Rule sets spendClassOverride on import and persists across SQLite round-trip
    let rule = Rule(
      priority: 10,
      matchType: .contains,
      pattern: "CON EDISON",
      setMerchant: "Con Edison",
      setKind: .expense,
      setSpendClass: .fixed
    )
    try store.upsertRule(rule)
    XCTAssertEqual(try store.fetchRules().first?.setSpendClass, .fixed)

    let profile = BankProfile(
      name: "Simple",
      headerFingerprint: CSVParser.fingerprint(headers: ["Date", "Description", "Amount"]),
      dateColumn: "Date",
      dateFormat: "yyyy-MM-dd",
      descriptionColumn: "Description",
      amountColumn: "Amount",
      signConvention: .positiveIsInflow
    )
    let csv = """
    Date,Description,Amount
    2026-10-05,CON EDISON UTILITY,-140.00
    2026-10-08,JACKET SHOP,-200.00
    2026-10-12,JACKET SHOP RETURN,75.00
    """
    _ = try LedgerEngine.importCSV(
      data: Data(csv.utf8),
      sourceFilename: "oct.csv",
      account: checking,
      profile: profile,
      store: store
    )

    var txs = try store.fetchTransactions()
    let utility = try XCTUnwrap(txs.first { $0.cleanMerchant == "Con Edison" })
    XCTAssertEqual(utility.spendClassOverride, .fixed)

    // Mark the return as a refund and verify merchantBreakdown nets $200 - $75 = $125
    var returnTx = try XCTUnwrap(txs.first { $0.rawDescription == "JACKET SHOP RETURN" })
    returnTx.cleanMerchant = "Jacket Shop"
    returnTx.kind = .refund
    try store.updateTransaction(returnTx)

    txs = try store.fetchTransactions()
    let breakdown = LedgerEngine.merchantBreakdown(transactions: txs, yearMonth: "2026-10")
    let jacket = try XCTUnwrap(breakdown.first { $0.merchant == "Jacket Shop" })
    XCTAssertEqual(jacket.amountCents, 12_500)
    XCTAssertEqual(jacket.transactionCount, 1)

    // Verify Con Edison is treated as fixed even with only 1 occurrence because of the override
    let discSummary = DiscretionaryAnalytics.buildSummary(
      transactions: txs,
      accounts: [checking, cardA, cardB],
      lens: .discretionary,
      referenceDateISO: "2026-11-10"
    )
    let oct = try XCTUnwrap(discSummary.points.first { $0.yearMonth == "2026-10" })
    XCTAssertEqual(oct.fixedCents, 14_000)
    XCTAssertEqual(oct.discretionaryCents, 12_500)
    XCTAssertEqual(oct.focusCents, 12_500)
  }

  func testLedgerCipherNonceUniquenessAndBlindIndexSeparation() throws {
    let cipher = LedgerCipher(masterKey: LedgerCipher.randomMasterKey())
    let first = try cipher.encrypt("Sensitive merchant text")
    let second = try cipher.encrypt("Sensitive merchant text")
    XCTAssertTrue(first.hasPrefix(LedgerCipher.ciphertextPrefix))
    XCTAssertNotEqual(first, second, "AES-GCM must use a fresh random nonce per encryption")
    XCTAssertEqual(try cipher.decrypt(first), "Sensitive merchant text")
    XCTAssertEqual(try cipher.decrypt(second), "Sensitive merchant text")

    let empty = try cipher.encrypt("")
    XCTAssertTrue(empty.hasPrefix(LedgerCipher.ciphertextPrefix))
    XCTAssertEqual(try cipher.decrypt(empty), "")

    let indexA = cipher.blindIndex(domain: "domain_a", value: "same-value")
    let indexA2 = cipher.blindIndex(domain: "domain_a", value: "same-value")
    let indexB = cipher.blindIndex(domain: "domain_b", value: "same-value")
    XCTAssertEqual(indexA, indexA2)
    XCTAssertNotEqual(indexA, indexB)

    // Tampered ciphertext must fail closed.
    var tampered = first
    tampered.removeLast()
    tampered.append(first.last == "A" ? "B" : "A")
    XCTAssertThrowsError(try cipher.decrypt(tampered))
    XCTAssertThrowsError(try cipher.decrypt("not-encrypted"))
  }

  func testAtRestEncryptionProtectsFileEnforcesPermissionsAndRejectsWrongKey() throws {
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("pica-encrypted-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }
    let dbURL = tempDir.appendingPathComponent("ledger.sqlite")

    let key = LedgerCipher.randomMasterKey()
    let wrongKey = LedgerCipher.randomMasterKey()

    // Empty database opened with the wrong key must still fail immediately via encryption_check canary.
    do {
      _ = try SQLiteStore(url: dbURL, encryptionKey: key)
      XCTAssertThrowsError(try SQLiteStore(url: dbURL, encryptionKey: wrongKey))
    }

    do {
      let store = try SQLiteStore(url: dbURL, encryptionKey: key)

      let profile = BankProfile(
        name: "Secret Bank Profile",
        headerFingerprint: "fp-secret-bank",
        dateColumn: "Posting Date",
        dateFormat: "MM/dd/yyyy",
        descriptionColumn: "Merchant Raw",
        amountColumn: "Net Amount"
      )
      try store.upsertBankProfile(profile)

      let checking = Account(
        name: "Primary Checking Account",
        kind: .checking,
        institution: "First Example Bank",
        signConvention: .positiveIsInflow,
        profileId: profile.id
      )
      let card = Account(
        name: "Travel Rewards Card",
        kind: .credit,
        institution: "Ridge Card Co",
        signConvention: .positiveIsOutflow
      )
      try store.upsertAccount(checking)
      try store.upsertAccount(card)

      let batch = ImportBatch(
        accountId: checking.id,
        sourceFilename: "checking-march-2026.csv",
        fileSha256: "abc123sha",
        rowCount: 2,
        duplicateCount: 0,
        skippedCount: 0
      )
      let outTx = Transaction(
        accountId: checking.id,
        importBatchId: batch.id,
        postedDate: "2026-03-14",
        amountCents: -987_654,
        rawDescription: "ACME PHARMACY #4412 CONFIDENTIAL",
        cleanMerchant: "Acme Pharmacy",
        kind: .expense,
        dedupeKey: "secret-dedupe-key-1",
        notes: "Private health reimbursement note",
        isReviewed: true,
        spendClassOverride: .discretionary
      )
      let inTx = Transaction(
        accountId: card.id,
        importBatchId: batch.id,
        postedDate: "2026-03-15",
        amountCents: 987_654,
        rawDescription: "PAYMENT RECEIVED THANK YOU",
        cleanMerchant: "Card Payment",
        kind: .income,
        dedupeKey: "secret-dedupe-key-2",
        notes: nil,
        isReviewed: false
      )
      XCTAssertEqual(try store.commitImportBatch(batch, transactions: [outTx, inTx]), 2)
      // Duplicate insert must still be rejected via blind-indexed UNIQUE constraint.
      XCTAssertEqual(try store.commitImportBatch(ImportBatch(
        accountId: checking.id,
        sourceFilename: "dup.csv",
        fileSha256: "dup-sha",
        rowCount: 1,
        duplicateCount: 0,
        skippedCount: 0
      ), transactions: [outTx]), 0)

      try store.linkTransferPair(outflowId: outTx.id, inflowId: inTx.id)
      try store.unlinkTransferPair(txId: outTx.id)

      let rule = Rule(
        priority: 10,
        pattern: "SECRET_EMPLOYER_PAYROLL",
        setMerchant: "My Employer Inc",
        setKind: .income,
        setSpendClass: .fixed
      )
      try store.upsertRule(rule)

      let amzBatch = AmazonImportBatch(
        sourceFilename: "amazon-privacy-export.csv",
        fileSha256: "amz-sha-1",
        totalRows: 1,
        insertedCount: 1,
        duplicateCount: 0,
        collapsedSummaryCount: 0,
        zeroAmountCount: 0,
        skippedCount: 0
      )
      let amzItem = AmazonItem(
        id: "114-9998887-7776665-1",
        orderId: "114-9998887-7776665",
        lineNumber: 1,
        purchasedDate: "2026-03-20",
        rawDate: "2026-03-20T12:00:00Z",
        amountCents: 12_345,
        title: "Stainless Steel Pour Over Kettle — Matte Black",
        quantity: 2,
        place: "Amazon.com",
        isSummary: false,
        isHidden: false,
        importBatchId: amzBatch.id
      )
      let amzResult = try store.commitAmazonImport(
        batch: amzBatch,
        items: [amzItem],
        itemizedOrderIds: [amzItem.orderId]
      )
      XCTAssertEqual(amzResult.batch.insertedCount, 1)

      let snapshot = AccountSnapshot(
        accountId: checking.id,
        asOfDate: "2026-03-31",
        balanceCents: 4_567_890,
        cashCents: 1_234_567,
        investmentCents: 3_333_323,
        sourceFilename: "statement-2026-03.pdf",
        sourceKind: .pdfStatement
      )
      try store.upsertAccountSnapshot(snapshot)
      // Upsert on same composite key must update in place using blind index.
      var updatedSnapshot = snapshot
      updatedSnapshot.id = UUID().uuidString
      updatedSnapshot.balanceCents = 4_600_000
      try store.upsertAccountSnapshot(updatedSnapshot)

      // Restrictive POSIX file permissions on SQLite database file.
      let attrs = try FileManager.default.attributesOfItem(atPath: dbURL.path)
      let mode = (attrs[.posixPermissions] as? NSNumber)?.intValue
      XCTAssertEqual(mode, 0o600)
    }

    // Check raw DB + WAL bytes contain zero sensitive plaintext strings or numeric amounts.
    var rawCombined = Data()
    for suffix in ["", "-wal"] {
      let url = URL(fileURLWithPath: dbURL.path + suffix)
      if let data = try? Data(contentsOf: url) {
        rawCombined.append(data)
      }
    }
    let forbiddenPlaintexts = [
      "Secret Bank Profile",
      "fp-secret-bank",
      "Primary Checking Account",
      "First Example Bank",
      "checking-march-2026.csv",
      "ACME PHARMACY #4412 CONFIDENTIAL",
      "Acme Pharmacy",
      "Private health reimbursement note",
      "secret-dedupe-key-1",
      "987654",
      "2026-03-14",
      "SECRET_EMPLOYER_PAYROLL",
      "My Employer Inc",
      "amazon-privacy-export.csv",
      "114-9998887-7776665",
      "Stainless Steel Pour Over Kettle",
      "12345",
      "2026-03-20",
      "4600000",
      "1234567",
      "statement-2026-03.pdf",
      "2026-03-31",
    ]
    for secret in forbiddenPlaintexts {
      XCTAssertNil(
        rawCombined.range(of: Data(secret.utf8)),
        "Plaintext '\(secret)' leaked to disk"
      )
    }

    // Re-opening with the correct key restores every field losslessly (including exact Int64 cents).
    let reopened = try SQLiteStore(url: dbURL, encryptionKey: key)
    XCTAssertEqual(try reopened.fetchBankProfiles().first?.name, "Secret Bank Profile")
    XCTAssertEqual(try reopened.fetchAccounts().count, 2)
    let fetchedTxs = try reopened.fetchTransactions()
    XCTAssertEqual(fetchedTxs.count, 2)
    let fetchedOut = try XCTUnwrap(fetchedTxs.first { $0.rawDescription == "ACME PHARMACY #4412 CONFIDENTIAL" })
    XCTAssertEqual(fetchedOut.amountCents, -987_654)
    XCTAssertEqual(fetchedOut.notes, "Private health reimbursement note")
    XCTAssertEqual(fetchedOut.kind, .expense)
    XCTAssertEqual(fetchedOut.spendClassOverride, .discretionary)
    XCTAssertEqual(try reopened.existingDedupeKeys(), ["secret-dedupe-key-1", "secret-dedupe-key-2"])
    XCTAssertEqual(try reopened.fetchRules().first?.pattern, "SECRET_EMPLOYER_PAYROLL")
    let fetchedAmz = try XCTUnwrap(try reopened.fetchAmazonItems().first)
    XCTAssertEqual(fetchedAmz.id, "114-9998887-7776665-1")
    XCTAssertEqual(fetchedAmz.orderId, "114-9998887-7776665")
    XCTAssertEqual(fetchedAmz.title, "Stainless Steel Pour Over Kettle — Matte Black")
    XCTAssertEqual(fetchedAmz.amountCents, 12_345)
    XCTAssertEqual(fetchedAmz.quantity, 2)
    let fetchedSnapshots = try reopened.fetchAccountSnapshots()
    XCTAssertEqual(fetchedSnapshots.count, 1)
    XCTAssertEqual(fetchedSnapshots.first?.balanceCents, 4_600_000)

    // Re-opening with a wrong key fails closed.
    XCTAssertThrowsError(try SQLiteStore(url: dbURL, encryptionKey: wrongKey))
  }
}
