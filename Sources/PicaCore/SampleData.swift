import Foundation

public enum SampleData {
  /// Populates a fresh store with 6 months of realistic, 100% fictional checking + credit card data
  /// so the user can explore charts, transfer detection, recurring bills, and triage before importing real CSVs.
  public static func loadInto(store: SQLiteStore) throws {
    let checking = Account(
      name: "Everyday Checking",
      kind: .checking,
      institution: "Northwind Bank",
      signConvention: .positiveIsInflow
    )
    let card = Account(
      name: "Sapphire Everyday",
      kind: .credit,
      institution: "Ridge Card",
      signConvention: .positiveIsOutflow
    )
    try store.upsertAccount(checking)
    try store.upsertAccount(card)

    let starterRules: [Rule] = [
      Rule(priority: 10, pattern: "PAYROLL", setMerchant: "Employer Payroll", setCategoryId: "cat-income-salary", setKind: .income),
      Rule(priority: 20, pattern: "OAKWOOD APTS", setMerchant: "Oakwood Apartments", setCategoryId: "cat-housing", setKind: .expense),
      Rule(priority: 20, pattern: "TRADER JOE", setMerchant: "Trader Joe's", setCategoryId: "cat-groceries", setKind: .expense),
      Rule(priority: 20, pattern: "WHOLEFDS", setMerchant: "Whole Foods", setCategoryId: "cat-groceries", setKind: .expense),
      Rule(priority: 20, pattern: "CITY POWER", setMerchant: "City Power", setCategoryId: "cat-utilities", setKind: .expense),
      Rule(priority: 20, pattern: "FIBERNET", setMerchant: "FiberNet Internet", setCategoryId: "cat-utilities", setKind: .expense),
      Rule(priority: 30, pattern: "SPOTIFY", setMerchant: "Spotify", setCategoryId: "cat-subscriptions", setKind: .expense),
      Rule(priority: 30, pattern: "FASTMAIL", setMerchant: "Fastmail", setCategoryId: "cat-subscriptions", setKind: .expense),
      Rule(priority: 30, pattern: "APPLE.COM/BILL", setMerchant: "iCloud+", setCategoryId: "cat-subscriptions", setKind: .expense),
      Rule(priority: 40, pattern: "BLUE BOTTLE", setMerchant: "Blue Bottle Coffee", setCategoryId: "cat-dining", setKind: .expense),
      Rule(priority: 40, pattern: "SHELL OIL", setMerchant: "Shell", setCategoryId: "cat-transport", setKind: .expense),
    ]
    for rule in starterRules {
      try store.upsertRule(rule)
    }

    // Build synthetic 6-month checking CSV
    let months = ["2026-07", "2026-08", "2026-09", "2026-10", "2026-11", "2026-12"]
    var checkingLines = ["Date,Description,Amount"]
    var cardLines = ["Transaction Date,Description,Amount"]

    for (idx, ym) in months.enumerated() {
      // Checking inflows/outflows
      checkingLines.append("\(ym)-01,ACH CREDIT PAYROLL ACME CORP,3420.00")
      checkingLines.append("\(ym)-15,ACH CREDIT PAYROLL ACME CORP,3420.00")
      checkingLines.append("\(ym)-02,OAKWOOD APTS RENT #4B,-1850.00")
      checkingLines.append("\(ym)-07,CITY POWER ELECTRIC,\(String(format: "%.2f", -(92.0 + Double((idx % 3) * 14))))")
      checkingLines.append("\(ym)-12,FIBERNET INTERNET,-65.00")

      // Credit card payment (matches checking outflow -> card payment within 1 day for transfer detector!)
      let cardPay = 1120.0 + Double(idx * 45)
      checkingLines.append("\(ym)-20,ONLINE PAYMENT RIDGE CARD THANK YOU,\(String(format: "%.2f", -cardPay))")
      cardLines.append("\(ym)-21,AUTOMATIC PAYMENT - THANK YOU,\(String(format: "%.2f", -cardPay))")

      // Credit card charges (positive = charge on this card export!)
      cardLines.append("\(ym)-03,TRADER JOE'S #104,\(String(format: "%.2f", 118.40 + Double(idx * 4)))")
      cardLines.append("\(ym)-11,WHOLEFDS MARKET #22,\(String(format: "%.2f", 84.15 + Double((idx % 2) * 23)))")
      cardLines.append("\(ym)-19,TRADER JOE'S #104,\(String(format: "%.2f", 96.80 + Double((idx % 3) * 11)))")
      cardLines.append("\(ym)-04,SPOTIFY USA,11.99")
      cardLines.append("\(ym)-06,APPLE.COM/BILL,9.99")
      cardLines.append("\(ym)-09,FASTMAIL PTY LTD,5.00")
      cardLines.append("\(ym)-05,TST* BLUE BOTTLE COFFEE,6.75")
      cardLines.append("\(ym)-14,SHELL OIL 55412,\(String(format: "%.2f", 48.20 + Double((idx % 3) * 5)))")
      cardLines.append("\(ym)-16,SQ *NOODLE HOUSE,\(String(format: "%.2f", 38.50 + Double(idx * 3)))")
      cardLines.append("\(ym)-18,AMZN MKTP US*2H8K1,\(String(format: "%.2f", 64.90 + Double((idx % 4) * 29)))")
    }

    // Leave a couple of fresh uncategorized items for the Triage Queue demo
    cardLines.append("2026-12-22,SQ *CORNER BAKERY,14.50")
    cardLines.append("2026-12-23,HARBOR BOOKSHOP,28.95")

    let checkingProfile = BankProfile(
      name: "Northwind Checking",
      headerFingerprint: CSVParser.fingerprint(headers: ["Date", "Description", "Amount"]),
      dateColumn: "Date",
      dateFormat: "yyyy-MM-dd",
      descriptionColumn: "Description",
      amountColumn: "Amount",
      signConvention: .positiveIsInflow
    )
    let cardProfile = BankProfile(
      name: "Ridge Card",
      headerFingerprint: CSVParser.fingerprint(headers: ["Transaction Date", "Description", "Amount"]),
      dateColumn: "Transaction Date",
      dateFormat: "yyyy-MM-dd",
      descriptionColumn: "Description",
      amountColumn: "Amount",
      signConvention: .positiveIsOutflow
    )
    try store.upsertBankProfile(checkingProfile)
    try store.upsertBankProfile(cardProfile)

    _ = try LedgerEngine.importCSV(
      data: Data(checkingLines.joined(separator: "\n").utf8),
      sourceFilename: "sample-checking.csv",
      account: checking,
      profile: checkingProfile,
      store: store
    )
    _ = try LedgerEngine.importCSV(
      data: Data(cardLines.joined(separator: "\n").utf8),
      sourceFilename: "sample-card.csv",
      account: card,
      profile: cardProfile,
      store: store
    )
  }
}
