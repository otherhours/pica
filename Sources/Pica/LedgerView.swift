import PicaCore
import SwiftUI

struct LedgerView: View {
  @Bindable var state: AppState
  @State private var selectedTxID: Transaction.ID?
  @State private var sortOrder = [KeyPathComparator(\Transaction.postedDate, order: .reverse)]

  private var filteredTransactions: [Transaction] {
    let q = state.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let base = state.scopedTransactions.filter { tx in
      if let catFilter = state.selectedCategoryFilter {
        if catFilter == "__uncategorized__" {
          if tx.categoryId != nil || tx.kind == .transfer || tx.kind == .ignored { return false }
        } else if tx.categoryId != catFilter {
          return false
        }
      }
      if !q.isEmpty {
        let catName = tx.categoryId.flatMap { state.categoryMap[$0]?.name.lowercased() } ?? ""
        return tx.cleanMerchant.lowercased().contains(q)
          || tx.rawDescription.lowercased().contains(q)
          || catName.contains(q)
      }
      return true
    }
    return base.sorted(using: sortOrder)
  }

  private var selectedTransaction: Transaction? {
    guard let selectedTxID else { return nil }
    return state.transactions.first { $0.id == selectedTxID }
  }

  var body: some View {
    VStack(spacing: 0) {
      // Filter Bar
      HStack(spacing: 12) {
        TextField("Search merchant, bank text, or category…", text: $state.searchQuery)
          .textFieldStyle(.roundedBorder)
          .frame(maxWidth: 320)

        Picker("Category", selection: Binding(
          get: { state.selectedCategoryFilter ?? "" },
          set: { state.selectedCategoryFilter = $0.isEmpty ? nil : $0 }
        )) {
          Text("All Categories").tag("")
          Text("Uncategorized").tag("__uncategorized__")
          Divider()
          ForEach(state.categories) { cat in
            Text(cat.name).tag(cat.id)
          }
        }
        .frame(maxWidth: 190)

        Spacer()

        Text("\(filteredTransactions.count) rows")
          .font(.caption)
          .foregroundStyle(.secondary)
          .monospacedDigit()

        if state.selectedCategoryFilter != nil || !state.searchQuery.isEmpty {
          Button("Clear") {
            state.selectedCategoryFilter = nil
            state.searchQuery = ""
          }
          .buttonStyle(.link)
          .font(.caption)
        }
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 10)

      Divider()

      Table(filteredTransactions, selection: $selectedTxID, sortOrder: $sortOrder) {
        TableColumn("Date", value: \.postedDate) { tx in
          Text(DateHelpers.shortDateLabel(tx.postedDate))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .width(min: 95, ideal: 108, max: 130)

        TableColumn("Merchant", value: \.cleanMerchant) { tx in
          VStack(alignment: .leading, spacing: 1) {
            Text(tx.cleanMerchant)
              .lineLimit(1)
            if tx.kind == .transfer {
              Text("Transfer")
                .font(.caption2)
                .foregroundStyle(AppTheme.neutralAccent)
            } else if tx.kind == .ignored {
              Text("Ignored")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            }
          }
        }
        .width(min: 180, ideal: 260)

        TableColumn("Category") { tx in
          if tx.kind == .transfer {
            Text("Internal Transfer")
              .font(.caption)
              .foregroundStyle(.secondary)
          } else {
            Picker("", selection: Binding(
              get: { tx.categoryId ?? "" },
              set: { newCat in
                state.categorizeTransaction(tx, categoryId: newCat.isEmpty ? nil : newCat)
              }
            )) {
              Text("Uncategorized").tag("")
              ForEach(state.categories) { cat in
                Text(cat.name).tag(cat.id)
              }
            }
            .labelsHidden()
            .pickerStyle(.menu)
          }
        }
        .width(min: 140, ideal: 170, max: 210)

        TableColumn("Account") { tx in
          Text(state.accountMap[tx.accountId]?.name ?? "—")
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .width(min: 110, ideal: 145, max: 190)

        TableColumn("Amount", value: \.amountCents) { tx in
          HStack {
            Spacer()
            MoneyText(
              cents: tx.amountCents,
              redacted: state.privacyMode,
              showPlus: tx.amountCents > 0,
              colored: tx.kind != .transfer && tx.kind != .ignored
            )
            .fontWeight(.medium)
            .opacity(tx.kind == .transfer || tx.kind == .ignored ? 0.5 : 1.0)
          }
        }
        .width(min: 95, ideal: 115, max: 140)
      }

      // Raw Bank Text Inspector Footer
      if let tx = selectedTransaction {
        Divider()
        HStack(spacing: 16) {
          VStack(alignment: .leading, spacing: 2) {
            Text("RAW BANK DESCRIPTION (IMMUTABLE)")
              .font(.caption2.weight(.semibold))
              .foregroundStyle(.tertiary)
            Text(tx.rawDescription)
              .font(.caption.monospaced())
              .textSelection(.enabled)
          }
          Spacer()
          Picker("Type", selection: Binding(
            get: { tx.kind },
            set: { newKind in
              var updated = tx
              updated.kind = newKind
              updated.isReviewed = true
              state.updateTransaction(updated)
            }
          )) {
            ForEach(TransactionKind.allCases) { kind in
              Text(kind.label).tag(kind)
            }
          }
          .frame(width: 150)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor))
      }
    }
  }
}
