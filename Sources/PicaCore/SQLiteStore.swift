import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum StorageError: Error, LocalizedError {
  case openFailed(String)
  case executeFailed(String)
  case prepareFailed(String)
  case stepFailed(String)

  public var errorDescription: String? {
    switch self {
    case .openFailed(let msg): return "Database open error: \(msg)"
    case .executeFailed(let msg): return "Database execution error: \(msg)"
    case .prepareFailed(let msg): return "Database prepare error: \(msg)"
    case .stepFailed(let msg): return "Database step error: \(msg)"
    }
  }
}

/// Thin zero-dependency SQLite3 store. Supports file-backed DBs or `:memory:` for unit tests.
public final class SQLiteStore {
  private var db: OpaquePointer?
  public let databaseURL: URL?

  public static func defaultDatabaseURL(appName: String = "Pica") throws -> URL {
    let base = try FileManager.default.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    )
    let dir = base.appendingPathComponent(appName, isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent("ledger.sqlite")
  }

  public init(url: URL?) throws {
    self.databaseURL = url
    let path = url?.path ?? ":memory:"
    var handle: OpaquePointer?
    let rc = sqlite3_open_v2(
      path,
      &handle,
      SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
      nil
    )
    guard rc == SQLITE_OK, let handle else {
      let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
      if let handle { sqlite3_close(handle) }
      throw StorageError.openFailed(msg)
    }
    self.db = handle
    try exec("PRAGMA foreign_keys = ON;")
    if url != nil {
      try exec("PRAGMA journal_mode = WAL;")
    }
    try migrate()
    try seedDefaultCategoriesIfEmpty()
  }

  deinit {
    if let db {
      sqlite3_close(db)
    }
  }

  private func migrate() throws {
    try exec("""
    CREATE TABLE IF NOT EXISTS schema_meta (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS categories (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      grp TEXT NOT NULL,
      color_hex TEXT NOT NULL,
      monthly_budget_cents INTEGER,
      is_system INTEGER NOT NULL DEFAULT 0
    );

    CREATE TABLE IF NOT EXISTS bank_profiles (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      header_fingerprint TEXT NOT NULL,
      date_column TEXT NOT NULL,
      date_format TEXT NOT NULL,
      description_column TEXT NOT NULL,
      amount_column TEXT,
      debit_column TEXT,
      credit_column TEXT,
      category_hint_column TEXT,
      sign_convention TEXT NOT NULL,
      skip_rows INTEGER NOT NULL DEFAULT 0
    );

    CREATE TABLE IF NOT EXISTS accounts (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      kind TEXT NOT NULL,
      institution TEXT NOT NULL,
      sign_convention TEXT NOT NULL,
      profile_id TEXT REFERENCES bank_profiles(id) ON DELETE SET NULL,
      created_at TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS import_batches (
      id TEXT PRIMARY KEY,
      account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      source_filename TEXT NOT NULL,
      file_sha256 TEXT NOT NULL,
      imported_at TEXT NOT NULL,
      row_count INTEGER NOT NULL,
      duplicate_count INTEGER NOT NULL,
      skipped_count INTEGER NOT NULL
    );

    CREATE TABLE IF NOT EXISTS transactions (
      id TEXT PRIMARY KEY,
      account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      import_batch_id TEXT NOT NULL REFERENCES import_batches(id) ON DELETE CASCADE,
      posted_date TEXT NOT NULL,
      amount_cents INTEGER NOT NULL,
      raw_description TEXT NOT NULL,
      clean_merchant TEXT NOT NULL,
      category_id TEXT REFERENCES categories(id) ON DELETE SET NULL,
      kind TEXT NOT NULL,
      transfer_pair_id TEXT,
      dedupe_key TEXT NOT NULL UNIQUE,
      notes TEXT,
      is_reviewed INTEGER NOT NULL DEFAULT 0
    );

    CREATE INDEX IF NOT EXISTS idx_tx_posted_date ON transactions(posted_date DESC);
    CREATE INDEX IF NOT EXISTS idx_tx_account ON transactions(account_id);
    CREATE INDEX IF NOT EXISTS idx_tx_batch ON transactions(import_batch_id);
    CREATE INDEX IF NOT EXISTS idx_tx_category ON transactions(category_id);

    CREATE TABLE IF NOT EXISTS rules (
      id TEXT PRIMARY KEY,
      priority INTEGER NOT NULL,
      match_type TEXT NOT NULL,
      pattern TEXT NOT NULL,
      account_filter TEXT,
      amount_sign_filter TEXT,
      set_merchant TEXT,
      set_category_id TEXT REFERENCES categories(id) ON DELETE SET NULL,
      set_kind TEXT
    );
    """)
    try run("INSERT OR REPLACE INTO schema_meta (key, value) VALUES ('version', '1');")
  }

  private func seedDefaultCategoriesIfEmpty() throws {
    let existing = try fetchCategories()
    if existing.isEmpty {
      for cat in DefaultCategories.all {
        try upsertCategory(cat)
      }
    }
  }

  // MARK: - Low-level helpers

  private func exec(_ sql: String) throws {
    var errMsg: UnsafeMutablePointer<CChar>?
    let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
    if rc != SQLITE_OK {
      let msg = errMsg.map { String(cString: $0) } ?? currentError()
      if let errMsg { sqlite3_free(errMsg) }
      throw StorageError.executeFailed(msg)
    }
  }

  private func currentError() -> String {
    guard let db else { return "database closed" }
    return String(cString: sqlite3_errmsg(db))
  }

  private func prepare(_ sql: String) throws -> OpaquePointer {
    var stmt: OpaquePointer?
    let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
    guard rc == SQLITE_OK, let stmt else {
      throw StorageError.prepareFailed(currentError())
    }
    return stmt
  }

  private func run(_ sql: String, bind: (OpaquePointer) -> Void = { _ in }) throws {
    let stmt = try prepare(sql)
    defer { sqlite3_finalize(stmt) }
    bind(stmt)
    let rc = sqlite3_step(stmt)
    guard rc == SQLITE_DONE || rc == SQLITE_ROW else {
      throw StorageError.stepFailed(currentError())
    }
  }

  private func inTransaction<T>(_ body: () throws -> T) throws -> T {
    try exec("BEGIN IMMEDIATE;")
    do {
      let result = try body()
      try exec("COMMIT;")
      return result
    } catch {
      try? exec("ROLLBACK;")
      throw error
    }
  }

  private func bindText(_ stmt: OpaquePointer, _ index: Int32, _ value: String?) {
    if let value {
      _ = value.withCString { cStr in
        sqlite3_bind_text(stmt, index, cStr, -1, SQLITE_TRANSIENT)
      }
    } else {
      sqlite3_bind_null(stmt, index)
    }
  }

  private func bindInt64(_ stmt: OpaquePointer, _ index: Int32, _ value: Int64?) {
    if let value {
      sqlite3_bind_int64(stmt, index, value)
    } else {
      sqlite3_bind_null(stmt, index)
    }
  }

  private func colText(_ stmt: OpaquePointer, _ col: Int32) -> String? {
    guard let ptr = sqlite3_column_text(stmt, col) else { return nil }
    return String(cString: ptr)
  }

  private func colInt64(_ stmt: OpaquePointer, _ col: Int32) -> Int64? {
    if sqlite3_column_type(stmt, col) == SQLITE_NULL { return nil }
    return sqlite3_column_int64(stmt, col)
  }

  // MARK: - Categories

  public func fetchCategories() throws -> [Category] {
    let stmt = try prepare("SELECT id, name, grp, color_hex, monthly_budget_cents, is_system FROM categories ORDER BY grp, name;")
    defer { sqlite3_finalize(stmt) }
    var items: [Category] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(Category(
        id: colText(stmt, 0) ?? "",
        name: colText(stmt, 1) ?? "",
        group: CategoryGroup(rawValue: colText(stmt, 2) ?? "") ?? .discretionary,
        colorHex: colText(stmt, 3) ?? "#8E8E93",
        monthlyBudgetCents: colInt64(stmt, 4),
        isSystem: (colInt64(stmt, 5) ?? 0) != 0
      ))
    }
    return items
  }

  public func upsertCategory(_ category: Category) throws {
    try run("""
      INSERT INTO categories (id, name, grp, color_hex, monthly_budget_cents, is_system)
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = excluded.name,
        grp = excluded.grp,
        color_hex = excluded.color_hex,
        monthly_budget_cents = excluded.monthly_budget_cents;
    """) { stmt in
      bindText(stmt, 1, category.id)
      bindText(stmt, 2, category.name)
      bindText(stmt, 3, category.group.rawValue)
      bindText(stmt, 4, category.colorHex)
      bindInt64(stmt, 5, category.monthlyBudgetCents)
      sqlite3_bind_int64(stmt, 6, category.isSystem ? 1 : 0)
    }
  }

  // MARK: - Bank Profiles

  public func fetchBankProfiles() throws -> [BankProfile] {
    let stmt = try prepare("""
      SELECT id, name, header_fingerprint, date_column, date_format, description_column,
             amount_column, debit_column, credit_column, category_hint_column, sign_convention, skip_rows
      FROM bank_profiles ORDER BY name;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [BankProfile] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(BankProfile(
        id: colText(stmt, 0) ?? "",
        name: colText(stmt, 1) ?? "",
        headerFingerprint: colText(stmt, 2) ?? "",
        dateColumn: colText(stmt, 3) ?? "",
        dateFormat: colText(stmt, 4) ?? "MM/dd/yyyy",
        descriptionColumn: colText(stmt, 5) ?? "",
        amountColumn: colText(stmt, 6),
        debitColumn: colText(stmt, 7),
        creditColumn: colText(stmt, 8),
        categoryHintColumn: colText(stmt, 9),
        signConvention: SignConvention(rawValue: colText(stmt, 10) ?? "") ?? .positiveIsInflow,
        skipRows: Int(colInt64(stmt, 11) ?? 0)
      ))
    }
    return items
  }

  public func findBankProfile(fingerprint: String) throws -> BankProfile? {
    try fetchBankProfiles().first { $0.headerFingerprint == fingerprint }
  }

  public func upsertBankProfile(_ profile: BankProfile) throws {
    try run("""
      INSERT INTO bank_profiles (
        id, name, header_fingerprint, date_column, date_format, description_column,
        amount_column, debit_column, credit_column, category_hint_column, sign_convention, skip_rows
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = excluded.name,
        header_fingerprint = excluded.header_fingerprint,
        date_column = excluded.date_column,
        date_format = excluded.date_format,
        description_column = excluded.description_column,
        amount_column = excluded.amount_column,
        debit_column = excluded.debit_column,
        credit_column = excluded.credit_column,
        category_hint_column = excluded.category_hint_column,
        sign_convention = excluded.sign_convention,
        skip_rows = excluded.skip_rows;
    """) { stmt in
      bindText(stmt, 1, profile.id)
      bindText(stmt, 2, profile.name)
      bindText(stmt, 3, profile.headerFingerprint)
      bindText(stmt, 4, profile.dateColumn)
      bindText(stmt, 5, profile.dateFormat)
      bindText(stmt, 6, profile.descriptionColumn)
      bindText(stmt, 7, profile.amountColumn)
      bindText(stmt, 8, profile.debitColumn)
      bindText(stmt, 9, profile.creditColumn)
      bindText(stmt, 10, profile.categoryHintColumn)
      bindText(stmt, 11, profile.signConvention.rawValue)
      sqlite3_bind_int64(stmt, 12, Int64(profile.skipRows))
    }
  }

  // MARK: - Accounts

  public func fetchAccounts() throws -> [Account] {
    let stmt = try prepare("""
      SELECT id, name, kind, institution, sign_convention, profile_id, created_at
      FROM accounts ORDER BY created_at ASC, name ASC;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [Account] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(Account(
        id: colText(stmt, 0) ?? "",
        name: colText(stmt, 1) ?? "",
        kind: AccountKind(rawValue: colText(stmt, 2) ?? "") ?? .checking,
        institution: colText(stmt, 3) ?? "",
        signConvention: SignConvention(rawValue: colText(stmt, 4) ?? "") ?? .positiveIsInflow,
        profileId: colText(stmt, 5),
        createdAt: colText(stmt, 6) ?? ""
      ))
    }
    return items
  }

  public func upsertAccount(_ account: Account) throws {
    try run("""
      INSERT INTO accounts (id, name, kind, institution, sign_convention, profile_id, created_at)
      VALUES (?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = excluded.name,
        kind = excluded.kind,
        institution = excluded.institution,
        sign_convention = excluded.sign_convention,
        profile_id = excluded.profile_id;
    """) { stmt in
      bindText(stmt, 1, account.id)
      bindText(stmt, 2, account.name)
      bindText(stmt, 3, account.kind.rawValue)
      bindText(stmt, 4, account.institution)
      bindText(stmt, 5, account.signConvention.rawValue)
      bindText(stmt, 6, account.profileId)
      bindText(stmt, 7, account.createdAt)
    }
  }

  public func deleteAccount(id: String) throws {
    try run("DELETE FROM accounts WHERE id = ?;") { stmt in
      bindText(stmt, 1, id)
    }
  }

  // MARK: - Import Batches

  public func fetchImportBatches() throws -> [ImportBatch] {
    let stmt = try prepare("""
      SELECT id, account_id, source_filename, file_sha256, imported_at, row_count, duplicate_count, skipped_count
      FROM import_batches ORDER BY imported_at DESC;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [ImportBatch] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(ImportBatch(
        id: colText(stmt, 0) ?? "",
        accountId: colText(stmt, 1) ?? "",
        sourceFilename: colText(stmt, 2) ?? "",
        fileSha256: colText(stmt, 3) ?? "",
        importedAt: colText(stmt, 4) ?? "",
        rowCount: Int(colInt64(stmt, 5) ?? 0),
        duplicateCount: Int(colInt64(stmt, 6) ?? 0),
        skippedCount: Int(colInt64(stmt, 7) ?? 0)
      ))
    }
    return items
  }

  public func hasImportedBatch(accountId: String, fileSha256: String) throws -> ImportBatch? {
    try fetchImportBatches().first { $0.accountId == accountId && $0.fileSha256 == fileSha256 }
  }

  public func commitImportBatch(_ batch: ImportBatch, transactions: [Transaction]) throws -> Int {
    try inTransaction {
      try run("""
        INSERT INTO import_batches (id, account_id, source_filename, file_sha256, imported_at, row_count, duplicate_count, skipped_count)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?);
      """) { stmt in
        bindText(stmt, 1, batch.id)
        bindText(stmt, 2, batch.accountId)
        bindText(stmt, 3, batch.sourceFilename)
        bindText(stmt, 4, batch.fileSha256)
        bindText(stmt, 5, batch.importedAt)
        sqlite3_bind_int64(stmt, 6, Int64(batch.rowCount))
        sqlite3_bind_int64(stmt, 7, Int64(batch.duplicateCount))
        sqlite3_bind_int64(stmt, 8, Int64(batch.skippedCount))
      }

      var inserted = 0
      for tx in transactions {
        let stmt = try prepare("""
          INSERT OR IGNORE INTO transactions (
            id, account_id, import_batch_id, posted_date, amount_cents, raw_description,
            clean_merchant, category_id, kind, transfer_pair_id, dedupe_key, notes, is_reviewed
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, tx.id)
        bindText(stmt, 2, tx.accountId)
        bindText(stmt, 3, tx.importBatchId)
        bindText(stmt, 4, tx.postedDate)
        sqlite3_bind_int64(stmt, 5, tx.amountCents)
        bindText(stmt, 6, tx.rawDescription)
        bindText(stmt, 7, tx.cleanMerchant)
        bindText(stmt, 8, tx.categoryId)
        bindText(stmt, 9, tx.kind.rawValue)
        bindText(stmt, 10, tx.transferPairId)
        bindText(stmt, 11, tx.dedupeKey)
        bindText(stmt, 12, tx.notes)
        sqlite3_bind_int64(stmt, 13, tx.isReviewed ? 1 : 0)

        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE else {
          throw StorageError.stepFailed(currentError())
        }
        inserted += Int(sqlite3_changes(db))
      }
      return inserted
    }
  }

  public func deleteImportBatch(id: String) throws {
    try inTransaction {
      // Clear any transfer links pointing to transactions in this batch
      try run("""
        UPDATE transactions SET transfer_pair_id = NULL, kind = CASE
          WHEN amount_cents < 0 THEN 'expense' ELSE 'income' END
        WHERE transfer_pair_id IN (SELECT id FROM transactions WHERE import_batch_id = ?);
      """) { stmt in
        bindText(stmt, 1, id)
      }
      try run("DELETE FROM import_batches WHERE id = ?;") { stmt in
        bindText(stmt, 1, id)
      }
    }
  }

  // MARK: - Transactions

  public func fetchTransactions() throws -> [Transaction] {
    let stmt = try prepare("""
      SELECT id, account_id, import_batch_id, posted_date, amount_cents, raw_description,
             clean_merchant, category_id, kind, transfer_pair_id, dedupe_key, notes, is_reviewed
      FROM transactions
      ORDER BY posted_date DESC, raw_description ASC;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [Transaction] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(Transaction(
        id: colText(stmt, 0) ?? "",
        accountId: colText(stmt, 1) ?? "",
        importBatchId: colText(stmt, 2) ?? "",
        postedDate: colText(stmt, 3) ?? "",
        amountCents: colInt64(stmt, 4) ?? 0,
        rawDescription: colText(stmt, 5) ?? "",
        cleanMerchant: colText(stmt, 6) ?? "",
        categoryId: colText(stmt, 7),
        kind: TransactionKind(rawValue: colText(stmt, 8) ?? "") ?? .expense,
        transferPairId: colText(stmt, 9),
        dedupeKey: colText(stmt, 10) ?? "",
        notes: colText(stmt, 11),
        isReviewed: (colInt64(stmt, 12) ?? 0) != 0
      ))
    }
    return items
  }

  public func existingDedupeKeys() throws -> Set<String> {
    let stmt = try prepare("SELECT dedupe_key FROM transactions;")
    defer { sqlite3_finalize(stmt) }
    var keys = Set<String>()
    while sqlite3_step(stmt) == SQLITE_ROW {
      if let key = colText(stmt, 0) {
        keys.insert(key)
      }
    }
    return keys
  }

  public func updateTransaction(_ tx: Transaction) throws {
    try run("""
      UPDATE transactions SET
        clean_merchant = ?,
        category_id = ?,
        kind = ?,
        transfer_pair_id = ?,
        notes = ?,
        is_reviewed = ?
      WHERE id = ?;
    """) { stmt in
      bindText(stmt, 1, tx.cleanMerchant)
      bindText(stmt, 2, tx.categoryId)
      bindText(stmt, 3, tx.kind.rawValue)
      bindText(stmt, 4, tx.transferPairId)
      bindText(stmt, 5, tx.notes)
      sqlite3_bind_int64(stmt, 6, tx.isReviewed ? 1 : 0)
      bindText(stmt, 7, tx.id)
    }
  }

  public func linkTransferPair(outflowId: String, inflowId: String) throws {
    try inTransaction {
      try run("""
        UPDATE transactions SET kind = 'transfer', transfer_pair_id = ?, is_reviewed = 1 WHERE id = ?;
      """) { stmt in
        bindText(stmt, 1, inflowId)
        bindText(stmt, 2, outflowId)
      }
      try run("""
        UPDATE transactions SET kind = 'transfer', transfer_pair_id = ?, is_reviewed = 1 WHERE id = ?;
      """) { stmt in
        bindText(stmt, 1, outflowId)
        bindText(stmt, 2, inflowId)
      }
    }
  }

  public func unlinkTransferPair(txId: String) throws {
    try inTransaction {
      let existing = try fetchTransactions().first { $0.id == txId }
      let partnerId = existing?.transferPairId
      try run("""
        UPDATE transactions SET transfer_pair_id = NULL, kind = CASE
          WHEN amount_cents < 0 THEN 'expense' ELSE 'income' END
        WHERE id = ?;
      """) { stmt in
        bindText(stmt, 1, txId)
      }
      if let partnerId {
        try run("""
          UPDATE transactions SET transfer_pair_id = NULL, kind = CASE
            WHEN amount_cents < 0 THEN 'expense' ELSE 'income' END
          WHERE id = ?;
        """) { stmt in
          bindText(stmt, 1, partnerId)
        }
      }
    }
  }

  // MARK: - Rules

  public func fetchRules() throws -> [Rule] {
    let stmt = try prepare("""
      SELECT id, priority, match_type, pattern, account_filter, amount_sign_filter,
             set_merchant, set_category_id, set_kind
      FROM rules ORDER BY priority ASC, pattern ASC;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [Rule] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(Rule(
        id: colText(stmt, 0) ?? "",
        priority: Int(colInt64(stmt, 1) ?? 100),
        matchType: RuleMatchType(rawValue: colText(stmt, 2) ?? "") ?? .contains,
        pattern: colText(stmt, 3) ?? "",
        accountFilter: colText(stmt, 4),
        amountSignFilter: colText(stmt, 5).flatMap { AmountSignFilter(rawValue: $0) },
        setMerchant: colText(stmt, 6),
        setCategoryId: colText(stmt, 7),
        setKind: colText(stmt, 8).flatMap { TransactionKind(rawValue: $0) }
      ))
    }
    return items
  }

  public func upsertRule(_ rule: Rule) throws {
    try run("""
      INSERT INTO rules (
        id, priority, match_type, pattern, account_filter, amount_sign_filter,
        set_merchant, set_category_id, set_kind
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        priority = excluded.priority,
        match_type = excluded.match_type,
        pattern = excluded.pattern,
        account_filter = excluded.account_filter,
        amount_sign_filter = excluded.amount_sign_filter,
        set_merchant = excluded.set_merchant,
        set_category_id = excluded.set_category_id,
        set_kind = excluded.set_kind;
    """) { stmt in
      bindText(stmt, 1, rule.id)
      sqlite3_bind_int64(stmt, 2, Int64(rule.priority))
      bindText(stmt, 3, rule.matchType.rawValue)
      bindText(stmt, 4, rule.pattern)
      bindText(stmt, 5, rule.accountFilter)
      bindText(stmt, 6, rule.amountSignFilter?.rawValue)
      bindText(stmt, 7, rule.setMerchant)
      bindText(stmt, 8, rule.setCategoryId)
      bindText(stmt, 9, rule.setKind?.rawValue)
    }
  }

  public func deleteRule(id: String) throws {
    try run("DELETE FROM rules WHERE id = ?;") { stmt in
      bindText(stmt, 1, id)
    }
  }

  public func exportRulesJSON() throws -> Data {
    let rules = try fetchRules()
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(rules)
  }

  public func importRulesJSON(_ data: Data) throws -> Int {
    let rules = try JSONDecoder().decode([Rule].self, from: data)
    try inTransaction {
      for rule in rules {
        try upsertRule(rule)
      }
    }
    return rules.count
  }

  // MARK: - Maintenance

  public func wipeAllData() throws {
    try inTransaction {
      try exec("DELETE FROM transactions;")
      try exec("DELETE FROM import_batches;")
      try exec("DELETE FROM accounts;")
      try exec("DELETE FROM bank_profiles;")
      try exec("DELETE FROM rules;")
      try exec("DELETE FROM categories;")
    }
    try seedDefaultCategoriesIfEmpty()
  }
}
