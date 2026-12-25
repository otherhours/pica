import PicaCore
import SwiftUI

struct RulesAndImportsView: View {
  @Bindable var state: AppState

  @State private var newPattern = ""
  @State private var newMerchant = ""
  @State private var newKind: TransactionKind? = nil
  @State private var newSpendClass: SpendClass? = nil
  @State private var newMatchType: RuleMatchType = .contains

  @State private var newAccountName = ""
  @State private var newAccountKind: AccountKind = .checking
  @State private var editingAccountId: String? = nil
  @State private var editingAccountName = ""
  @State private var editingAccountKind: AccountKind = .checking
  @State private var editingAccountInstitution = ""
  @State private var showWipeConfirm = false
  @State private var pendingDeleteAccount: Account? = nil
  @State private var pendingUndoBatch: ImportBatch? = nil
  @State private var pendingUndoAmazonBatch: AmazonImportBatch? = nil

  var body: some View {
    ZStack {
      EditorialCanvas(
        primaryGlow: AppTheme.incomeColor,
        secondaryGlow: AppTheme.neutralAccent,
        glowX: 0.18
      )

      ScrollView {
        VStack(alignment: .leading, spacing: 32) {
          localStorageSection
          rulesSection
          accountsSection
          importHistorySection
        }
        .padding(.horizontal, 36)
        .padding(.top, 28)
        .padding(.bottom, 56)
        .frame(maxWidth: 1000, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
      }
      .scrollEdgeEffectStyle(.soft, for: .top)
    }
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
      Text("This permanently deletes all imported transactions, Amazon history, accounts, rules, and bank profiles from this Mac. Your original CSV files are untouched.")
    }
    .confirmationDialog(
      "Delete account “\(pendingDeleteAccount?.name ?? "")”?",
      isPresented: Binding(get: { pendingDeleteAccount != nil }, set: { if !$0 { pendingDeleteAccount = nil } }),
      titleVisibility: .visible
    ) {
      Button("Delete Account", role: .destructive) {
        if let account = pendingDeleteAccount {
          state.deleteAccount(id: account.id)
        }
        pendingDeleteAccount = nil
      }
      Button("Cancel", role: .cancel) { pendingDeleteAccount = nil }
    } message: {
      Text("Deleting this account removes its imported transactions from Pica. Your original CSV files stay untouched.")
    }
    .confirmationDialog(
      "Undo import “\(pendingUndoBatch?.sourceFilename ?? "")”?",
      isPresented: Binding(get: { pendingUndoBatch != nil }, set: { if !$0 { pendingUndoBatch = nil } }),
      titleVisibility: .visible
    ) {
      Button("Undo Import", role: .destructive) {
        if let batch = pendingUndoBatch {
          state.undoImportBatch(id: batch.id)
        }
        pendingUndoBatch = nil
      }
      Button("Cancel", role: .cancel) { pendingUndoBatch = nil }
    } message: {
      Text("This removes the transactions inserted by this CSV import from your local database.")
    }
    .confirmationDialog(
      "Undo Amazon import “\(pendingUndoAmazonBatch?.sourceFilename ?? "")”?",
      isPresented: Binding(get: { pendingUndoAmazonBatch != nil }, set: { if !$0 { pendingUndoAmazonBatch = nil } }),
      titleVisibility: .visible
    ) {
      Button("Undo Import", role: .destructive) {
        if let batch = pendingUndoAmazonBatch {
          state.undoAmazonImportBatch(id: batch.id)
        }
        pendingUndoAmazonBatch = nil
      }
      Button("Cancel", role: .cancel) { pendingUndoAmazonBatch = nil }
    } message: {
      Text("This removes the Amazon items inserted by this CSV import from your local database.")
    }
  }

  // MARK: - Local Storage

  private var localStorageSection: some View {
    HStack(spacing: 14) {
      EditorialIconTile(symbol: "lock.shield.fill", tint: EditorialPalette.emeraldText, size: 40)
      VStack(alignment: .leading, spacing: 3) {
        Text("Local-Only Storage")
          .font(EditorialType.sectionTitle)
        Text(state.databaseURL?.path ?? "In-memory")
          .font(EditorialType.mono)
          .foregroundStyle(EditorialPalette.mutedText)
          .textSelection(.enabled)
          .lineLimit(1)
          .truncationMode(.middle)
      }
      Spacer(minLength: 12)
      EditorialActionPill(title: "Reveal Folder", icon: "folder") {
        state.revealDataFolder()
      }
      EditorialActionPill(
        title: "Wipe All Data",
        icon: "trash",
        foreground: EditorialPalette.terracottaText
      ) {
        showWipeConfirm = true
      }
    }
  }

  // MARK: - Merchant Rules

  private var rulesSection: some View {
    VStack(alignment: .leading, spacing: 16) {
      EditorialRule()

      HStack(spacing: 9) {
        Text("Merchant Rules")
          .font(EditorialType.sectionTitle)
        Text("\(state.rules.count)")
          .font(EditorialType.badge.monospacedDigit())
          .foregroundStyle(EditorialPalette.mutedText)
          .padding(.horizontal, 8)
          .padding(.vertical, 2)
          .background(Capsule().fill(EditorialPalette.subtleFill))
        Spacer()
        EditorialActionPill(title: "Import JSON") { state.importRulesJSON() }
        EditorialActionPill(title: "Export JSON") { state.exportRulesJSON() }
        EditorialActionPill(title: "Re-run Rules", icon: "arrow.clockwise") {
          state.rerunAllRules(includeReviewed: false)
        }
      }
      .padding(.top, 4)

      // Responsive rule builder (wraps cleanly on 960px window)
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 9) {
          ruleMatchMenu
          pillTextField("Pattern (e.g. TRADER JOE)", text: $newPattern, monospaced: true)
            .frame(minWidth: 170)
          pillTextField("Clean merchant (optional)", text: $newMerchant)
            .frame(minWidth: 160)
          ruleKindMenu
          ruleSpendClassMenu
          addRuleButton
        }

        VStack(alignment: .leading, spacing: 9) {
          HStack(spacing: 9) {
            ruleMatchMenu
            pillTextField("Pattern (e.g. TRADER JOE)", text: $newPattern, monospaced: true)
          }
          HStack(spacing: 9) {
            pillTextField("Clean merchant (optional)", text: $newMerchant)
            ruleKindMenu
            ruleSpendClassMenu
            addRuleButton
          }
        }
      }

      if state.rules.isEmpty {
        Text("No rules yet. Add a rule above to clean up merchant names or mark transactions as transfers or ignored.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
          .padding(.vertical, 8)
      } else {
        VStack(spacing: 0) {
          ForEach(state.rules) { rule in
            HStack(spacing: 12) {
              Text(rule.matchType.label)
                .font(EditorialType.badge)
                .foregroundStyle(EditorialPalette.mutedText)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(Capsule().fill(EditorialPalette.subtleFill))

              Text(rule.pattern)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(.primary)

              Image(systemName: "arrow.right")
                .font(.system(size: 11))
                .foregroundStyle(EditorialPalette.mutedText)
                .accessibilityHidden(true)

              Text(rule.setMerchant ?? "—")
                .font(EditorialType.rowTitle)
                .foregroundStyle(.primary)

              if let kind = rule.setKind {
                Text(kind.label)
                  .font(EditorialType.badge)
                  .foregroundStyle(kind == .income ? EditorialPalette.emeraldText : (kind == .transfer ? EditorialPalette.slateBright : EditorialPalette.mutedText))
                  .padding(.horizontal, 9)
                  .padding(.vertical, 3)
                  .background(Capsule().fill(EditorialPalette.subtleFill))
              }

              if let sc = rule.setSpendClass {
                Text(sc.label)
                  .font(EditorialType.badge)
                  .foregroundStyle(sc == .fixed ? EditorialPalette.slateBright : EditorialPalette.terracottaText)
                  .padding(.horizontal, 9)
                  .padding(.vertical, 3)
                  .background(
                    Capsule().fill((sc == .fixed ? AppTheme.neutralAccent : AppTheme.expenseColor).opacity(0.14))
                  )
              }

              Spacer()

              Button(role: .destructive) {
                state.deleteRule(id: rule.id)
              } label: {
                Image(systemName: "trash")
                  .font(.system(size: 13))
                  .foregroundStyle(EditorialPalette.mutedText)
                  .frame(width: 28, height: 28)
                  .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .help("Delete rule “\(rule.pattern)” (undo available)")
              .accessibilityLabel("Delete rule \(rule.pattern)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) {
              EditorialRule(opacity: 0.45)
            }
          }
        }
      }
    }
  }

  private var ruleMatchMenu: some View {
    EditorialMenuPill(label: newMatchType.label) {
      ForEach(RuleMatchType.allCases) { t in
        Button {
          newMatchType = t
        } label: {
          HStack {
            Text(t.label)
            if newMatchType == t { Image(systemName: "checkmark") }
          }
        }
      }
    }
  }

  private var ruleKindMenu: some View {
    EditorialMenuPill(label: newKind?.label ?? "Any type") {
      Button {
        newKind = nil
      } label: {
        HStack {
          Text("Any type")
          if newKind == nil { Image(systemName: "checkmark") }
        }
      }
      Divider()
      ForEach(TransactionKind.allCases) { kind in
        Button {
          newKind = kind
        } label: {
          HStack {
            Text(kind.label)
            if newKind == kind { Image(systemName: "checkmark") }
          }
        }
      }
    }
  }

  private var ruleSpendClassMenu: some View {
    EditorialMenuPill(label: newSpendClass?.label ?? "Auto spend") {
      Button {
        newSpendClass = nil
      } label: {
        HStack {
          Text("Auto spend")
          if newSpendClass == nil { Image(systemName: "checkmark") }
        }
      }
      Divider()
      ForEach(SpendClass.allCases) { sc in
        Button {
          newSpendClass = sc
        } label: {
          HStack {
            Text(sc.label)
            if newSpendClass == sc { Image(systemName: "checkmark") }
          }
        }
      }
    }
  }

  private var addRuleButton: some View {
    EditorialActionPill(
      title: "Add Rule",
      icon: "plus",
      tint: AppTheme.incomeColor,
      disabled: newPattern.trimmingCharacters(in: .whitespaces).isEmpty
    ) {
      let pattern = newPattern.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !pattern.isEmpty else { return }
      state.addRule(Rule(
        priority: 50,
        matchType: newMatchType,
        pattern: pattern,
        setMerchant: newMerchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : newMerchant,
        setKind: newKind,
        setSpendClass: newSpendClass
      ))
      newPattern = ""
      newMerchant = ""
      newKind = nil
      newSpendClass = nil
    }
  }

  // MARK: - Accounts

  private var accountsSection: some View {
    VStack(alignment: .leading, spacing: 16) {
      EditorialRule()

      HStack(spacing: 9) {
        Text("Accounts")
          .font(EditorialType.sectionTitle)
        Text("\(state.accounts.count)")
          .font(EditorialType.badge.monospacedDigit())
          .foregroundStyle(EditorialPalette.mutedText)
          .padding(.horizontal, 8)
          .padding(.vertical, 2)
          .background(Capsule().fill(EditorialPalette.subtleFill))
        Spacer()
      }
      .padding(.top, 4)

      HStack(spacing: 9) {
        pillTextField("New account name", text: $newAccountName)
          .frame(maxWidth: 300)

        EditorialMenuPill(label: newAccountKind.label) {
          ForEach(AccountKind.allCases) { kind in
            Button {
              newAccountKind = kind
            } label: {
              HStack {
                Text(kind.label)
                if newAccountKind == kind { Image(systemName: "checkmark") }
              }
            }
          }
        }

        EditorialActionPill(
          title: "Add Account",
          icon: "plus",
          tint: AppTheme.incomeColor,
          disabled: newAccountName.trimmingCharacters(in: .whitespaces).isEmpty
        ) {
          state.addAccount(
            name: newAccountName,
            kind: newAccountKind,
            institution: "",
            signConvention: newAccountKind == .credit ? .positiveIsOutflow : .positiveIsInflow
          )
          newAccountName = ""
        }
        Spacer()
      }

      if state.accounts.isEmpty {
        Text("Accounts are created automatically when you import a CSV.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
          .padding(.vertical, 6)
      } else {
        VStack(spacing: 0) {
          ForEach(state.accounts) { account in
            let isEditing = editingAccountId == account.id
            HStack(spacing: 14) {
              EditorialIconTile(
                symbol: accountSymbol(for: isEditing ? editingAccountKind : account.kind),
                tint: accountTint(for: isEditing ? editingAccountKind : account.kind),
                size: 36
              )
              if isEditing {
                HStack(spacing: 8) {
                  pillTextField("Account name", text: $editingAccountName)
                    .frame(maxWidth: 230)
                    .onSubmit {
                      saveAccountEdit(account)
                    }

                  EditorialMenuPill(label: editingAccountKind.label) {
                    ForEach(AccountKind.allCases) { kind in
                      Button {
                        editingAccountKind = kind
                      } label: {
                        HStack {
                          Text(kind.label)
                          if editingAccountKind == kind { Image(systemName: "checkmark") }
                        }
                      }
                    }
                  }

                  pillTextField("Institution (optional)", text: $editingAccountInstitution)
                    .frame(maxWidth: 180)
                    .onSubmit {
                      saveAccountEdit(account)
                    }
                }
                Spacer()
                EditorialActionPill(title: "Cancel") {
                  editingAccountId = nil
                }
                EditorialActionPill(
                  title: "Save",
                  icon: "checkmark",
                  tint: AppTheme.incomeColor,
                  disabled: editingAccountName.trimmingCharacters(in: .whitespaces).isEmpty
                ) {
                  saveAccountEdit(account)
                }
              } else {
                VStack(alignment: .leading, spacing: 2) {
                  Text(account.name)
                    .font(EditorialType.rowTitle)
                  Text("\(account.kind.label)\(account.institution.isEmpty ? "" : " · \(account.institution)")")
                    .font(EditorialType.meta)
                    .foregroundStyle(EditorialPalette.mutedText)
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                  beginAccountEdit(account)
                }
                Spacer()
                Button {
                  beginAccountEdit(account)
                } label: {
                  Image(systemName: "pencil")
                    .font(.system(size: 13))
                    .foregroundStyle(EditorialPalette.mutedText)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Rename or edit “\(account.name)”")
                .accessibilityLabel("Edit account \(account.name)")
                Button(role: .destructive) {
                  pendingDeleteAccount = account
                } label: {
                  Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(EditorialPalette.mutedText)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Delete account “\(account.name)”")
                .accessibilityLabel("Delete account \(account.name)")
              }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) {
              EditorialRule(opacity: 0.45)
                .padding(.leading, 62)
            }
          }
        }
      }
    }
  }

  // MARK: - Import History

  private var importHistorySection: some View {
    VStack(alignment: .leading, spacing: 16) {
      EditorialRule()

      HStack(spacing: 9) {
        Text("Import History")
          .font(EditorialType.sectionTitle)
        Text("\(state.batches.count + state.amazonBatches.count)")
          .font(EditorialType.badge.monospacedDigit())
          .foregroundStyle(EditorialPalette.mutedText)
          .padding(.horizontal, 8)
          .padding(.vertical, 2)
          .background(Capsule().fill(EditorialPalette.subtleFill))
        Spacer()
      }
      .padding(.top, 4)

      if state.batches.isEmpty && state.amazonBatches.isEmpty {
        Text("No CSV imports yet.")
          .font(EditorialType.body)
          .foregroundStyle(EditorialPalette.mutedText)
      } else {
        VStack(spacing: 0) {
          ForEach(state.batches) { batch in
            HStack(spacing: 14) {
              EditorialIconTile(symbol: "doc.text", tint: EditorialPalette.slateBright, size: 36)
              VStack(alignment: .leading, spacing: 2) {
                Text(batch.sourceFilename)
                  .font(EditorialType.rowTitle)
                Text("\(state.accountMap[batch.accountId]?.name ?? "Account") · \(batch.rowCount.formatted()) rows · \(batch.duplicateCount.formatted()) duplicates · \(batch.skippedCount.formatted()) skipped")
                  .font(EditorialType.meta)
                  .foregroundStyle(EditorialPalette.mutedText)
              }
              Spacer()
              EditorialActionPill(title: "Undo", foreground: EditorialPalette.terracottaText) {
                pendingUndoBatch = batch
              }
              .accessibilityLabel("Undo import \(batch.sourceFilename)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .overlay(alignment: .bottom) {
              EditorialRule(opacity: 0.45)
                .padding(.leading, 62)
            }
          }

          ForEach(state.amazonBatches) { batch in
            HStack(spacing: 14) {
              EditorialIconTile(symbol: "shippingbox", tint: EditorialPalette.terracottaText, size: 36)
              VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                  Text(batch.sourceFilename)
                    .font(EditorialType.rowTitle)
                  Text("Amazon")
                    .font(EditorialType.badge)
                    .foregroundStyle(EditorialPalette.terracottaText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(AppTheme.expenseColor.opacity(0.14)))
                }
                Text("\(batch.insertedCount.formatted()) inserted · \(batch.duplicateCount.formatted()) duplicates · \(batch.collapsedSummaryCount.formatted()) summaries collapsed · \(batch.zeroAmountCount.formatted()) $0 rows")
                  .font(EditorialType.meta)
                  .foregroundStyle(EditorialPalette.mutedText)
              }
              Spacer()
              EditorialActionPill(title: "Undo", foreground: EditorialPalette.terracottaText) {
                pendingUndoAmazonBatch = batch
              }
              .accessibilityLabel("Undo Amazon import \(batch.sourceFilename)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .overlay(alignment: .bottom) {
              EditorialRule(opacity: 0.45)
                .padding(.leading, 62)
            }
          }
        }
      }
    }
  }

  private func beginAccountEdit(_ account: Account) {
    editingAccountId = account.id
    editingAccountName = account.name
    editingAccountKind = account.kind
    editingAccountInstitution = account.institution
  }

  private func saveAccountEdit(_ account: Account) {
    let trimmed = editingAccountName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    var updated = account
    updated.name = trimmed
    updated.kind = editingAccountKind
    updated.institution = editingAccountInstitution.trimmingCharacters(in: .whitespacesAndNewlines)
    state.updateAccount(updated)
    editingAccountId = nil
  }

  private func accountSymbol(for kind: AccountKind) -> String {
    switch kind {
    case .checking: return "building.columns"
    case .savings: return "banknote"
    case .credit: return "creditcard"
    case .investment: return "chart.line.uptrend.xyaxis"
    }
  }

  private func accountTint(for kind: AccountKind) -> Color {
    switch kind {
    case .checking: return EditorialPalette.slateBright
    case .savings: return EditorialPalette.emeraldText
    case .credit: return EditorialPalette.terracottaText
    case .investment: return EditorialPalette.emeraldBright
    }
  }

  private func pillTextField(_ placeholder: String, text: Binding<String>, monospaced: Bool = false) -> some View {
    TextField(placeholder, text: text)
      .textFieldStyle(.plain)
      .font(monospaced ? .system(size: 12.5, design: .monospaced) : EditorialType.body)
      .padding(.horizontal, 13)
      .padding(.vertical, 7.5)
      .background(Capsule().fill(EditorialPalette.subtleFill))
      .overlay(Capsule().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
  }
}
