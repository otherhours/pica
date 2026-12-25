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
      HStack(spacing: 12) {
        EditorialIconTile(symbol: "doc.text.fill", tint: EditorialPalette.emeraldText, size: 40)
        VStack(alignment: .leading, spacing: 2) {
          Text("Import Bank CSV")
            .font(.system(size: 18, weight: .semibold, design: .rounded))
          Text("\(pending.preview.sourceFilename) · \(pending.preview.totalRowCount.formatted()) rows")
            .font(EditorialType.meta)
            .foregroundStyle(EditorialPalette.mutedText)
        }
        Spacer()
        if pending.preview.matchedProfile != nil {
          Text("Format matched")
            .font(EditorialType.badge.weight(.semibold))
            .foregroundStyle(EditorialPalette.emeraldText)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(AppTheme.incomeColor.opacity(0.15)))
        }
      }
      .padding(20)

      EditorialRule()

      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          // Section 1: Destination Account
          VStack(alignment: .leading, spacing: 12) {
            Text("Destination Account")
              .font(EditorialType.sectionTitle)

            fieldRow("Account") {
              EditorialMenuPill(label: selectedAccountLabel) {
                ForEach(state.accounts) { account in
                  Button {
                    selectedAccountId = account.id
                    if account.kind == .credit {
                      signConvention = .positiveIsOutflow
                    } else {
                      signConvention = pending.preview.suggestedProfile.signConvention
                    }
                  } label: {
                    HStack {
                      Text("\(account.name) (\(account.kind.label))")
                      if selectedAccountId == account.id { Image(systemName: "checkmark") }
                    }
                  }
                }
                if !state.accounts.isEmpty { Divider() }
                Button {
                  selectedAccountId = "__new__"
                } label: {
                  HStack {
                    Text("Create new account…")
                    if selectedAccountId == "__new__" { Image(systemName: "checkmark") }
                  }
                }
              }
            }

            if selectedAccountId == "__new__" {
              fieldRow("Account name") {
                sheetTextField("Everyday Checking", text: $newAccountName)
              }
              fieldRow("Type") {
                EditorialMenuPill(label: newAccountKind.label) {
                  ForEach(AccountKind.allCases) { kind in
                    Button {
                      newAccountKind = kind
                      if kind == .credit {
                        signConvention = .positiveIsOutflow
                      } else if pending.preview.suggestedProfile.signConvention == .positiveIsInflow {
                        signConvention = .positiveIsInflow
                      }
                    } label: {
                      HStack {
                        Text(kind.label)
                        if newAccountKind == kind { Image(systemName: "checkmark") }
                      }
                    }
                  }
                }
              }
              fieldRow("Institution") {
                sheetTextField("Optional", text: $newInstitution)
              }
            }
          }

          EditorialRule()

          // Section 2: Column Mapping
          VStack(alignment: .leading, spacing: 12) {
            Text("Column Mapping")
              .font(EditorialType.sectionTitle)

            fieldRow("Skip leading rows") {
              HStack(spacing: 8) {
                Button {
                  if skipRows > 0 { skipRows -= 1 }
                } label: {
                  Image(systemName: "minus")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(EditorialPalette.subtleFill))
                    .overlay(Circle().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .disabled(skipRows <= 0)
                .accessibilityLabel("Decrease skipped rows")

                Text("\(skipRows)")
                  .font(EditorialType.control.monospacedDigit())
                  .frame(minWidth: 20)

                Button {
                  if skipRows < 10 { skipRows += 1 }
                } label: {
                  Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(EditorialPalette.subtleFill))
                    .overlay(Circle().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .disabled(skipRows >= 10)
                .accessibilityLabel("Increase skipped rows")
              }
              .onChange(of: skipRows) { _, newValue in
                state.rePreviewPendingImport(skipRows: newValue, accountKind: effectiveAccountKind)
              }
            }

            fieldRow("Date column") {
              columnMenu(label: dateColumn, selection: $dateColumn)
            }
            fieldRow("Date format") {
              EditorialMenuPill(label: dateFormat) {
                ForEach(DateHelpers.supportedDateFormats, id: \.self) { fmt in
                  Button {
                    dateFormat = fmt
                  } label: {
                    HStack {
                      Text(fmt)
                      if dateFormat == fmt { Image(systemName: "checkmark") }
                    }
                  }
                }
              }
            }
            fieldRow("Description column") {
              columnMenu(label: descriptionColumn, selection: $descriptionColumn)
            }

            Button {
              useSplitColumns.toggle()
            } label: {
              HStack(spacing: 8) {
                Image(systemName: useSplitColumns ? "checkmark.circle.fill" : "circle")
                  .foregroundStyle(useSplitColumns ? EditorialPalette.emeraldBright : EditorialPalette.mutedText)
                Text("Separate Debit & Credit columns")
                  .font(EditorialType.body)
                  .foregroundStyle(.primary)
              }
            }
            .buttonStyle(.plain)
            .padding(.vertical, 2)

            if useSplitColumns {
              fieldRow("Debit (outflow)") {
                columnMenu(label: debitColumn, selection: $debitColumn)
              }
              fieldRow("Credit (inflow)") {
                columnMenu(label: creditColumn, selection: $creditColumn)
              }
            } else {
              fieldRow("Amount column") {
                columnMenu(label: amountColumn, selection: $amountColumn)
              }
              fieldRow("Sign convention") {
                EditorialMenuPill(label: signConvention.label) {
                  ForEach(SignConvention.allCases) { conv in
                    Button {
                      signConvention = conv
                    } label: {
                      HStack {
                        Text(conv.label)
                        if signConvention == conv { Image(systemName: "checkmark") }
                      }
                    }
                  }
                }
              }
              if signConvention == .positiveIsOutflow && effectiveAccountKind != .credit {
                Text("Detected credit-card-style signs (many smaller positives, fewer larger negatives). Consider setting account type to Credit Card.")
                  .font(EditorialType.meta)
                  .foregroundStyle(EditorialPalette.terracottaText)
                  .padding(.leading, 140)
              }
            }

            fieldRow("Category hint") {
              EditorialMenuPill(label: categoryHintColumn.isEmpty ? "None" : categoryHintColumn) {
                Button {
                  categoryHintColumn = ""
                } label: {
                  HStack {
                    Text("None")
                    if categoryHintColumn.isEmpty { Image(systemName: "checkmark") }
                  }
                }
                Divider()
                ForEach(headers, id: \.self) { h in
                  Button {
                    categoryHintColumn = h
                  } label: {
                    HStack {
                      Text(h)
                      if categoryHintColumn == h { Image(systemName: "checkmark") }
                    }
                  }
                }
              }
            }
          }

          EditorialRule()

          // Section 3: Live Normalized Preview
          VStack(alignment: .leading, spacing: 10) {
            Text("Live Normalized Preview")
              .font(EditorialType.sectionTitle)

            let previewRows = buildPreviewRows()
            if previewRows.isEmpty {
              Text("Adjust the mapping above to preview parsed rows.")
                .font(EditorialType.body)
                .foregroundStyle(EditorialPalette.mutedText)
            } else {
              VStack(spacing: 0) {
                ForEach(previewRows.indices, id: \.self) { idx in
                  let row = previewRows[idx]
                  HStack(spacing: 12) {
                    Text(row.date)
                      .font(EditorialType.meta.monospacedDigit())
                      .foregroundStyle(EditorialPalette.mutedText)
                      .frame(width: 86, alignment: .leading)
                    Text(row.desc)
                      .font(EditorialType.body)
                      .lineLimit(1)
                    Spacer()
                    if let cents = row.cents {
                      SplitMoneyText(
                        cents: cents,
                        redacted: false,
                        wholeSize: 13.5,
                        fractionSize: 11.5,
                        showPlus: cents > 0,
                        color: cents > 0 ? EditorialPalette.emeraldText : .primary
                      )
                    } else {
                      Text("skip")
                        .font(EditorialType.meta)
                        .foregroundStyle(EditorialPalette.mutedText)
                    }
                  }
                  .padding(.horizontal, 12)
                  .padding(.vertical, 8)
                  if idx < previewRows.count - 1 {
                    EditorialRule(opacity: 0.5)
                  }
                }
              }
              .cardSurface()
            }
          }

          EditorialRule()

          // Section 4: Save Profile
          VStack(alignment: .leading, spacing: 10) {
            Button {
              saveProfile.toggle()
            } label: {
              HStack(spacing: 8) {
                Image(systemName: saveProfile ? "checkmark.circle.fill" : "circle")
                  .foregroundStyle(saveProfile ? EditorialPalette.emeraldBright : EditorialPalette.mutedText)
                Text("Remember this mapping for future exports")
                  .font(EditorialType.body)
                  .foregroundStyle(.primary)
              }
            }
            .buttonStyle(.plain)

            if saveProfile {
              fieldRow("Profile name") {
                sheetTextField("Bank format name", text: $profileName)
              }
            }
          }
        }
        .padding(20)
      }

      EditorialRule()

      HStack {
        EditorialActionPill(title: "Cancel") {
          state.pendingImport = nil
          dismiss()
        }
        Spacer()
        EditorialActionPill(
          title: "Import Locally",
          icon: "square.and.arrow.down",
          tint: AppTheme.incomeColor,
          disabled: !canSubmit
        ) {
          submitImport()
        }
      }
      .padding(16)
    }
    .frame(width: 620, height: 590)
    .background(EditorialPalette.canvasBase)
    .onAppear(perform: hydrateFromPreview)
    .onChange(of: pending.preview.headers) { _, _ in hydrateFromPreview() }
  }

  private var selectedAccountLabel: String {
    if selectedAccountId == "__new__" { return "Create new account…" }
    if let existing = state.accountMap[selectedAccountId] {
      return "\(existing.name) (\(existing.kind.label))"
    }
    return "Choose account"
  }

  private func fieldRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
    HStack(alignment: .center, spacing: 12) {
      Text(label)
        .font(EditorialType.body)
        .foregroundStyle(EditorialPalette.mutedText)
        .frame(width: 145, alignment: .leading)
      content()
      Spacer(minLength: 0)
    }
  }

  private func columnMenu(label: String, selection: Binding<String>) -> some View {
    EditorialMenuPill(label: label.isEmpty ? "Choose column" : label) {
      ForEach(headers, id: \.self) { h in
        Button {
          selection.wrappedValue = h
        } label: {
          HStack {
            Text(h)
            if selection.wrappedValue == h { Image(systemName: "checkmark") }
          }
        }
      }
    }
  }

  private func sheetTextField(_ placeholder: String, text: Binding<String>) -> some View {
    TextField(placeholder, text: text)
      .textFieldStyle(.plain)
      .font(EditorialType.body)
      .padding(.horizontal, 12)
      .padding(.vertical, 7)
      .background(Capsule().fill(EditorialPalette.subtleFill))
      .overlay(Capsule().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
      .frame(maxWidth: 320)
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
    if effectiveAccountKind == .credit {
      signConvention = .positiveIsOutflow
    } else {
      signConvention = suggested.signConvention
    }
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
