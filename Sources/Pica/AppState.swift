import AppKit
import Foundation
import Observation
import PicaCore
import SwiftUI
import UniformTypeIdentifiers

enum SidebarSection: String, CaseIterable, Identifiable {
  case overview
  case balances
  case flows
  case spending
  case recurring
  case amazon
  case ledger
  case triage
  case settings

  var id: String { rawValue }

  var isSecondary: Bool {
    switch self {
    case .ledger, .triage, .settings: return true
    default: return false
    }
  }

  static var primarySections: [SidebarSection] {
    allCases.filter { !$0.isSecondary }
  }

  static var secondarySections: [SidebarSection] {
    allCases.filter { $0.isSecondary }
  }

  var title: String {
    switch self {
    case .overview: return "Overview"
    case .balances: return "Balances"
    case .flows: return "Flows"
    case .spending: return "Spending"
    case .recurring: return "Recurring"
    case .amazon: return "Amazon"
    case .ledger: return "Ledger"
    case .triage: return "Triage"
    case .settings: return "Rules & Imports"
    }
  }

  var systemImage: String {
    switch self {
    case .overview: return "chart.line.uptrend.xyaxis"
    case .balances: return "chart.xyaxis.line"
    case .flows: return "arrow.triangle.branch"
    case .spending: return "chart.pie"
    case .recurring: return "repeat"
    case .amazon: return "shippingbox"
    case .ledger: return "list.bullet.rectangle"
    case .triage: return "tray.full"
    case .settings: return "slider.horizontal.3"
    }
  }
}

struct PendingBalanceImport: Identifiable {
  let id = UUID()
  let url: URL
  let data: Data
  let preview: BalanceSnapshotPreview
}

struct PendingStatementPDF: Identifiable {
  let id = UUID()
  let url: URL
  let data: Data
  let preview: StatementPDFPreview
}

struct PendingCSVImport: Identifiable {
  let id = UUID()
  let url: URL
  let data: Data
  var preview: ImportPreviewResult
}

struct PendingAmazonImport: Identifiable {
  let id = UUID()
  let url: URL
  let data: Data
  var preview: AmazonImportPreview
}

@MainActor
@Observable
final class AppState {
  private let store: SQLiteStore?

  var selectedSection: SidebarSection = .overview
  var selectedYear: String = "" // "" means All Years
  var selectedMonth: String = "" // "" means All Months
  var selectedCategoryFilter: String? = nil
  var searchQuery: String = ""
  var accountFilter: String = "" // "" means All Accounts
  var privacyMode: Bool = false

  var accounts: [Account] = []
  var categories: [Category] = []
  var transactions: [Transaction] = []
  var rules: [Rule] = []
  var batches: [ImportBatch] = []
  var profiles: [BankProfile] = []
  var amazonItems: [AmazonItem] = []
  var amazonBatches: [AmazonImportBatch] = []
  var snapshots: [AccountSnapshot] = []

  var dismissedTransferPairIds: Set<String> = []
  var pendingImport: PendingCSVImport?
  var pendingAmazonImport: PendingAmazonImport?
  var pendingBalanceImport: PendingBalanceImport?
  var pendingStatementPDF: PendingStatementPDF?
  var statusMessage: String?
  var toastActionLabel: String?
  var toastAction: (() -> Void)?
  var errorTitle: String = "Something went wrong"
  var errorMessage: String?
  var isDraggingFile: Bool = false
  var isParsingPDF: Bool = false
  var parsingPDFFilename: String = ""
  var showSidebar: Bool = true
  var showShortcutsSheet: Bool = false

  init() {
    do {
      let dbURL = try SQLiteStore.defaultDatabaseURL(appName: "Pica")
      let sqlite = try SQLiteStore(url: dbURL)
      self.store = sqlite
      reload()
    } catch {
      self.store = nil
      self.errorMessage = error.localizedDescription
    }
  }

  var databaseURL: URL? {
    store?.databaseURL
  }

  // MARK: - Reload

  func reload() {
    guard let store else { return }
    do {
      accounts = try store.fetchAccounts()
      categories = try store.fetchCategories()
      transactions = try store.fetchTransactions()
      rules = try store.fetchRules()
      batches = try store.fetchImportBatches()
      profiles = try store.fetchBankProfiles()
      amazonItems = try store.fetchAmazonItems()
      amazonBatches = try store.fetchAmazonImportBatches()
      snapshots = try store.fetchAccountSnapshots()

      if !selectedYear.isEmpty && !availableYears.contains(selectedYear) {
        selectedYear = ""
      }
      if !selectedMonth.isEmpty && !availableMonths.contains(selectedMonth) {
        selectedMonth = ""
      }
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  // MARK: - Computed Analytics

  var availableYears: [String] {
    Array(Set(transactions.map { String($0.postedDate.prefix(4)) })).sorted(by: >)
  }

  var availableMonths: [String] {
    let all = LedgerEngine.availableMonths(transactions: transactions)
    guard !selectedYear.isEmpty else { return all }
    return all.filter { $0.hasPrefix("\(selectedYear)-") }
  }

  var scopedTransactions: [Transaction] {
    transactions.filter { tx in
      if !accountFilter.isEmpty && tx.accountId != accountFilter {
        return false
      }
      if !selectedYear.isEmpty && !tx.postedDate.hasPrefix("\(selectedYear)-") {
        return false
      }
      if !selectedMonth.isEmpty && tx.yearMonth != selectedMonth {
        return false
      }
      return true
    }
  }

  var accountFilteredTransactions: [Transaction] {
    transactions.filter { tx in
      if !accountFilter.isEmpty && tx.accountId != accountFilter {
        return false
      }
      if !selectedYear.isEmpty && !tx.postedDate.hasPrefix("\(selectedYear)-") {
        return false
      }
      return true
    }
  }

  var monthlyCashFlow: [MonthlyCashFlowPoint] {
    LedgerEngine.monthlyCashFlow(transactions: accountFilteredTransactions)
  }

  var monthlyTrends: [MonthlyTrendPoint] {
    LedgerEngine.monthlyTrendSeries(transactions: accountFilteredTransactions, rollingWindow: 3)
  }

  var balanceTrendSeries: [BalanceTrendPoint] {
    let scopedAccounts = accountFilter.isEmpty
      ? accounts
      : accounts.filter { $0.id == accountFilter }
    return BalanceSnapshotEngine.buildTrendSeries(snapshots: snapshots, accounts: scopedAccounts)
  }

  var latestAccountBalances: [AccountLatestBalance] {
    BalanceSnapshotEngine.latestBalances(snapshots: snapshots, accounts: accounts)
  }

  var cumulativeAccountFlows: [AccountFlowPoint] {
    let scopedAccounts = accountFilter.isEmpty
      ? accounts
      : accounts.filter { $0.id == accountFilter }
    let txs = selectedYear.isEmpty
      ? transactions
      : transactions.filter { $0.postedDate.hasPrefix("\(selectedYear)-") }
    return BalanceSnapshotEngine.cumulativeFlowSeries(transactions: txs, accounts: scopedAccounts)
  }

  var moneyFlowSummary: MoneyFlowSummary {
    LedgerEngine.moneyFlowSummary(
      transactions: accountFilteredTransactions,
      accounts: accounts,
      categories: categories,
      yearMonth: selectedMonth.isEmpty ? nil : selectedMonth
    )
  }

  var activeMonthVariance: MonthVariance? {
    let targetMonth = selectedMonth.isEmpty ? availableMonths.first : selectedMonth
    guard let targetMonth, !targetMonth.isEmpty else { return nil }
    return LedgerEngine.monthVariance(
      transactions: accountFilteredTransactions,
      yearMonth: targetMonth,
      accounts: accounts,
      maxDrivers: 5
    )
  }

  var highConfidenceTransferCount: Int {
    transferCandidates.filter { $0.confidence >= 0.85 }.count
  }

  var totalIncomeCents: Int64 {
    LedgerEngine.monthlyCashFlow(transactions: scopedTransactions)
      .reduce(0) { $0 + $1.incomeCents }
  }

  var totalExpenseCents: Int64 {
    LedgerEngine.monthlyCashFlow(transactions: scopedTransactions)
      .reduce(0) { $0 + $1.expenseCents }
  }

  var netCashFlowCents: Int64 {
    totalIncomeCents - totalExpenseCents
  }

  var savingsRate: Double? {
    guard totalIncomeCents > 0 else { return nil }
    return Double(netCashFlowCents) / Double(totalIncomeCents)
  }

  var categoryBreakdown: [CategorySpend] {
    LedgerEngine.categoryBreakdown(
      transactions: accountFilteredTransactions,
      categories: categories,
      yearMonth: selectedMonth.isEmpty ? nil : selectedMonth
    )
  }

  var recurringSeries: [RecurringSeries] {
    LedgerEngine.detectRecurringSeries(transactions: accountFilteredTransactions)
  }

  var transferCandidates: [TransferCandidate] {
    LedgerEngine.detectTransferCandidates(transactions: transactions)
      .filter { !dismissedTransferPairIds.contains($0.id) }
  }

  var uncategorizedTransactions: [Transaction] {
    transactions.filter { tx in
      tx.categoryId == nil && tx.kind != .transfer && tx.kind != .ignored
    }
  }

  var triageBadgeCount: Int {
    transferCandidates.count + uncategorizedTransactions.count
  }

  var categoryMap: [String: Category] {
    Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
  }

  var accountMap: [String: Account] {
    Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
  }

  // MARK: - Actions

  func showToast(_ message: String, actionLabel: String? = nil, action: (() -> Void)? = nil) {
    statusMessage = message
    toastActionLabel = actionLabel
    toastAction = action
    let delaySeconds: Double = action != nil ? 6.0 : 3.5
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(delaySeconds))
      if self.statusMessage == message {
        self.statusMessage = nil
        self.toastActionLabel = nil
        self.toastAction = nil
      }
    }
  }

  func dismissToast() {
    statusMessage = nil
    toastActionLabel = nil
    toastAction = nil
  }

  func setError(_ error: Error, title: String) {
    errorTitle = title
    errorMessage = error.localizedDescription
  }

  func presentCSVImporter() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.commaSeparatedText, .plainText, .pdf]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    panel.message = "Choose a bank CSV, Fidelity Balances CSV, Amazon CSV, or PDF statement. It stays strictly on your Mac."
    if panel.runModal() == .OK, let url = panel.url {
      openCSV(url: url)
    }
  }

  func openCSV(url: URL) {
    let didAccess = url.startAccessingSecurityScopedResource()
    defer {
      if didAccess { url.stopAccessingSecurityScopedResource() }
    }
    do {
      let data = try Data(contentsOf: url)
      if StatementPDFParser.isPDF(url: url, data: data) {
        let filename = url.lastPathComponent
        isParsingPDF = true
        parsingPDFFilename = filename
        Task.detached(priority: .userInitiated) {
          do {
            let pdfPreview = try StatementPDFParser.parse(
              data: data,
              sourceFilename: filename
            )
            await MainActor.run {
              self.isParsingPDF = false
              self.parsingPDFFilename = ""
              self.pendingStatementPDF = PendingStatementPDF(
                url: url,
                data: data,
                preview: pdfPreview
              )
            }
          } catch {
            await MainActor.run {
              self.isParsingPDF = false
              self.parsingPDFFilename = ""
              self.errorMessage = "Could not read \(filename): \(error.localizedDescription)"
            }
          }
        }
        return
      }
      if BalanceSnapshotEngine.isFidelityBalancesCSV(data: data) {
        let preview = try BalanceSnapshotEngine.previewFidelityBalances(
          data: data,
          sourceFilename: url.lastPathComponent
        )
        pendingBalanceImport = PendingBalanceImport(
          url: url,
          data: data,
          preview: preview
        )
        return
      }
      if let parsedHeaders = try? CSVParser.parse(data: data).headers,
         AmazonHistoryEngine.isAmazonHistoryCSV(headers: parsedHeaders) {
        let amazonPreview = try AmazonHistoryEngine.previewCSV(
          data: data,
          sourceFilename: url.lastPathComponent
        )
        pendingAmazonImport = PendingAmazonImport(
          url: url,
          data: data,
          preview: amazonPreview
        )
        return
      }
      let preview = try LedgerEngine.previewCSV(
        data: data,
        sourceFilename: url.lastPathComponent,
        accountKind: .checking,
        existingProfiles: profiles,
        skipRows: 0
      )
      pendingImport = PendingCSVImport(url: url, data: data, preview: preview)
    } catch {
      errorMessage = "Could not read \(url.lastPathComponent): \(error.localizedDescription)"
    }
  }

  func completeAmazonImport() {
    guard let store, let pending = pendingAmazonImport else { return }
    do {
      let outcome = try AmazonHistoryEngine.importCSV(
        data: pending.data,
        sourceFilename: pending.url.lastPathComponent,
        store: store
      )
      pendingAmazonImport = nil
      reload()
      selectedSection = .amazon
      if outcome.alreadyImportedFile {
        showToast("Already imported \(pending.url.lastPathComponent) — skipped duplicate file.")
      } else {
        let collapsedNote = outcome.collapsedSummaryCount > 0
          ? ", \(outcome.collapsedSummaryCount) overlapping summary rows collapsed"
          : ""
        showToast("Imported \(outcome.insertedCount) Amazon items (\(outcome.duplicateCount) duplicates\(collapsedNote)).")
      }
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func undoAmazonImportBatch(id: String) {
    guard let store else { return }
    do {
      try store.deleteAmazonImportBatch(id: id)
      reload()
      showToast("Undid Amazon import batch.")
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func rePreviewPendingImport(skipRows: Int, accountKind: AccountKind) {
    guard var pending = pendingImport else { return }
    do {
      let updated = try LedgerEngine.previewCSV(
        data: pending.data,
        sourceFilename: pending.url.lastPathComponent,
        accountKind: accountKind,
        existingProfiles: profiles,
        skipRows: skipRows
      )
      pending.preview = updated
      pendingImport = pending
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func completeImport(account: Account, profile: BankProfile, saveProfile: Bool) {
    guard let store, let pending = pendingImport else { return }
    do {
      try store.upsertAccount(account)
      let profileToUse = profile
      if saveProfile {
        try store.upsertBankProfile(profileToUse)
        var linkedAccount = account
        linkedAccount.profileId = profileToUse.id
        linkedAccount.signConvention = profileToUse.signConvention
        try store.upsertAccount(linkedAccount)
      }
      let outcome = try LedgerEngine.importCSV(
        data: pending.data,
        sourceFilename: pending.url.lastPathComponent,
        account: account,
        profile: profileToUse,
        store: store
      )
      let autoLinked = outcome.alreadyImportedFile
        ? 0
        : ((try? LedgerEngine.autoLinkHighConfidenceTransfers(store: store)) ?? 0)
      pendingImport = nil
      reload()
      if outcome.alreadyImportedFile {
        showToast("Already imported \(pending.url.lastPathComponent) — skipped duplicate file.")
      } else {
        let transferNote = autoLinked > 0 ? " · auto-linked \(autoLinked) transfer\(autoLinked == 1 ? "" : "s")" : ""
        showToast("Imported \(outcome.insertedCount) rows (\(outcome.duplicateCount) duplicates, \(outcome.skippedCount) skipped)\(transferNote).")
      }
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func completeBalanceImport(account: Account, preview: BalanceSnapshotPreview) {
    guard let store else { return }
    do {
      try store.upsertAccount(account)
      try store.upsertAccountSnapshot(AccountSnapshot(
        accountId: account.id,
        asOfDate: preview.asOfDate,
        balanceCents: preview.totalBalanceCents,
        cashCents: preview.cashCents,
        investmentCents: preview.investmentCents,
        sourceFilename: preview.sourceFilename,
        sourceKind: .fidelityBalances
      ))
      pendingBalanceImport = nil
      reload()
      selectedSection = .balances
      showToast("Saved \(account.name) balance snapshot for \(DateHelpers.shortDateLabel(preview.asOfDate)).")
    } catch {
      setError(error, title: "Couldn’t save balance snapshot")
    }
  }

  func completeStatementPDFMultiImport(
    entries: [(account: Account, balanceCents: Int64)],
    asOfDate: String,
    sourceFilename: String
  ) {
    guard let store, !entries.isEmpty else { return }
    do {
      for entry in entries {
        try store.upsertAccount(entry.account)
        try store.upsertAccountSnapshot(AccountSnapshot(
          accountId: entry.account.id,
          asOfDate: asOfDate,
          balanceCents: entry.balanceCents,
          sourceFilename: sourceFilename,
          sourceKind: .pdfStatement
        ))
      }
      pendingStatementPDF = nil
      reload()
      selectedSection = .balances
      let label = entries.count == 1
        ? "Saved \(entries[0].account.name) balance for \(DateHelpers.shortDateLabel(asOfDate))."
        : "Saved \(entries.count) account balances from \(sourceFilename) for \(DateHelpers.shortDateLabel(asOfDate))."
      showToast(label)
    } catch {
      setError(error, title: "Couldn’t save statement balances")
    }
  }

  func recordManualSnapshot(
    accountId: String,
    asOfDate: String,
    balanceCents: Int64,
    cashCents: Int64? = nil,
    investmentCents: Int64? = nil
  ) {
    guard let store else { return }
    do {
      try store.upsertAccountSnapshot(AccountSnapshot(
        accountId: accountId,
        asOfDate: asOfDate,
        balanceCents: balanceCents,
        cashCents: cashCents,
        investmentCents: investmentCents,
        sourceKind: .manual
      ))
      reload()
      showToast("Recorded balance snapshot for \(DateHelpers.shortDateLabel(asOfDate)).")
    } catch {
      setError(error, title: "Couldn’t save balance snapshot")
    }
  }

  func deleteSnapshot(id: String) {
    guard let store else { return }
    do {
      try store.deleteAccountSnapshot(id: id)
      reload()
      showToast("Removed balance snapshot.")
    } catch {
      setError(error, title: "Couldn’t delete snapshot")
    }
  }

  func autoLinkTransfers() {
    guard let store else { return }
    do {
      let linked = try LedgerEngine.autoLinkHighConfidenceTransfers(store: store)
      reload()
      if linked == 0 {
        showToast("No high-confidence transfer pairs found.")
      } else {
        showToast("Auto-linked \(linked) internal transfer pair\(linked == 1 ? "" : "s").")
      }
    } catch {
      setError(error, title: "Couldn’t link transfers")
    }
  }

  func loadSampleData() {
    guard let store else { return }
    do {
      try SampleData.loadInto(store: store)
      reload()
      showToast("Loaded 6 months of fictional sample data.")
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func updateTransaction(_ tx: Transaction) {
    guard let store else { return }
    do {
      try store.updateTransaction(tx)
      reload()
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func categorizeTransaction(
    _ tx: Transaction,
    categoryId: String?,
    merchantOverride: String? = nil,
    createRulePattern: String? = nil
  ) {
    guard let store else { return }
    do {
      var updated = tx
      updated.categoryId = categoryId
      updated.isReviewed = true
      if let merchant = merchantOverride?.trimmingCharacters(in: .whitespacesAndNewlines), !merchant.isEmpty {
        updated.cleanMerchant = merchant
      }
      try store.updateTransaction(updated)

      if let pattern = createRulePattern?.trimmingCharacters(in: .whitespacesAndNewlines),
         !pattern.isEmpty,
         let categoryId {
        let rule = Rule(
          priority: 50,
          matchType: .contains,
          pattern: pattern,
          setMerchant: merchantOverride?.isEmpty == false ? merchantOverride : updated.cleanMerchant,
          setCategoryId: categoryId
        )
        try store.upsertRule(rule)
        // Re-apply immediately to matching uncategorized rows
        let current = try store.fetchTransactions()
        for changed in LedgerEngine.reapplyRules(transactions: current, rules: try store.fetchRules()) {
          try store.updateTransaction(changed)
        }
      }
      reload()
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func ignoreTransaction(_ tx: Transaction) {
    var updated = tx
    updated.kind = .ignored
    updated.isReviewed = true
    updateTransaction(updated)
  }

  func linkTransfer(_ candidate: TransferCandidate) {
    guard let store else { return }
    do {
      try store.linkTransferPair(outflowId: candidate.outflowTx.id, inflowId: candidate.inflowTx.id)
      reload()
      showToast("Linked transfer pair.")
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func dismissTransfer(_ candidate: TransferCandidate) {
    dismissedTransferPairIds.insert(candidate.id)
  }

  func addRule(_ rule: Rule) {
    guard let store else { return }
    do {
      try store.upsertRule(rule)
      let changed = LedgerEngine.reapplyRules(transactions: try store.fetchTransactions(), rules: try store.fetchRules())
      for tx in changed {
        try store.updateTransaction(tx)
      }
      reload()
      showToast("Saved rule — updated \(changed.count) unreviewed rows.")
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func deleteRule(id: String) {
    guard let store else { return }
    let deleted = rules.first { $0.id == id }
    do {
      try store.deleteRule(id: id)
      reload()
      if let deleted {
        showToast("Deleted rule “\(deleted.pattern)”", actionLabel: "Undo") { [weak self] in
          self?.addRule(deleted)
        }
      }
    } catch {
      setError(error, title: "Couldn’t delete rule")
    }
  }

  func rerunAllRules(includeReviewed: Bool = false) {
    guard let store else { return }
    do {
      let changed = LedgerEngine.reapplyRules(
        transactions: try store.fetchTransactions(),
        rules: try store.fetchRules(),
        includeReviewed: includeReviewed
      )
      for tx in changed {
        try store.updateTransaction(tx)
      }
      reload()
      showToast("Applied rules to \(changed.count) transactions.")
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func undoImportBatch(id: String) {
    guard let store else { return }
    do {
      try store.deleteImportBatch(id: id)
      reload()
      showToast("Undid import batch.")
    } catch {
      setError(error, title: "Couldn’t undo import")
    }
  }

  func addAccount(name: String, kind: AccountKind, institution: String, signConvention: SignConvention) {
    guard let store else { return }
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    do {
      let account = Account(name: trimmed, kind: kind, institution: institution, signConvention: signConvention)
      try store.upsertAccount(account)
      reload()
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func updateAccount(_ account: Account) {
    guard let store else { return }
    let trimmedName = account.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedName.isEmpty else { return }
    var updated = account
    updated.name = trimmedName
    updated.institution = account.institution.trimmingCharacters(in: .whitespacesAndNewlines)
    do {
      try store.upsertAccount(updated)
      reload()
      showToast("Updated account “\(updated.name)”.")
    } catch {
      setError(error, title: "Couldn’t update account")
    }
  }

  func deleteAccount(id: String) {
    guard let store else { return }
    do {
      try store.deleteAccount(id: id)
      if accountFilter == id { accountFilter = "" }
      reload()
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  func exportRulesJSON() {
    guard let store else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = "pica-rules.json"
    if panel.runModal() == .OK, let url = panel.url {
      do {
        let data = try store.exportRulesJSON()
        try data.write(to: url)
        showToast("Exported rules to \(url.lastPathComponent).")
      } catch {
        errorMessage = error.localizedDescription
      }
    }
  }

  func importRulesJSON() {
    guard let store else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.allowsMultipleSelection = false
    if panel.runModal() == .OK, let url = panel.url {
      let didAccess = url.startAccessingSecurityScopedResource()
      defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
      do {
        let data = try Data(contentsOf: url)
        let count = try store.importRulesJSON(data)
        reload()
        showToast("Imported \(count) rules.")
      } catch {
        errorMessage = error.localizedDescription
      }
    }
  }

  func revealDataFolder() {
    guard let url = store?.databaseURL?.deletingLastPathComponent() else { return }
    NSWorkspace.shared.open(url)
  }

  func wipeAllData() {
    guard let store else { return }
    do {
      try store.wipeAllData()
      dismissedTransferPairIds.removeAll()
      selectedYear = ""
      selectedMonth = ""
      selectedCategoryFilter = nil
      accountFilter = ""
      reload()
      showToast("All local data wiped.")
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}
