import CryptoKit
import Darwin
import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum StorageError: Error, LocalizedError {
  case openFailed(String)
  case executeFailed(String)
  case prepareFailed(String)
  case stepFailed(String)
  case keychainError(OSStatus)
  case encryptionFailed
  case decryptionFailed

  public var errorDescription: String? {
    switch self {
    case .openFailed(let msg): return "Database open error: \(msg)"
    case .executeFailed(let msg): return "Database execution error: \(msg)"
    case .prepareFailed(let msg): return "Database prepare error: \(msg)"
    case .stepFailed(let msg): return "Database step error: \(msg)"
    case .keychainError(let status):
      return "Unable to access the macOS Keychain for the ledger encryption key (status \(status))."
    case .encryptionFailed:
      return "Unable to encrypt ledger data."
    case .decryptionFailed:
      return "Unable to decrypt the ledger database. The encryption key may be missing, changed, or the file may be corrupted."
    }
  }
}

/// Thin zero-dependency SQLite3 store with field-level `AES-256-GCM` encryption and keyed
/// `HMAC-SHA256` blind indexes. File-backed stores default to a non-syncable macOS Keychain key;
/// `:memory:` stores use an ephemeral in-memory key.
public final class SQLiteStore {
  private static let currentSchemaVersion = 6
  private static let encryptionCheckKey = "encryption_check"
  private static let encryptionCheckPlaintext = "pica-ledger-v1"

  private enum IndexDomain {
    static let txDedupe = "tx_dedupe"
    static let amazonItemId = "amazon_id"
    static let amazonOrderId = "amazon_order"
    static let snapshotKey = "snapshot_key"
  }

  private var db: OpaquePointer?
  private let cipher: LedgerCipher
  public let databaseURL: URL?

  public static func defaultDatabaseURL(appName: String = "Pica") throws -> URL {
    let base = try FileManager.default.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    )
    let dir = base.appendingPathComponent(appName, isDirectory: true)
    try FileManager.default.createDirectory(
      at: dir,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )
    chmod(dir.path, 0o700)
    return dir.appendingPathComponent("ledger.sqlite")
  }

  public init(url: URL?, encryptionKey: SymmetricKey? = nil) throws {
    self.databaseURL = url
    let masterKey: SymmetricKey
    if let encryptionKey {
      masterKey = encryptionKey
    } else if url == nil {
      masterKey = LedgerCipher.randomMasterKey()
    } else {
      masterKey = try KeychainKeyStore.loadOrCreateKey()
    }
    self.cipher = LedgerCipher(masterKey: masterKey)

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

    do {
      try exec("PRAGMA foreign_keys = ON;")
      try exec("PRAGMA secure_delete = ON;")
      if url != nil {
        try exec("PRAGMA journal_mode = WAL;")
        restrictFilePermissions()
      }
      try migrate()
      if url != nil {
        restrictFilePermissions()
      }
    } catch {
      sqlite3_close(handle)
      self.db = nil
      throw error
    }
  }

  deinit {
    if let db {
      sqlite3_close(db)
    }
  }

  private func restrictFilePermissions() {
    guard let url = databaseURL else { return }
    for suffix in ["", "-wal", "-shm"] {
      let path = url.path + suffix
      if FileManager.default.fileExists(atPath: path) {
        chmod(path, 0o600)
      }
    }
  }

  // MARK: - Schema & Migration

  private func migrate() throws {
    try exec("""
    CREATE TABLE IF NOT EXISTS schema_meta (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
    """)

    let version = try fetchSchemaVersion()
    if version >= Self.currentSchemaVersion {
      try verifyEncryptionCheck()
      return
    }

    let hasExistingUserTables = try existingUserTableNames().isEmpty == false
    if !hasExistingUserTables {
      try createEncryptedSchema()
      try writeEncryptionMetadata()
      return
    }

    // Legacy plaintext database (v1–v5): atomically rebuild tables with encrypted columns,
    // encrypt all existing rows, verify integrity, then VACUUM + truncate WAL to scrub residue.
    try migrateLegacyPlaintextDatabase()
    try exec("VACUUM;")
    if databaseURL != nil {
      try exec("PRAGMA wal_checkpoint(TRUNCATE);")
    }
  }

  private func fetchSchemaVersion() throws -> Int {
    guard let text = try fetchMeta(key: "version"), let version = Int(text) else {
      return 0
    }
    return version
  }

  private func fetchMeta(key: String) throws -> String? {
    let stmt = try prepare("SELECT value FROM schema_meta WHERE key = ?;")
    defer { sqlite3_finalize(stmt) }
    bindText(stmt, 1, key)
    guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
    return colText(stmt, 0)
  }

  private func writeEncryptionMetadata() throws {
    let checkToken = try cipher.encrypt(Self.encryptionCheckPlaintext)
    try run("INSERT OR REPLACE INTO schema_meta (key, value) VALUES (?, ?);") { stmt in
      bindText(stmt, 1, Self.encryptionCheckKey)
      bindText(stmt, 2, checkToken)
    }
    try run("INSERT OR REPLACE INTO schema_meta (key, value) VALUES ('version', ?);") { stmt in
      bindText(stmt, 1, String(Self.currentSchemaVersion))
    }
  }

  private func verifyEncryptionCheck() throws {
    guard let token = try fetchMeta(key: Self.encryptionCheckKey) else {
      throw StorageError.decryptionFailed
    }
    let decoded = try cipher.decrypt(token)
    guard decoded == Self.encryptionCheckPlaintext else {
      throw StorageError.decryptionFailed
    }
  }

  private func existingUserTableNames() throws -> Set<String> {
    let known = [
      "bank_profiles",
      "accounts",
      "import_batches",
      "transactions",
      "rules",
      "amazon_import_batches",
      "amazon_items",
      "account_snapshots",
    ]
    var found = Set<String>()
    for table in known where try tableExists(table) {
      found.insert(table)
    }
    return found
  }

  private func tableExists(_ table: String) throws -> Bool {
    let stmt = try prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ? LIMIT 1;")
    defer { sqlite3_finalize(stmt) }
    bindText(stmt, 1, table)
    return sqlite3_step(stmt) == SQLITE_ROW
  }

  private func columnExists(table: String, column: String) throws -> Bool {
    let stmt = try prepare("PRAGMA table_info(\(table));")
    defer { sqlite3_finalize(stmt) }
    while sqlite3_step(stmt) == SQLITE_ROW {
      if colText(stmt, 1) == column {
        return true
      }
    }
    return false
  }

  private func createEncryptedSchema() throws {
    try exec("""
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
      sign_convention TEXT NOT NULL,
      skip_rows TEXT NOT NULL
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
      amount_cents TEXT NOT NULL,
      raw_description TEXT NOT NULL,
      clean_merchant TEXT NOT NULL,
      kind TEXT NOT NULL,
      transfer_pair_id TEXT,
      dedupe_key TEXT NOT NULL,
      dedupe_hash TEXT NOT NULL UNIQUE,
      notes TEXT,
      is_reviewed INTEGER NOT NULL DEFAULT 0,
      spend_class_override TEXT
    );

    CREATE INDEX IF NOT EXISTS idx_tx_account ON transactions(account_id);
    CREATE INDEX IF NOT EXISTS idx_tx_batch ON transactions(import_batch_id);

    CREATE TABLE IF NOT EXISTS rules (
      id TEXT PRIMARY KEY,
      priority INTEGER NOT NULL,
      match_type TEXT NOT NULL,
      pattern TEXT NOT NULL,
      account_filter TEXT,
      amount_sign_filter TEXT,
      set_merchant TEXT,
      set_kind TEXT,
      set_spend_class TEXT
    );

    CREATE TABLE IF NOT EXISTS amazon_import_batches (
      id TEXT PRIMARY KEY,
      source_filename TEXT NOT NULL,
      file_sha256 TEXT NOT NULL,
      imported_at TEXT NOT NULL,
      total_rows INTEGER NOT NULL,
      inserted_count INTEGER NOT NULL,
      duplicate_count INTEGER NOT NULL,
      collapsed_summary_count INTEGER NOT NULL,
      zero_amount_count INTEGER NOT NULL,
      skipped_count INTEGER NOT NULL
    );

    CREATE TABLE IF NOT EXISTS amazon_items (
      id TEXT PRIMARY KEY,
      raw_id TEXT NOT NULL,
      order_id TEXT NOT NULL,
      order_id_hash TEXT NOT NULL,
      line_number TEXT,
      purchased_date TEXT NOT NULL,
      raw_date TEXT NOT NULL,
      amount_cents TEXT NOT NULL,
      title TEXT NOT NULL,
      quantity TEXT,
      place TEXT,
      is_summary INTEGER NOT NULL DEFAULT 0,
      is_hidden INTEGER NOT NULL DEFAULT 0,
      import_batch_id TEXT NOT NULL REFERENCES amazon_import_batches(id) ON DELETE CASCADE
    );

    CREATE INDEX IF NOT EXISTS idx_amazon_order_hash ON amazon_items(order_id_hash);
    CREATE INDEX IF NOT EXISTS idx_amazon_batch ON amazon_items(import_batch_id);

    CREATE TABLE IF NOT EXISTS account_snapshots (
      id TEXT PRIMARY KEY,
      account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
      snapshot_key TEXT NOT NULL UNIQUE,
      as_of_date TEXT NOT NULL,
      balance_cents TEXT NOT NULL,
      cash_cents TEXT,
      investment_cents TEXT,
      source_filename TEXT,
      source_kind TEXT NOT NULL,
      created_at TEXT NOT NULL
    );

    CREATE INDEX IF NOT EXISTS idx_snapshots_account ON account_snapshots(account_id);
    """)
  }

  private func migrateLegacyPlaintextDatabase() throws {
    let tables = try existingUserTableNames()
    let hasTxSpendClass = try tables.contains("transactions")
      && columnExists(table: "transactions", column: "spend_class_override")
    let hasRuleSpendClass = try tables.contains("rules")
      && columnExists(table: "rules", column: "set_spend_class")

    // Read all existing plaintext rows into memory first.
    let legacyProfiles = tables.contains("bank_profiles") ? try readLegacyBankProfiles() : []
    let legacyAccounts = tables.contains("accounts") ? try readLegacyAccounts() : []
    let legacyBatches = tables.contains("import_batches") ? try readLegacyImportBatches() : []
    let legacyTransactions = tables.contains("transactions")
      ? try readLegacyTransactions(hasSpendClass: hasTxSpendClass)
      : []
    let legacyRules = tables.contains("rules")
      ? try readLegacyRules(hasSpendClass: hasRuleSpendClass)
      : []
    let legacyAmazonBatches = tables.contains("amazon_import_batches")
      ? try readLegacyAmazonBatches()
      : []
    let legacyAmazonItems = tables.contains("amazon_items") ? try readLegacyAmazonItems() : []
    let legacySnapshots = tables.contains("account_snapshots") ? try readLegacySnapshots() : []

    try exec("PRAGMA foreign_keys = OFF;")
    defer { try? exec("PRAGMA foreign_keys = ON;") }

    try inTransaction {
      // Drop legacy tables (and their attached plaintext indexes) in dependency order.
      for table in [
        "account_snapshots",
        "amazon_items",
        "amazon_import_batches",
        "transactions",
        "import_batches",
        "accounts",
        "bank_profiles",
        "rules",
      ] where tables.contains(table) {
        try exec("DROP TABLE \(table);")
      }

      try createEncryptedSchema()

      for profile in legacyProfiles {
        try upsertBankProfile(profile)
      }
      for account in legacyAccounts {
        try upsertAccount(account)
      }
      for batch in legacyBatches {
        try insertImportBatch(batch)
      }
      for tx in legacyTransactions {
        _ = try insertTransaction(tx)
      }
      for rule in legacyRules {
        try upsertRule(rule)
      }
      for batch in legacyAmazonBatches {
        try insertAmazonImportBatch(batch)
      }
      for item in legacyAmazonItems {
        _ = try insertAmazonItem(item)
      }
      for snapshot in legacySnapshots {
        try upsertAccountSnapshot(snapshot)
      }

      try writeEncryptionMetadata()
    }
  }

  private func readLegacyBankProfiles() throws -> [BankProfile] {
    let stmt = try prepare("""
      SELECT id, name, header_fingerprint, date_column, date_format, description_column,
             amount_column, debit_column, credit_column, sign_convention, skip_rows
      FROM bank_profiles;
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
        signConvention: SignConvention(rawValue: colText(stmt, 9) ?? "") ?? .positiveIsInflow,
        skipRows: Int(colInt64(stmt, 10) ?? 0)
      ))
    }
    return items
  }

  private func readLegacyAccounts() throws -> [Account] {
    let stmt = try prepare("""
      SELECT id, name, kind, institution, sign_convention, profile_id, created_at
      FROM accounts;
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

  private func readLegacyImportBatches() throws -> [ImportBatch] {
    let stmt = try prepare("""
      SELECT id, account_id, source_filename, file_sha256, imported_at, row_count, duplicate_count, skipped_count
      FROM import_batches;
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

  private func readLegacyTransactions(hasSpendClass: Bool) throws -> [Transaction] {
    let spendExpr = hasSpendClass ? "spend_class_override" : "NULL"
    let stmt = try prepare("""
      SELECT id, account_id, import_batch_id, posted_date, amount_cents, raw_description,
             clean_merchant, kind, transfer_pair_id, dedupe_key, notes, is_reviewed, \(spendExpr)
      FROM transactions;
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
        kind: TransactionKind(rawValue: colText(stmt, 7) ?? "") ?? .expense,
        transferPairId: colText(stmt, 8),
        dedupeKey: colText(stmt, 9) ?? "",
        notes: colText(stmt, 10),
        isReviewed: (colInt64(stmt, 11) ?? 0) != 0,
        spendClassOverride: colText(stmt, 12).flatMap { SpendClass(rawValue: $0) }
      ))
    }
    return items
  }

  private func readLegacyRules(hasSpendClass: Bool) throws -> [Rule] {
    let spendExpr = hasSpendClass ? "set_spend_class" : "NULL"
    let stmt = try prepare("""
      SELECT id, priority, match_type, pattern, account_filter, amount_sign_filter,
             set_merchant, set_kind, \(spendExpr)
      FROM rules;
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
        setKind: colText(stmt, 7).flatMap { TransactionKind(rawValue: $0) },
        setSpendClass: colText(stmt, 8).flatMap { SpendClass(rawValue: $0) }
      ))
    }
    return items
  }

  private func readLegacyAmazonBatches() throws -> [AmazonImportBatch] {
    let stmt = try prepare("""
      SELECT id, source_filename, file_sha256, imported_at, total_rows, inserted_count,
             duplicate_count, collapsed_summary_count, zero_amount_count, skipped_count
      FROM amazon_import_batches;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [AmazonImportBatch] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(AmazonImportBatch(
        id: colText(stmt, 0) ?? "",
        sourceFilename: colText(stmt, 1) ?? "",
        fileSha256: colText(stmt, 2) ?? "",
        importedAt: colText(stmt, 3) ?? "",
        totalRows: Int(colInt64(stmt, 4) ?? 0),
        insertedCount: Int(colInt64(stmt, 5) ?? 0),
        duplicateCount: Int(colInt64(stmt, 6) ?? 0),
        collapsedSummaryCount: Int(colInt64(stmt, 7) ?? 0),
        zeroAmountCount: Int(colInt64(stmt, 8) ?? 0),
        skippedCount: Int(colInt64(stmt, 9) ?? 0)
      ))
    }
    return items
  }

  private func readLegacyAmazonItems() throws -> [AmazonItem] {
    let stmt = try prepare("""
      SELECT id, order_id, line_number, purchased_date, raw_date, amount_cents,
             title, quantity, place, is_summary, is_hidden, import_batch_id
      FROM amazon_items;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [AmazonItem] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(AmazonItem(
        id: colText(stmt, 0) ?? "",
        orderId: colText(stmt, 1) ?? "",
        lineNumber: colInt64(stmt, 2).map { Int($0) },
        purchasedDate: colText(stmt, 3) ?? "",
        rawDate: colText(stmt, 4) ?? "",
        amountCents: colInt64(stmt, 5) ?? 0,
        title: colText(stmt, 6) ?? "",
        quantity: colInt64(stmt, 7).map { Int($0) },
        place: colText(stmt, 8),
        isSummary: (colInt64(stmt, 9) ?? 0) != 0,
        isHidden: (colInt64(stmt, 10) ?? 0) != 0,
        importBatchId: colText(stmt, 11) ?? ""
      ))
    }
    return items
  }

  private func readLegacySnapshots() throws -> [AccountSnapshot] {
    let stmt = try prepare("""
      SELECT id, account_id, as_of_date, balance_cents, cash_cents, investment_cents,
             source_filename, source_kind, created_at
      FROM account_snapshots;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [AccountSnapshot] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(AccountSnapshot(
        id: colText(stmt, 0) ?? "",
        accountId: colText(stmt, 1) ?? "",
        asOfDate: colText(stmt, 2) ?? "",
        balanceCents: colInt64(stmt, 3) ?? 0,
        cashCents: colInt64(stmt, 4),
        investmentCents: colInt64(stmt, 5),
        sourceFilename: colText(stmt, 6),
        sourceKind: SnapshotSourceKind(rawValue: colText(stmt, 7) ?? "") ?? .manual,
        createdAt: colText(stmt, 8) ?? ""
      ))
    }
    return items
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

  private func run(_ sql: String, bind: (OpaquePointer) throws -> Void = { _ in }) throws {
    let stmt = try prepare(sql)
    defer { sqlite3_finalize(stmt) }
    try bind(stmt)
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

  private func bindEncrypted(_ stmt: OpaquePointer, _ index: Int32, _ value: String?) throws {
    bindText(stmt, index, try cipher.encryptOptional(value))
  }

  private func bindEncryptedRequired(_ stmt: OpaquePointer, _ index: Int32, _ value: String) throws {
    bindText(stmt, index, try cipher.encrypt(value))
  }

  private func bindEncryptedInt64(_ stmt: OpaquePointer, _ index: Int32, _ value: Int64) throws {
    bindText(stmt, index, try cipher.encryptInt64(value))
  }

  private func bindEncryptedOptionalInt64(_ stmt: OpaquePointer, _ index: Int32, _ value: Int64?) throws {
    bindText(stmt, index, try cipher.encryptOptionalInt64(value))
  }

  private func bindEncryptedInt(_ stmt: OpaquePointer, _ index: Int32, _ value: Int) throws {
    bindText(stmt, index, try cipher.encryptInt(value))
  }

  private func bindEncryptedOptionalInt(_ stmt: OpaquePointer, _ index: Int32, _ value: Int?) throws {
    bindText(stmt, index, try cipher.encryptOptionalInt(value))
  }

  private func colText(_ stmt: OpaquePointer, _ col: Int32) -> String? {
    guard let ptr = sqlite3_column_text(stmt, col) else { return nil }
    return String(cString: ptr)
  }

  private func colDecrypted(_ stmt: OpaquePointer, _ col: Int32) throws -> String {
    guard let raw = colText(stmt, col) else {
      throw StorageError.decryptionFailed
    }
    return try cipher.decrypt(raw)
  }

  private func colDecryptedOptional(_ stmt: OpaquePointer, _ col: Int32) throws -> String? {
    guard let raw = colText(stmt, col) else { return nil }
    return try cipher.decrypt(raw)
  }

  private func colDecryptedInt64(_ stmt: OpaquePointer, _ col: Int32) throws -> Int64 {
    guard let raw = colText(stmt, col) else {
      throw StorageError.decryptionFailed
    }
    return try cipher.decryptInt64(raw)
  }

  private func colDecryptedOptionalInt64(_ stmt: OpaquePointer, _ col: Int32) throws -> Int64? {
    guard let raw = colText(stmt, col) else { return nil }
    return try cipher.decryptInt64(raw)
  }

  private func colDecryptedInt(_ stmt: OpaquePointer, _ col: Int32) throws -> Int {
    guard let raw = colText(stmt, col) else {
      throw StorageError.decryptionFailed
    }
    return try cipher.decryptInt(raw)
  }

  private func colDecryptedOptionalInt(_ stmt: OpaquePointer, _ col: Int32) throws -> Int? {
    guard let raw = colText(stmt, col) else { return nil }
    return try cipher.decryptInt(raw)
  }

  private func colInt64(_ stmt: OpaquePointer, _ col: Int32) -> Int64? {
    if sqlite3_column_type(stmt, col) == SQLITE_NULL { return nil }
    return sqlite3_column_int64(stmt, col)
  }

  // MARK: - Bank Profiles

  public func fetchBankProfiles() throws -> [BankProfile] {
    let stmt = try prepare("""
      SELECT id, name, header_fingerprint, date_column, date_format, description_column,
             amount_column, debit_column, credit_column, sign_convention, skip_rows
      FROM bank_profiles;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [BankProfile] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(BankProfile(
        id: colText(stmt, 0) ?? "",
        name: try colDecrypted(stmt, 1),
        headerFingerprint: try colDecrypted(stmt, 2),
        dateColumn: try colDecrypted(stmt, 3),
        dateFormat: try colDecrypted(stmt, 4),
        descriptionColumn: try colDecrypted(stmt, 5),
        amountColumn: try colDecryptedOptional(stmt, 6),
        debitColumn: try colDecryptedOptional(stmt, 7),
        creditColumn: try colDecryptedOptional(stmt, 8),
        signConvention: SignConvention(rawValue: try colDecrypted(stmt, 9)) ?? .positiveIsInflow,
        skipRows: try colDecryptedInt(stmt, 10)
      ))
    }
    items.sort { $0.name < $1.name }
    return items
  }

  public func findBankProfile(fingerprint: String) throws -> BankProfile? {
    try fetchBankProfiles().first { $0.headerFingerprint == fingerprint }
  }

  public func upsertBankProfile(_ profile: BankProfile) throws {
    try run("""
      INSERT INTO bank_profiles (
        id, name, header_fingerprint, date_column, date_format, description_column,
        amount_column, debit_column, credit_column, sign_convention, skip_rows
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = excluded.name,
        header_fingerprint = excluded.header_fingerprint,
        date_column = excluded.date_column,
        date_format = excluded.date_format,
        description_column = excluded.description_column,
        amount_column = excluded.amount_column,
        debit_column = excluded.debit_column,
        credit_column = excluded.credit_column,
        sign_convention = excluded.sign_convention,
        skip_rows = excluded.skip_rows;
    """) { stmt in
      bindText(stmt, 1, profile.id)
      try bindEncryptedRequired(stmt, 2, profile.name)
      try bindEncryptedRequired(stmt, 3, profile.headerFingerprint)
      try bindEncryptedRequired(stmt, 4, profile.dateColumn)
      try bindEncryptedRequired(stmt, 5, profile.dateFormat)
      try bindEncryptedRequired(stmt, 6, profile.descriptionColumn)
      try bindEncrypted(stmt, 7, profile.amountColumn)
      try bindEncrypted(stmt, 8, profile.debitColumn)
      try bindEncrypted(stmt, 9, profile.creditColumn)
      try bindEncryptedRequired(stmt, 10, profile.signConvention.rawValue)
      try bindEncryptedInt(stmt, 11, profile.skipRows)
    }
  }

  // MARK: - Accounts

  public func fetchAccounts() throws -> [Account] {
    let stmt = try prepare("""
      SELECT id, name, kind, institution, sign_convention, profile_id, created_at
      FROM accounts;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [Account] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(Account(
        id: colText(stmt, 0) ?? "",
        name: try colDecrypted(stmt, 1),
        kind: AccountKind(rawValue: try colDecrypted(stmt, 2)) ?? .checking,
        institution: try colDecrypted(stmt, 3),
        signConvention: SignConvention(rawValue: try colDecrypted(stmt, 4)) ?? .positiveIsInflow,
        profileId: colText(stmt, 5),
        createdAt: try colDecrypted(stmt, 6)
      ))
    }
    items.sort {
      if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
      return $0.name < $1.name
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
      try bindEncryptedRequired(stmt, 2, account.name)
      try bindEncryptedRequired(stmt, 3, account.kind.rawValue)
      try bindEncryptedRequired(stmt, 4, account.institution)
      try bindEncryptedRequired(stmt, 5, account.signConvention.rawValue)
      bindText(stmt, 6, account.profileId)
      try bindEncryptedRequired(stmt, 7, account.createdAt)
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
      FROM import_batches;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [ImportBatch] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(ImportBatch(
        id: colText(stmt, 0) ?? "",
        accountId: colText(stmt, 1) ?? "",
        sourceFilename: try colDecrypted(stmt, 2),
        fileSha256: try colDecrypted(stmt, 3),
        importedAt: try colDecrypted(stmt, 4),
        rowCount: Int(colInt64(stmt, 5) ?? 0),
        duplicateCount: Int(colInt64(stmt, 6) ?? 0),
        skippedCount: Int(colInt64(stmt, 7) ?? 0)
      ))
    }
    items.sort { $0.importedAt > $1.importedAt }
    return items
  }

  public func hasImportedBatch(accountId: String, fileSha256: String) throws -> ImportBatch? {
    try fetchImportBatches().first { $0.accountId == accountId && $0.fileSha256 == fileSha256 }
  }

  private func insertImportBatch(_ batch: ImportBatch) throws {
    try run("""
      INSERT INTO import_batches (id, account_id, source_filename, file_sha256, imported_at, row_count, duplicate_count, skipped_count)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?);
    """) { stmt in
      bindText(stmt, 1, batch.id)
      bindText(stmt, 2, batch.accountId)
      try bindEncryptedRequired(stmt, 3, batch.sourceFilename)
      try bindEncryptedRequired(stmt, 4, batch.fileSha256)
      try bindEncryptedRequired(stmt, 5, batch.importedAt)
      sqlite3_bind_int64(stmt, 6, Int64(batch.rowCount))
      sqlite3_bind_int64(stmt, 7, Int64(batch.duplicateCount))
      sqlite3_bind_int64(stmt, 8, Int64(batch.skippedCount))
    }
  }

  private func insertTransaction(_ tx: Transaction) throws -> Int {
    let stmt = try prepare("""
      INSERT OR IGNORE INTO transactions (
        id, account_id, import_batch_id, posted_date, amount_cents, raw_description,
        clean_merchant, kind, transfer_pair_id, dedupe_key, dedupe_hash, notes, is_reviewed, spend_class_override
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
    """)
    defer { sqlite3_finalize(stmt) }
    bindText(stmt, 1, tx.id)
    bindText(stmt, 2, tx.accountId)
    bindText(stmt, 3, tx.importBatchId)
    try bindEncryptedRequired(stmt, 4, tx.postedDate)
    try bindEncryptedInt64(stmt, 5, tx.amountCents)
    try bindEncryptedRequired(stmt, 6, tx.rawDescription)
    try bindEncryptedRequired(stmt, 7, tx.cleanMerchant)
    try bindEncryptedRequired(stmt, 8, tx.kind.rawValue)
    bindText(stmt, 9, tx.transferPairId)
    try bindEncryptedRequired(stmt, 10, tx.dedupeKey)
    bindText(stmt, 11, cipher.blindIndex(domain: IndexDomain.txDedupe, value: tx.dedupeKey))
    try bindEncrypted(stmt, 12, tx.notes)
    sqlite3_bind_int64(stmt, 13, tx.isReviewed ? 1 : 0)
    try bindEncrypted(stmt, 14, tx.spendClassOverride?.rawValue)

    let rc = sqlite3_step(stmt)
    guard rc == SQLITE_DONE else {
      throw StorageError.stepFailed(currentError())
    }
    return Int(sqlite3_changes(db))
  }

  public func commitImportBatch(_ batch: ImportBatch, transactions: [Transaction]) throws -> Int {
    try inTransaction {
      try insertImportBatch(batch)
      var inserted = 0
      for tx in transactions {
        inserted += try insertTransaction(tx)
      }
      return inserted
    }
  }

  public func deleteImportBatch(id: String) throws {
    try inTransaction {
      // Clear any transfer links pointing to transactions in this batch, restoring fallback kind
      // in Swift since `amount_cents` is encrypted on disk.
      let stmt = try prepare("""
        SELECT id, amount_cents
        FROM transactions
        WHERE transfer_pair_id IN (SELECT id FROM transactions WHERE import_batch_id = ?);
      """)
      defer { sqlite3_finalize(stmt) }
      bindText(stmt, 1, id)
      var toReset: [(id: String, kind: TransactionKind)] = []
      while sqlite3_step(stmt) == SQLITE_ROW {
        let txId = colText(stmt, 0) ?? ""
        let cents = try colDecryptedInt64(stmt, 1)
        toReset.append((txId, cents < 0 ? .expense : .income))
      }
      for row in toReset {
        try run("UPDATE transactions SET transfer_pair_id = NULL, kind = ? WHERE id = ?;") { update in
          try bindEncryptedRequired(update, 1, row.kind.rawValue)
          bindText(update, 2, row.id)
        }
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
             clean_merchant, kind, transfer_pair_id, dedupe_key, notes, is_reviewed, spend_class_override
      FROM transactions;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [Transaction] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(Transaction(
        id: colText(stmt, 0) ?? "",
        accountId: colText(stmt, 1) ?? "",
        importBatchId: colText(stmt, 2) ?? "",
        postedDate: try colDecrypted(stmt, 3),
        amountCents: try colDecryptedInt64(stmt, 4),
        rawDescription: try colDecrypted(stmt, 5),
        cleanMerchant: try colDecrypted(stmt, 6),
        kind: TransactionKind(rawValue: try colDecrypted(stmt, 7)) ?? .expense,
        transferPairId: colText(stmt, 8),
        dedupeKey: try colDecrypted(stmt, 9),
        notes: try colDecryptedOptional(stmt, 10),
        isReviewed: (colInt64(stmt, 11) ?? 0) != 0,
        spendClassOverride: (try colDecryptedOptional(stmt, 12)).flatMap { SpendClass(rawValue: $0) }
      ))
    }
    items.sort {
      if $0.postedDate != $1.postedDate { return $0.postedDate > $1.postedDate }
      return $0.rawDescription < $1.rawDescription
    }
    return items
  }

  public func existingDedupeKeys() throws -> Set<String> {
    let stmt = try prepare("SELECT dedupe_key FROM transactions;")
    defer { sqlite3_finalize(stmt) }
    var keys = Set<String>()
    while sqlite3_step(stmt) == SQLITE_ROW {
      keys.insert(try colDecrypted(stmt, 0))
    }
    return keys
  }

  public func updateTransaction(_ tx: Transaction) throws {
    try run("""
      UPDATE transactions SET
        clean_merchant = ?,
        kind = ?,
        transfer_pair_id = ?,
        notes = ?,
        is_reviewed = ?,
        spend_class_override = ?
      WHERE id = ?;
    """) { stmt in
      try bindEncryptedRequired(stmt, 1, tx.cleanMerchant)
      try bindEncryptedRequired(stmt, 2, tx.kind.rawValue)
      bindText(stmt, 3, tx.transferPairId)
      try bindEncrypted(stmt, 4, tx.notes)
      sqlite3_bind_int64(stmt, 5, tx.isReviewed ? 1 : 0)
      try bindEncrypted(stmt, 6, tx.spendClassOverride?.rawValue)
      bindText(stmt, 7, tx.id)
    }
  }

  public func linkTransferPair(outflowId: String, inflowId: String) throws {
    try inTransaction {
      let transferKind = try cipher.encrypt(TransactionKind.transfer.rawValue)
      try run("""
        UPDATE transactions SET kind = ?, transfer_pair_id = ?, is_reviewed = 1 WHERE id = ?;
      """) { stmt in
        bindText(stmt, 1, transferKind)
        bindText(stmt, 2, inflowId)
        bindText(stmt, 3, outflowId)
      }
      try run("""
        UPDATE transactions SET kind = ?, transfer_pair_id = ?, is_reviewed = 1 WHERE id = ?;
      """) { stmt in
        bindText(stmt, 1, transferKind)
        bindText(stmt, 2, outflowId)
        bindText(stmt, 3, inflowId)
      }
    }
  }

  public func unlinkTransferPair(txId: String) throws {
    try inTransaction {
      let all = try fetchTransactions()
      guard let existing = all.first(where: { $0.id == txId }) else { return }
      let partner = existing.transferPairId.flatMap { pid in all.first(where: { $0.id == pid }) }
      for row in [existing, partner].compactMap({ $0 }) {
        let fallbackKind: TransactionKind = row.amountCents < 0 ? .expense : .income
        try run("UPDATE transactions SET transfer_pair_id = NULL, kind = ? WHERE id = ?;") { stmt in
          try bindEncryptedRequired(stmt, 1, fallbackKind.rawValue)
          bindText(stmt, 2, row.id)
        }
      }
    }
  }

  // MARK: - Rules

  public func fetchRules() throws -> [Rule] {
    let stmt = try prepare("""
      SELECT id, priority, match_type, pattern, account_filter, amount_sign_filter,
             set_merchant, set_kind, set_spend_class
      FROM rules;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [Rule] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(Rule(
        id: colText(stmt, 0) ?? "",
        priority: Int(colInt64(stmt, 1) ?? 100),
        matchType: RuleMatchType(rawValue: try colDecrypted(stmt, 2)) ?? .contains,
        pattern: try colDecrypted(stmt, 3),
        accountFilter: colText(stmt, 4),
        amountSignFilter: (try colDecryptedOptional(stmt, 5)).flatMap { AmountSignFilter(rawValue: $0) },
        setMerchant: try colDecryptedOptional(stmt, 6),
        setKind: (try colDecryptedOptional(stmt, 7)).flatMap { TransactionKind(rawValue: $0) },
        setSpendClass: (try colDecryptedOptional(stmt, 8)).flatMap { SpendClass(rawValue: $0) }
      ))
    }
    items.sort {
      if $0.priority != $1.priority { return $0.priority < $1.priority }
      return $0.pattern < $1.pattern
    }
    return items
  }

  public func upsertRule(_ rule: Rule) throws {
    try run("""
      INSERT INTO rules (
        id, priority, match_type, pattern, account_filter, amount_sign_filter,
        set_merchant, set_kind, set_spend_class
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        priority = excluded.priority,
        match_type = excluded.match_type,
        pattern = excluded.pattern,
        account_filter = excluded.account_filter,
        amount_sign_filter = excluded.amount_sign_filter,
        set_merchant = excluded.set_merchant,
        set_kind = excluded.set_kind,
        set_spend_class = excluded.set_spend_class;
    """) { stmt in
      bindText(stmt, 1, rule.id)
      sqlite3_bind_int64(stmt, 2, Int64(rule.priority))
      try bindEncryptedRequired(stmt, 3, rule.matchType.rawValue)
      try bindEncryptedRequired(stmt, 4, rule.pattern)
      bindText(stmt, 5, rule.accountFilter)
      try bindEncrypted(stmt, 6, rule.amountSignFilter?.rawValue)
      try bindEncrypted(stmt, 7, rule.setMerchant)
      try bindEncrypted(stmt, 8, rule.setKind?.rawValue)
      try bindEncrypted(stmt, 9, rule.setSpendClass?.rawValue)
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

  // MARK: - Amazon Order History

  public func fetchAmazonImportBatches() throws -> [AmazonImportBatch] {
    let stmt = try prepare("""
      SELECT id, source_filename, file_sha256, imported_at, total_rows, inserted_count,
             duplicate_count, collapsed_summary_count, zero_amount_count, skipped_count
      FROM amazon_import_batches;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [AmazonImportBatch] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(AmazonImportBatch(
        id: colText(stmt, 0) ?? "",
        sourceFilename: try colDecrypted(stmt, 1),
        fileSha256: try colDecrypted(stmt, 2),
        importedAt: try colDecrypted(stmt, 3),
        totalRows: Int(colInt64(stmt, 4) ?? 0),
        insertedCount: Int(colInt64(stmt, 5) ?? 0),
        duplicateCount: Int(colInt64(stmt, 6) ?? 0),
        collapsedSummaryCount: Int(colInt64(stmt, 7) ?? 0),
        zeroAmountCount: Int(colInt64(stmt, 8) ?? 0),
        skippedCount: Int(colInt64(stmt, 9) ?? 0)
      ))
    }
    items.sort { $0.importedAt > $1.importedAt }
    return items
  }

  public func hasImportedAmazonBatch(fileSha256: String) throws -> AmazonImportBatch? {
    try fetchAmazonImportBatches().first { $0.fileSha256 == fileSha256 }
  }

  public func fetchAmazonItems() throws -> [AmazonItem] {
    let stmt = try prepare("""
      SELECT raw_id, order_id, line_number, purchased_date, raw_date, amount_cents,
             title, quantity, place, is_summary, is_hidden, import_batch_id
      FROM amazon_items;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [AmazonItem] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(AmazonItem(
        id: try colDecrypted(stmt, 0),
        orderId: try colDecrypted(stmt, 1),
        lineNumber: try colDecryptedOptionalInt(stmt, 2),
        purchasedDate: try colDecrypted(stmt, 3),
        rawDate: try colDecrypted(stmt, 4),
        amountCents: try colDecryptedInt64(stmt, 5),
        title: try colDecrypted(stmt, 6),
        quantity: try colDecryptedOptionalInt(stmt, 7),
        place: try colDecryptedOptional(stmt, 8),
        isSummary: (colInt64(stmt, 9) ?? 0) != 0,
        isHidden: (colInt64(stmt, 10) ?? 0) != 0,
        importBatchId: colText(stmt, 11) ?? ""
      ))
    }
    items.sort {
      if $0.purchasedDate != $1.purchasedDate { return $0.purchasedDate > $1.purchasedDate }
      if $0.orderId != $1.orderId { return $0.orderId > $1.orderId }
      return ($0.lineNumber ?? 0) < ($1.lineNumber ?? 0)
    }
    return items
  }

  private func insertAmazonImportBatch(_ batch: AmazonImportBatch) throws {
    try run("""
      INSERT INTO amazon_import_batches (
        id, source_filename, file_sha256, imported_at, total_rows, inserted_count,
        duplicate_count, collapsed_summary_count, zero_amount_count, skipped_count
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
    """) { stmt in
      bindText(stmt, 1, batch.id)
      try bindEncryptedRequired(stmt, 2, batch.sourceFilename)
      try bindEncryptedRequired(stmt, 3, batch.fileSha256)
      try bindEncryptedRequired(stmt, 4, batch.importedAt)
      sqlite3_bind_int64(stmt, 5, Int64(batch.totalRows))
      sqlite3_bind_int64(stmt, 6, Int64(batch.insertedCount))
      sqlite3_bind_int64(stmt, 7, Int64(batch.duplicateCount))
      sqlite3_bind_int64(stmt, 8, Int64(batch.collapsedSummaryCount))
      sqlite3_bind_int64(stmt, 9, Int64(batch.zeroAmountCount))
      sqlite3_bind_int64(stmt, 10, Int64(batch.skippedCount))
    }
  }

  private func insertAmazonItem(_ item: AmazonItem) throws -> Int {
    let stmt = try prepare("""
      INSERT OR IGNORE INTO amazon_items (
        id, raw_id, order_id, order_id_hash, line_number, purchased_date, raw_date, amount_cents,
        title, quantity, place, is_summary, is_hidden, import_batch_id
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
    """)
    defer { sqlite3_finalize(stmt) }
    bindText(stmt, 1, cipher.blindIndex(domain: IndexDomain.amazonItemId, value: item.id))
    try bindEncryptedRequired(stmt, 2, item.id)
    try bindEncryptedRequired(stmt, 3, item.orderId)
    bindText(stmt, 4, cipher.blindIndex(domain: IndexDomain.amazonOrderId, value: item.orderId))
    try bindEncryptedOptionalInt(stmt, 5, item.lineNumber)
    try bindEncryptedRequired(stmt, 6, item.purchasedDate)
    try bindEncryptedRequired(stmt, 7, item.rawDate)
    try bindEncryptedInt64(stmt, 8, item.amountCents)
    try bindEncryptedRequired(stmt, 9, item.title)
    try bindEncryptedOptionalInt(stmt, 10, item.quantity)
    try bindEncrypted(stmt, 11, item.place)
    sqlite3_bind_int64(stmt, 12, item.isSummary ? 1 : 0)
    sqlite3_bind_int64(stmt, 13, item.isHidden ? 1 : 0)
    bindText(stmt, 14, item.importBatchId)

    let rc = sqlite3_step(stmt)
    guard rc == SQLITE_DONE else {
      throw StorageError.stepFailed(currentError())
    }
    return Int(sqlite3_changes(db))
  }

  public func commitAmazonImport(
    batch: AmazonImportBatch,
    items: [AmazonItem],
    itemizedOrderIds: Set<String>
  ) throws -> (batch: AmazonImportBatch, removedSummaryCount: Int) {
    try inTransaction {
      // Create batch record first (foreign key target for amazon_items).
      var initialBatch = batch
      initialBatch.insertedCount = 0
      initialBatch.duplicateCount = 0
      try insertAmazonImportBatch(initialBatch)

      // If a newer export supplies itemized rows for a previously summary-only order, replace the old summary row.
      var removedSummaries = 0
      for orderId in itemizedOrderIds {
        let orderHash = cipher.blindIndex(domain: IndexDomain.amazonOrderId, value: orderId)
        let stmt = try prepare("DELETE FROM amazon_items WHERE order_id_hash = ? AND is_summary = 1;")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, 1, orderHash)
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE else {
          throw StorageError.stepFailed(currentError())
        }
        removedSummaries += Int(sqlite3_changes(db))
      }

      // Skip inserting summary-only rows if itemized rows already exist in the DB for that order.
      let existingItemizedOrderHashes = try fetchItemizedAmazonOrderHashes()

      var inserted = 0
      var duplicates = 0
      for item in items {
        let orderHash = cipher.blindIndex(domain: IndexDomain.amazonOrderId, value: item.orderId)
        if item.isSummary && existingItemizedOrderHashes.contains(orderHash) {
          removedSummaries += 1
          continue
        }
        let changed = try insertAmazonItem(item)
        if changed > 0 {
          inserted += changed
        } else {
          duplicates += 1
        }
      }

      var finalBatch = batch
      finalBatch.insertedCount = inserted
      finalBatch.duplicateCount = duplicates
      finalBatch.collapsedSummaryCount = batch.collapsedSummaryCount + removedSummaries

      try run("""
        UPDATE amazon_import_batches
        SET inserted_count = ?, duplicate_count = ?, collapsed_summary_count = ?
        WHERE id = ?;
      """) { stmt in
        sqlite3_bind_int64(stmt, 1, Int64(finalBatch.insertedCount))
        sqlite3_bind_int64(stmt, 2, Int64(finalBatch.duplicateCount))
        sqlite3_bind_int64(stmt, 3, Int64(finalBatch.collapsedSummaryCount))
        bindText(stmt, 4, finalBatch.id)
      }

      return (finalBatch, removedSummaries)
    }
  }

  private func fetchItemizedAmazonOrderHashes() throws -> Set<String> {
    let stmt = try prepare("SELECT DISTINCT order_id_hash FROM amazon_items WHERE is_summary = 0;")
    defer { sqlite3_finalize(stmt) }
    var hashes = Set<String>()
    while sqlite3_step(stmt) == SQLITE_ROW {
      if let hash = colText(stmt, 0) {
        hashes.insert(hash)
      }
    }
    return hashes
  }

  public func deleteAmazonImportBatch(id: String) throws {
    try run("DELETE FROM amazon_import_batches WHERE id = ?;") { stmt in
      bindText(stmt, 1, id)
    }
  }

  // MARK: - Account Balance Snapshots

  public func fetchAccountSnapshots() throws -> [AccountSnapshot] {
    let stmt = try prepare("""
      SELECT id, account_id, as_of_date, balance_cents, cash_cents, investment_cents,
             source_filename, source_kind, created_at
      FROM account_snapshots;
    """)
    defer { sqlite3_finalize(stmt) }
    var items: [AccountSnapshot] = []
    while sqlite3_step(stmt) == SQLITE_ROW {
      items.append(AccountSnapshot(
        id: colText(stmt, 0) ?? "",
        accountId: colText(stmt, 1) ?? "",
        asOfDate: try colDecrypted(stmt, 2),
        balanceCents: try colDecryptedInt64(stmt, 3),
        cashCents: try colDecryptedOptionalInt64(stmt, 4),
        investmentCents: try colDecryptedOptionalInt64(stmt, 5),
        sourceFilename: try colDecryptedOptional(stmt, 6),
        sourceKind: SnapshotSourceKind(rawValue: try colDecrypted(stmt, 7)) ?? .manual,
        createdAt: try colDecrypted(stmt, 8)
      ))
    }
    items.sort {
      if $0.asOfDate != $1.asOfDate { return $0.asOfDate < $1.asOfDate }
      return $0.createdAt < $1.createdAt
    }
    return items
  }

  public func upsertAccountSnapshot(_ snapshot: AccountSnapshot) throws {
    let composite = "\(snapshot.accountId)|\(snapshot.asOfDate)|\(snapshot.sourceKind.rawValue)"
    let snapshotKey = cipher.blindIndex(domain: IndexDomain.snapshotKey, value: composite)
    try run("""
      INSERT INTO account_snapshots (
        id, account_id, snapshot_key, as_of_date, balance_cents, cash_cents, investment_cents,
        source_filename, source_kind, created_at
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(snapshot_key) DO UPDATE SET
        balance_cents = excluded.balance_cents,
        cash_cents = excluded.cash_cents,
        investment_cents = excluded.investment_cents,
        source_filename = excluded.source_filename,
        created_at = excluded.created_at;
    """) { stmt in
      bindText(stmt, 1, snapshot.id)
      bindText(stmt, 2, snapshot.accountId)
      bindText(stmt, 3, snapshotKey)
      try bindEncryptedRequired(stmt, 4, snapshot.asOfDate)
      try bindEncryptedInt64(stmt, 5, snapshot.balanceCents)
      try bindEncryptedOptionalInt64(stmt, 6, snapshot.cashCents)
      try bindEncryptedOptionalInt64(stmt, 7, snapshot.investmentCents)
      try bindEncrypted(stmt, 8, snapshot.sourceFilename)
      try bindEncryptedRequired(stmt, 9, snapshot.sourceKind.rawValue)
      try bindEncryptedRequired(stmt, 10, snapshot.createdAt)
    }
  }

  public func deleteAccountSnapshot(id: String) throws {
    try run("DELETE FROM account_snapshots WHERE id = ?;") { stmt in
      bindText(stmt, 1, id)
    }
  }

  // MARK: - Maintenance

  public func wipeAllData() throws {
    try inTransaction {
      try exec("DELETE FROM account_snapshots;")
      try exec("DELETE FROM amazon_items;")
      try exec("DELETE FROM amazon_import_batches;")
      try exec("DELETE FROM transactions;")
      try exec("DELETE FROM import_batches;")
      try exec("DELETE FROM accounts;")
      try exec("DELETE FROM bank_profiles;")
      try exec("DELETE FROM rules;")
    }
    try exec("VACUUM;")
    if databaseURL != nil {
      try exec("PRAGMA wal_checkpoint(TRUNCATE);")
      restrictFilePermissions()
    }
  }
}
