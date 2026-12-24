import PicaCore
import SwiftUI

struct ImportSheet: View {
  @Bindable var state: AppState
  let pending: PendingCSVImport
  @Environment(\.dismiss) private var dismiss

  @State private var selectedAccountId: String = ""
  @State private var newAccountName: String = ""
  @State private var newAccountKind: AccountKind = .checking
  @State private var newInstitution: String = ""

  @State private var profileName: String = ""
  @State private var skipRows: Int = 0
  @State private var dateColumn: String = ""
  @State private var dateFormat: String = "MM/dd/yyyy"
  @State private var descriptionColumn: String = ""
  @State private var useSplitColumns: Bool = false
  @State private var amountColumn: String = ""
  @State private var debitColumn: String = ""
  @State private var creditColumn: String = ""
  @State private var categoryHintColumn: String = ""
  @State private var signConvention: SignConvention = .positiveIsInflow
  @State private var saveProfile: Bool = true

  private var headers: [String] { pending.preview.headers }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text("Import Bank CSV")
            .font(.title3.weight(.semibold))
          Text("\(pending.preview.sourceFilename) · \(pending.preview.totalRowCount) rows")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        Spacer()
        if pending.preview.matchedProfile != nil {
          Label("Saved format matched", systemImage: "checkmark.seal.fill")
            .font(.caption.weight(.medium))
            .foregroundStyle(AppTheme.incomeColor)
        }
      }
      .padding(20)

      Divider()

      Form {
        Section("Destination Account") {
          Picker("Account", selection: $selectedAccountId) {
            ForEach(state.accounts) { account in
              Text("\(account.name) (\(account.kind.label))").tag(account.id)
            }
            Text("Create new account…").tag("__new__")
          }
          if selectedAccountId == "__new__" {
            TextField("Account name (e.g. Everyday Checking)", text: $newAccountName)
            Picker("Account type", selection: $newAccountKind) {
              ForEach(AccountKind.allCases) { kind in
                Text(kind.label).tag(kind)
              }
            }
            TextField("Bank / institution (optional)", text: $newInstitution)
          }
        }

        Section("Column Mapping") {
          Stepper("Skip leading rows: \(skipRows)", value: $skipRows, in: 0...10)
            .onChange(of: skipRows) { _, newValue in
              state.rePreviewPendingImport(skipRows: newValue, accountKind: effectiveAccountKind)
            }

          Picker("Date column", selection: $dateColumn) {
            ForEach(headers, id: \.self) { h in Text(h).tag(h) }
          }
          Picker("Date format", selection: $dateFormat) {
            ForEach(DateHelpers.supportedDateFormats, id: \.self) { fmt in
              Text(fmt).tag(fmt)
            }
          }
          Picker("Description column", selection: $descriptionColumn) {
            ForEach(headers, id: \.self) { h in Text(h).tag(h) }
          }

          Toggle("Separate Debit & Credit columns", isOn: $useSplitColumns)

          if useSplitColumns {
            Picker("Debit (outflow) column", selection: $debitColumn) {
              ForEach(headers, id: \.self) { h in Text(h).tag(h) }
            }
            Picker("Credit (inflow) column", selection: $creditColumn) {
              ForEach(headers, id: \.self) { h in Text(h).tag(h) }
            }
          } else {
            Picker("Amount column", selection: $amountColumn) {
              ForEach(headers, id: \.self) { h in Text(h).tag(h) }
            }
            Picker("Sign convention", selection: $signConvention) {
              ForEach(SignConvention.allCases) { conv in
                Text(conv.label).tag(conv)
              }
            }
          }

          Picker("Bank category column (optional)", selection: $categoryHintColumn) {
            Text("None").tag("")
            ForEach(headers, id: \.self) { h in Text(h).tag(h) }
          }
        }

        Section("Live Normalized Preview") {
          let previewRows = buildPreviewRows()
          if previewRows.isEmpty {
            Text("Adjust the mapping above to preview parsed rows.")
              .font(.caption)
              .foregroundStyle(.secondary)
          } else {
            ForEach(previewRows.indices, id: \.self) { idx in
              let row = previewRows[idx]
              HStack {
                Text(row.date)
                  .font(.caption.monospacedDigit())
                  .foregroundStyle(.secondary)
                  .frame(width: 82, alignment: .leading)
                Text(row.desc)
                  .font(.caption)
                  .lineLimit(1)
                Spacer()
                if let cents = row.cents {
                  MoneyText(cents: cents, redacted: false, showPlus: true, colored: true)
                    .font(.caption.weight(.semibold))
                } else {
                  Text("skip")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                }
              }
            }
          }
        }

        Section("Bank Format Profile") {
          Toggle("Remember this mapping for future exports", isOn: $saveProfile)
          if saveProfile {
            TextField("Profile name", text: $profileName)
          }
        }
      }
      .formStyle(.grouped)

      Divider()

      HStack {
        Button("Cancel") {
          state.pendingImport = nil
          dismiss()
        }
        Spacer()
        Button("Import Locally") {
          submitImport()
        }
        .buttonStyle(.glassProminent)
        .tint(AppTheme.incomeColor)
        .disabled(!canSubmit)
      }
      .padding(16)
    }
    .frame(width: 610, height: 690)
    .onAppear(perform: hydrateFromPreview)
    .onChange(of: pending.preview.headers) { _, _ in hydrateFromPreview() }
  }

  private var effectiveAccountKind: AccountKind {
    if selectedAccountId == "__new__" { return newAccountKind }
    return state.accountMap[selectedAccountId]?.kind ?? .checking
  }

  private var canSubmit: Bool {
    if selectedAccountId == "__new__" && newAccountName.trimmingCharacters(in: .whitespaces).isEmpty {
      return false
    }
    if dateColumn.isEmpty || descriptionColumn.isEmpty { return false }
    if useSplitColumns {
      return !debitColumn.isEmpty && !creditColumn.isEmpty
    }
    return !amountColumn.isEmpty
  }

  private func hydrateFromPreview() {
    let suggested = pending.preview.suggestedProfile
    if selectedAccountId.isEmpty {
      if let first = state.accounts.first {
        selectedAccountId = first.id
      } else {
        selectedAccountId = "__new__"
        newAccountName = suggested.name
      }
    }
    profileName = suggested.name
    skipRows = suggested.skipRows
    dateColumn = suggested.dateColumn
    dateFormat = suggested.dateFormat
    descriptionColumn = suggested.descriptionColumn
    if let d = suggested.debitColumn, let c = suggested.creditColumn {
      useSplitColumns = true
      debitColumn = d
      creditColumn = c
    } else {
      useSplitColumns = false
      amountColumn = suggested.amountColumn ?? headers.last ?? ""
    }
    categoryHintColumn = suggested.categoryHintColumn ?? ""
    signConvention = suggested.signConvention
  }

  private func buildPreviewRows() -> [(date: String, desc: String, cents: Int64?)] {
    let idxMap = Dictionary(headers.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
    guard let dIdx = idxMap[dateColumn], let descIdx = idxMap[descriptionColumn] else { return [] }

    return pending.preview.sampleRows.prefix(5).map { row in
      let rawDate = dIdx < row.count ? row[dIdx] : ""
      let parsedDate = DateHelpers.parseBankDate(rawDate, preferredFormat: dateFormat) ?? "invalid"
      let desc = descIdx < row.count ? row[descIdx] : ""
      let cents: Int64?
      if useSplitColumns, let debIdx = idxMap[debitColumn], let credIdx = idxMap[creditColumn] {
        let deb = debIdx < row.count ? MoneyFormatter.parseCents(row[debIdx]) : nil
        let cred = credIdx < row.count ? MoneyFormatter.parseCents(row[credIdx]) : nil
        if let cred, cred != 0 { cents = abs(cred) }
        else if let deb, deb != 0 { cents = -abs(deb) }
        else { cents = nil }
      } else if let aIdx = idxMap[amountColumn], aIdx < row.count {
        if let raw = MoneyFormatter.parseCents(row[aIdx]) {
          cents = signConvention == .positiveIsOutflow ? -raw : raw
        } else {
          cents = nil
        }
      } else {
        cents = nil
      }
      return (parsedDate, desc, cents)
    }
  }

  private func submitImport() {
    let account: Account
    if selectedAccountId == "__new__" {
      account = Account(
        name: newAccountName.trimmingCharacters(in: .whitespacesAndNewlines),
        kind: newAccountKind,
        institution: newInstitution.trimmingCharacters(in: .whitespacesAndNewlines),
        signConvention: signConvention
      )
    } else if let existing = state.accountMap[selectedAccountId] {
      account = existing
    } else {
      return
    }

    let profile = BankProfile(
      id: pending.preview.matchedProfile?.id ?? UUID().uuidString,
      name: profileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? account.name : profileName,
      headerFingerprint: pending.preview.headerFingerprint,
      dateColumn: dateColumn,
      dateFormat: dateFormat,
      descriptionColumn: descriptionColumn,
      amountColumn: useSplitColumns ? nil : amountColumn,
      debitColumn: useSplitColumns ? debitColumn : nil,
      creditColumn: useSplitColumns ? creditColumn : nil,
      categoryHintColumn: categoryHintColumn.isEmpty ? nil : categoryHintColumn,
      signConvention: signConvention,
      skipRows: skipRows
    )
    state.completeImport(account: account, profile: profile, saveProfile: saveProfile)
  }
}
