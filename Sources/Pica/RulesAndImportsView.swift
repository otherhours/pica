import PicaCore
import SwiftUI

struct RulesAndImportsView: View {
  @Bindable var state: AppState

  @State private var newPattern = ""
  @State private var newMerchant = ""
  @State private var newCategoryId = "cat-groceries"
  @State private var newMatchType: RuleMatchType = .contains

  @State private var newAccountName = ""
  @State private var newAccountKind: AccountKind = .checking
  @State private var showWipeConfirm = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        // Local Data & Privacy Card
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Label("Local-Only Storage", systemImage: "lock.shield.fill")
              .font(.headline)
              .foregroundStyle(AppTheme.incomeColor)
            Spacer()
            Button("Reveal Data Folder") {
              state.revealDataFolder()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button("Wipe All Data", role: .destructive) {
              showWipeConfirm = true
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
          }
          Text(state.databaseURL?.path ?? "In-memory")
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
        }
        .padding(18)
        .cardSurface()

        // Merchant Rules
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Text("Merchant Rules")
              .font(.headline)
            Spacer()
            Button("Import JSON") { state.importRulesJSON() }
              .buttonStyle(.bordered)
              .controlSize(.small)
            Button("Export JSON") { state.exportRulesJSON() }
              .buttonStyle(.bordered)
              .controlSize(.small)
            Button("Re-run Rules") { state.rerunAllRules(includeReviewed: false) }
              .buttonStyle(.bordered)
              .controlSize(.small)
          }

          HStack(spacing: 10) {
            Picker("", selection: $newMatchType) {
              ForEach(RuleMatchType.allCases) { t in Text(t.label).tag(t) }
            }
            .labelsHidden()
            .frame(width: 110)

            TextField("Pattern (e.g. TRADER JOE)", text: $newPattern)
              .textFieldStyle(.roundedBorder)
            TextField("Clean merchant (optional)", text: $newMerchant)
              .textFieldStyle(.roundedBorder)
            Picker("", selection: $newCategoryId) {
              ForEach(state.categories) { cat in Text(cat.name).tag(cat.id) }
            }
            .labelsHidden()
            .frame(width: 160)
            Button("Add Rule") {
              let pattern = newPattern.trimmingCharacters(in: .whitespacesAndNewlines)
              guard !pattern.isEmpty else { return }
              state.addRule(Rule(
                priority: 50,
                matchType: newMatchType,
                pattern: pattern,
                setMerchant: newMerchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : newMerchant,
                setCategoryId: newCategoryId
              ))
              newPattern = ""
              newMerchant = ""
            }
            .buttonStyle(.borderedProminent)
            .disabled(newPattern.trimmingCharacters(in: .whitespaces).isEmpty)
          }

          Divider()

          if state.rules.isEmpty {
            Text("No rules yet. Categorize items in Triage or add rules above.")
              .font(.callout)
              .foregroundStyle(.secondary)
          } else {
            ForEach(state.rules) { rule in
              HStack {
                Text(rule.matchType.label)
                  .font(.caption2.weight(.medium))
                  .padding(.horizontal, 6)
                  .padding(.vertical, 2)
                  .background(Capsule().fill(Color.primary.opacity(0.06)))
                Text(rule.pattern)
                  .font(.callout.monospaced())
                Image(systemName: "arrow.right")
                  .font(.caption)
                  .foregroundStyle(.tertiary)
                Text(rule.setMerchant ?? "—")
                  .font(.callout)
                if let catId = rule.setCategoryId, let cat = state.categoryMap[catId] {
                  HStack(spacing: 4) {
                    Circle().fill(Color(hex: cat.colorHex)).frame(width: 7, height: 7)
                    Text(cat.name).font(.caption)
                  }
                  .padding(.horizontal, 7)
                  .padding(.vertical, 2)
                  .background(Capsule().fill(Color.primary.opacity(0.05)))
                }
                Spacer()
                Button(role: .destructive) {
                  state.deleteRule(id: rule.id)
                } label: {
                  Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
              }
              .padding(.vertical, 3)
            }
          }
        }
        .padding(18)
        .cardSurface()

        // Accounts
        VStack(alignment: .leading, spacing: 12) {
          Text("Accounts")
            .font(.headline)

          HStack(spacing: 10) {
            TextField("New account name", text: $newAccountName)
              .textFieldStyle(.roundedBorder)
              .frame(maxWidth: 260)
            Picker("", selection: $newAccountKind) {
              ForEach(AccountKind.allCases) { k in Text(k.label).tag(k) }
            }
            .labelsHidden()
            .frame(width: 130)
            Button("Add Account") {
              state.addAccount(
                name: newAccountName,
                kind: newAccountKind,
                institution: "",
                signConvention: newAccountKind == .credit ? .positiveIsOutflow : .positiveIsInflow
              )
              newAccountName = ""
            }
            .buttonStyle(.bordered)
            .disabled(newAccountName.trimmingCharacters(in: .whitespaces).isEmpty)
            Spacer()
          }

          Divider()

          if state.accounts.isEmpty {
            Text("Accounts are created automatically when you import a CSV.")
              .font(.callout)
              .foregroundStyle(.secondary)
          } else {
            ForEach(state.accounts) { account in
              HStack {
                VStack(alignment: .leading, spacing: 1) {
                  Text(account.name).font(.callout.weight(.medium))
                  Text("\(account.kind.label)\(account.institution.isEmpty ? "" : " · \(account.institution)")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button(role: .destructive) {
                  state.deleteAccount(id: account.id)
                } label: {
                  Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
              }
              .padding(.vertical, 2)
            }
          }
        }
        .padding(18)
        .cardSurface()

        // Import History
        VStack(alignment: .leading, spacing: 12) {
          Text("Import History")
            .font(.headline)
          Divider()
          if state.batches.isEmpty && state.amazonBatches.isEmpty {
            Text("No CSV imports yet.")
              .font(.callout)
              .foregroundStyle(.secondary)
          } else {
            ForEach(state.batches) { batch in
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                  Text(batch.sourceFilename)
                    .font(.callout.weight(.medium))
                  Text("\(state.accountMap[batch.accountId]?.name ?? "Account") · \(batch.rowCount) rows · \(batch.duplicateCount) dupes · \(batch.skippedCount) skipped")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Undo Import", role: .destructive) {
                  state.undoImportBatch(id: batch.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
              }
              .padding(.vertical, 3)
            }
            ForEach(state.amazonBatches) { batch in
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                  HStack(spacing: 6) {
                    Text(batch.sourceFilename)
                      .font(.callout.weight(.medium))
                    Text("Amazon")
                      .font(.caption2.weight(.medium))
                      .padding(.horizontal, 6)
                      .padding(.vertical, 1)
                      .background(Capsule().fill(AppTheme.incomeColor.opacity(0.14)))
                      .foregroundStyle(AppTheme.incomeColor)
                  }
                  Text("\(batch.insertedCount) inserted · \(batch.duplicateCount) dupes · \(batch.collapsedSummaryCount) summaries collapsed · \(batch.zeroAmountCount) $0 rows")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Undo Import", role: .destructive) {
                  state.undoAmazonImportBatch(id: batch.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
              }
              .padding(.vertical, 3)
            }
          }
        }
        .padding(18)
        .cardSurface()
      }
      .padding(24)
    }
    .scrollEdgeEffectStyle(.soft, for: .top)
    .confirmationDialog(
      "Wipe all local ledger data?",
      isPresented: $showWipeConfirm,
      titleVisibility: .visible
    ) {
      Button("Wipe Everything", role: .destructive) {
        state.wipeAllData()
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("This permanently deletes all imported transactions, accounts, rules, and bank profiles from this Mac. Your original CSV files are untouched.")
    }
  }
}
