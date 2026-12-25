import Foundation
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
      categoryHintColumn: "Category",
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
    XCTAssertEqual(groceries?.categoryId, "cat-groceries")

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
      Rule(priority: 10, matchType: .contains, pattern: "AMZN", amountSignFilter: .inflow, setMerchant: "Amazon Refund"),
      Rule(priority: 20, matchType: .regex, pattern: "^AMZN\\s+MKTP", setMerchant: "Amazon", setCategoryId: "cat-shopping"),
      Rule(priority: 30, matchType: .contains, pattern: "AMZN", setMerchant: "Ignored Lower Priority", setCategoryId: "cat-dining"),
    ]
    let applied = LedgerEngine.applyRules(to: tx, rules: rules)
    XCTAssertEqual(applied.cleanMerchant, "Amazon")
    XCTAssertEqual(applied.categoryId, "cat-shopping")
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
      AmazonHistoryEngine.shortTitle("Purple Harmony Pillow | The Greatest Pillow Ever Invented, Hex Grid, No Pressure Support"),
      "Purple Harmony Pillow"
    )
  }
}
