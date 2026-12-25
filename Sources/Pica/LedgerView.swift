import AppKit
import PicaCore
import SwiftUI

private enum LedgerSortField: String, CaseIterable, Identifiable {
  case date
  case amount
  case merchant

  var id: String { rawValue }
  var label: String {
    switch self {
    case .date: return "Date"
    case .amount: return "Amount"
    case .merchant: return "Merchant"
    }
  }
}

private struct LedgerMonthGroup: Identifiable {
  var id: String { yearMonth }
  let yearMonth: String
  let label: String
  let transactions: [Transaction]
  let netCents: Int64
}

private struct LedgerCacheKey: Equatable {
  let txCount: Int
  let txFingerprint: Int
  let accountFilter: String
  let selectedMonth: String
  let categoryFilter: String?
  let searchQuery: String
  let sortField: LedgerSortField
  let sortAscending: Bool
}

struct LedgerView: View {
  @Bindable var state: AppState
  @State private var expandedTxID: Transaction.ID?
  @State private var sortField: LedgerSortField = .date
  @State private var sortAscending: Bool = false
  @State private var cachedFiltered: [Transaction] = []
  @State private var cachedGroups: [LedgerMonthGroup] = []
  @State private var cachedNetCents: Int64 = 0
  @FocusState private var isSearchFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var cacheKey: LedgerCacheKey {
    var hasher = Hasher()
    for tx in state.transactions.prefix(20) {
      hasher.combine(tx.id)
      hasher.combine(tx.categoryId)
      hasher.combine(tx.kind.rawValue)
    }
    hasher.combine(state.transactions.count)
    return LedgerCacheKey(
      txCount: state.transactions.count,
      txFingerprint: hasher.finalize(),
      accountFilter: state.accountFilter,
      selectedMonth: state.selectedMonth,
      categoryFilter: state.selectedCategoryFilter,
      searchQuery: state.searchQuery,
      sortField: sortField,
      sortAscending: sortAscending
    )
  }

  private var hasFilters: Bool {
    state.selectedCategoryFilter != nil
      || !state.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var activeCategoryLabel: String {
    guard let catFilter = state.selectedCategoryFilter else { return "All Categories" }
    if catFilter == "__uncategorized__" { return "Uncategorized" }
    return state.categoryMap[catFilter]?.name ?? "Category"
  }

  var body: some View {
    ZStack {
      EditorialCanvas(
        primaryGlow: AppTheme.neutralAccent,
        secondaryGlow: AppTheme.incomeColor,
        glowX: 0.25
      )

      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          HStack(alignment: .bottom, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
              SplitMoneyText(
                cents: cachedNetCents,
                redacted: state.privacyMode,
                wholeSize: 44,
                fractionSize: 24,
                showPlus: true,
                color: state.privacyMode
                  ? EditorialPalette.mutedText
                  : (cachedNetCents >= 0 ? .primary : EditorialPalette.terracottaText),
                tracking: -1.4
              )

              HStack(spacing: 12) {
                Text("\(cachedFiltered.count.formatted()) transaction\(cachedFiltered.count == 1 ? "" : "s")")
                  .monospacedDigit()
                EditorialDot()
                Text(state.selectedMonth.isEmpty ? "All months" : DateHelpers.monthLabel(state.selectedMonth))
                EditorialDot()
                Text(state.accountFilter.isEmpty ? "All accounts" : (state.accountMap[state.accountFilter]?.name ?? "Account"))
              }
              .font(.system(size: 13.5))
              .foregroundStyle(EditorialPalette.mutedText)
            }

            Spacer()

            categoryMenuPill
          }

          EditorialRule()

          HStack(spacing: 12) {
            EditorialSearchField(
              placeholder: "Search merchant, bank text, or category…",
              text: $state.searchQuery,
              focus: $isSearchFocused,
              accent: EditorialPalette.slateBright
            )
            .frame(minWidth: 220, maxWidth: 380)

            Spacer()

            HStack(spacing: 4) {
              ForEach(LedgerSortField.allCases) { field in
                EditorialSortPill(
                  label: field.label,
                  active: sortField == field,
                  ascending: sortAscending
                ) {
                  withAnimation(editorialMotion(.easeOut(duration: 0.14), reduceMotion: reduceMotion)) {
                    if sortField == field {
                      sortAscending.toggle()
                    } else {
                      sortField = field
                      sortAscending = (field == .merchant)
                    }
                  }
                }
              }
            }
          }

          if hasFilters {
            HStack(spacing: 8) {
              if state.selectedCategoryFilter != nil {
                EditorialFilterChip(
                  label: activeCategoryLabel,
                  accent: AppTheme.neutralAccent,
                  accentText: EditorialPalette.slateBright
                ) {
                  state.selectedCategoryFilter = nil
                }
              }
              let q = state.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
              if !q.isEmpty {
                EditorialFilterChip(
                  label: "“\(q)”",
                  accent: AppTheme.neutralAccent,
                  accentText: EditorialPalette.slateBright
                ) {
                  state.searchQuery = ""
                }
              }
              Button("Reset all") {
                state.selectedCategoryFilter = nil
                state.searchQuery = ""
              }
              .buttonStyle(.plain)
              .font(EditorialType.controlRegular)
              .foregroundStyle(EditorialPalette.mutedText)
              Spacer()
            }
          }

          if cachedFiltered.isEmpty {
            VStack(spacing: 12) {
              Image(systemName: "line.3.horizontal.decrease.circle")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(EditorialPalette.mutedText)
              Text("No transactions match these filters")
                .font(EditorialType.rowTitle.weight(.semibold))
              EditorialActionPill(
                title: "Reset filters",
                tint: AppTheme.neutralAccent.opacity(0.18),
                foreground: EditorialPalette.slateBright
              ) {
                state.selectedCategoryFilter = nil
                state.searchQuery = ""
              }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 48)
          } else if sortField == .date {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
              ForEach(cachedGroups) { group in
                Section {
                  ForEach(group.transactions) { tx in
                    rowView(tx)
                  }
                } header: {
                  EditorialMonthHeader(
                    label: group.label,
                    count: group.transactions.count,
                    totalCents: group.netCents,
                    redacted: state.privacyMode,
                    showPlus: true
                  )
                }
              }
            }
          } else {
            LazyVStack(alignment: .leading, spacing: 0) {
              ForEach(cachedFiltered) { tx in
                rowView(tx)
              }
            }
          }
        }
        .padding(.horizontal, 36)
        .padding(.top, 26)
        .padding(.bottom, 48)
        .frame(maxWidth: 1120, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
      }
      .scrollEdgeEffectStyle(.soft, for: .top)
    }
    .background(keyboardShortcuts)
    .onAppear(perform: recomputeCache)
    .onChange(of: cacheKey) { _, _ in recomputeCache() }
  }

  private func recomputeCache() {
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

    let sorted = base.sorted { lhs, rhs in
      let ordered: Bool
      switch sortField {
      case .date:
        ordered = lhs.postedDate != rhs.postedDate
          ? lhs.postedDate < rhs.postedDate
          : lhs.id < rhs.id
      case .amount:
        ordered = lhs.amountCents < rhs.amountCents
      case .merchant:
        ordered = lhs.cleanMerchant.localizedCaseInsensitiveCompare(rhs.cleanMerchant) == .orderedAscending
      }
      return sortAscending ? ordered : !ordered
    }

    let dict = Dictionary(grouping: sorted) { $0.yearMonth }
    let keys = sortAscending ? dict.keys.sorted() : dict.keys.sorted(by: >)
    cachedGroups = keys.map { ym in
      let txs = dict[ym] ?? []
      let net = txs
        .filter { $0.kind != .transfer && $0.kind != .ignored }
        .reduce(Int64(0)) { $0 + $1.amountCents }
      return LedgerMonthGroup(
        yearMonth: ym,
        label: DateHelpers.monthLabel(ym),
        transactions: txs,
        netCents: net
      )
    }

    cachedFiltered = sorted
    cachedNetCents = sorted
      .filter { $0.kind != .transfer && $0.kind != .ignored }
      .reduce(0) { $0 + $1.amountCents }
  }

  private var keyboardShortcuts: some View {
    Group {
      Button("") { isSearchFocused = true }
        .keyboardShortcut("f", modifiers: .command)
      Button("") {
        if expandedTxID != nil {
          withAnimation(editorialMotion(.spring(duration: 0.22, bounce: 0.1), reduceMotion: reduceMotion)) {
            expandedTxID = nil
          }
        } else if !state.searchQuery.isEmpty {
          state.searchQuery = ""
        }
      }
      .keyboardShortcut(.escape, modifiers: [])
    }
    .labelsHidden()
    .frame(width: 0, height: 0)
    .opacity(0)
    .accessibilityHidden(true)
  }

  private var categoryMenuPill: some View {
    EditorialMenuPill(
      label: activeCategoryLabel,
      isActive: state.selectedCategoryFilter != nil,
      activeTint: AppTheme.neutralAccent
    ) {
      Button {
        state.selectedCategoryFilter = nil
      } label: {
        HStack {
          Text("All Categories")
          if state.selectedCategoryFilter == nil { Image(systemName: "checkmark") }
        }
      }
      Button {
        state.selectedCategoryFilter = "__uncategorized__"
      } label: {
        HStack {
          Text("Uncategorized")
          if state.selectedCategoryFilter == "__uncategorized__" { Image(systemName: "checkmark") }
        }
      }
      Divider()
      ForEach(state.categories) { cat in
        Button {
          state.selectedCategoryFilter = cat.id
        } label: {
          HStack {
            Text(cat.name)
            if state.selectedCategoryFilter == cat.id { Image(systemName: "checkmark") }
          }
        }
      }
    }
  }

  private func rowView(_ tx: Transaction) -> some View {
    EditorialLedgerRow(
      tx: tx,
      category: tx.categoryId.flatMap { state.categoryMap[$0] },
      accountName: state.accountMap[tx.accountId]?.name ?? "Account",
      allCategories: state.categories,
      isExpanded: expandedTxID == tx.id,
      redacted: state.privacyMode,
      onToggle: {
        withAnimation(editorialMotion(.spring(duration: 0.25, bounce: 0.12), reduceMotion: reduceMotion)) {
          expandedTxID = expandedTxID == tx.id ? nil : tx.id
        }
      },
      onSelectCategory: { categoryId in
        state.categorizeTransaction(tx, categoryId: categoryId)
      },
      onChangeKind: { kind in
        var updated = tx
        updated.kind = kind
        updated.isReviewed = true
        state.updateTransaction(updated)
      },
      onCopy: { text, msg in
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        state.showToast(msg)
      },
      onFilterMerchant: {
        state.searchQuery = tx.cleanMerchant
      }
    )
  }
}

private struct EditorialLedgerRow: View {
  let tx: Transaction
  let category: PicaCore.Category?
  let accountName: String
  let allCategories: [PicaCore.Category]
  let isExpanded: Bool
  let redacted: Bool
  let onToggle: () -> Void
  let onSelectCategory: (String?) -> Void
  let onChangeKind: (TransactionKind) -> Void
  let onCopy: (String, String) -> Void
  let onFilterMerchant: () -> Void

  @State private var isHovered = false

  private var tint: Color {
    if tx.kind == .transfer { return EditorialPalette.slateBright }
    if tx.kind == .ignored { return EditorialPalette.mutedText }
    if let category { return EditorialPalette.accessibleText(for: category.colorHex) }
    if tx.amountCents > 0 { return EditorialPalette.emeraldText }
    return EditorialPalette.terracottaText
  }

  private var symbol: String {
    EditorialGlyphs.forCategory(category?.name ?? tx.cleanMerchant, kind: tx.kind)
  }

  private var amountColor: Color {
    if redacted || tx.kind == .transfer || tx.kind == .ignored {
      return EditorialPalette.mutedText
    }
    return tx.amountCents > 0 ? EditorialPalette.emeraldText : .primary
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button(action: onToggle) {
        HStack(spacing: 14) {
          EditorialIconTile(symbol: symbol, tint: tint, size: 36)

          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
              Text(tx.cleanMerchant)
                .font(EditorialType.rowTitle)
                .foregroundStyle(tx.kind == .ignored ? EditorialPalette.mutedText : .primary)
                .lineLimit(1)

              if tx.kind == .transfer {
                Text("Transfer")
                  .font(EditorialType.badge)
                  .foregroundStyle(EditorialPalette.slateBright)
                  .padding(.horizontal, 7)
                  .padding(.vertical, 1.5)
                  .background(Capsule().fill(AppTheme.neutralAccent.opacity(0.16)))
              } else if tx.kind == .ignored {
                Text("Ignored")
                  .font(EditorialType.badge)
                  .foregroundStyle(EditorialPalette.mutedText)
                  .padding(.horizontal, 7)
                  .padding(.vertical, 1.5)
                  .background(Capsule().fill(EditorialPalette.subtleFill))
              } else if let category {
                HStack(spacing: 5) {
                  Circle().fill(Color(hex: category.colorHex)).frame(width: 6, height: 6).accessibilityHidden(true)
                  Text(category.name)
                }
                .font(EditorialType.badge)
                .foregroundStyle(EditorialPalette.accessibleText(for: category.colorHex))
                .padding(.horizontal, 7.5)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(Color(hex: category.colorHex).opacity(0.13)))
              } else {
                Text("Uncategorized")
                  .font(EditorialType.badge)
                  .foregroundStyle(EditorialPalette.terracottaText)
                  .padding(.horizontal, 7.5)
                  .padding(.vertical, 1.5)
                  .background(Capsule().fill(AppTheme.expenseColor.opacity(0.14)))
              }
            }

            HStack(spacing: 6) {
              Text(DateHelpers.shortDateLabel(tx.postedDate)).monospacedDigit()
              EditorialDot()
              Text(accountName).lineLimit(1)
            }
            .font(EditorialType.meta)
            .foregroundStyle(EditorialPalette.mutedText)
          }

          Spacer(minLength: 16)

          if isHovered || isExpanded {
            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
              .font(.system(size: 11, weight: .semibold))
              .foregroundStyle(EditorialPalette.mutedText)
              .accessibilityHidden(true)
          }

          SplitMoneyText(
            cents: tx.amountCents,
            redacted: redacted,
            wholeSize: 15,
            fractionSize: 12,
            showPlus: tx.amountCents > 0,
            color: amountColor
          )
          .opacity(tx.kind == .transfer || tx.kind == .ignored ? 0.65 : 1.0)
          .frame(minWidth: 96, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10.5)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .onHover { isHovered = $0 }
      .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
      .contextMenu {
        Button("Copy Merchant") { onCopy(tx.cleanMerchant, "Copied merchant name.") }
        Button("Copy Raw Bank Text") { onCopy(tx.rawDescription, "Copied raw bank description.") }
        Divider()
        Button("Filter to Similar", action: onFilterMerchant)
      }

      if isExpanded {
        VStack(alignment: .leading, spacing: 12) {
          Text(tx.rawDescription)
            .font(EditorialType.mono)
            .foregroundStyle(.primary)
            .textSelection(.enabled)

          HStack(spacing: 6) {
            Text("Type")
              .font(EditorialType.metaStrong)
              .foregroundStyle(EditorialPalette.mutedText)
              .padding(.trailing, 4)
            ForEach(TransactionKind.allCases) { kind in
              let active = tx.kind == kind
              Button {
                onChangeKind(kind)
              } label: {
                Text(kind.label)
                  .font(EditorialType.badge.weight(active ? .semibold : .medium))
                  .foregroundStyle(active ? .primary : EditorialPalette.mutedText)
                  .padding(.horizontal, 11)
                  .padding(.vertical, 4.5)
                  .background(Capsule().fill(active ? AppTheme.neutralAccent.opacity(0.22) : EditorialPalette.subtleFill))
                  .overlay(
                    Capsule().strokeBorder(active ? EditorialPalette.slateBright.opacity(0.45) : EditorialPalette.hairline, lineWidth: 0.7)
                  )
              }
              .buttonStyle(.plain)
              .accessibilityAddTraits(active ? [.isSelected] : [])
            }
          }

          if tx.kind != .transfer {
            ScrollView(.horizontal, showsIndicators: false) {
              HStack(spacing: 6) {
                Button {
                  onSelectCategory(nil)
                } label: {
                  Text("None")
                    .font(EditorialType.badge.weight(tx.categoryId == nil ? .semibold : .medium))
                    .foregroundStyle(tx.categoryId == nil ? .primary : EditorialPalette.mutedText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(Capsule().fill(tx.categoryId == nil ? EditorialPalette.subtleFill.opacity(2) : EditorialPalette.subtleFill))
                    .overlay(Capsule().strokeBorder(EditorialPalette.hairline, lineWidth: 0.7))
                }
                .buttonStyle(.plain)

                ForEach(allCategories) { cat in
                  let active = tx.categoryId == cat.id
                  Button {
                    onSelectCategory(cat.id)
                  } label: {
                    HStack(spacing: 5) {
                      Circle().fill(Color(hex: cat.colorHex)).frame(width: 6, height: 6).accessibilityHidden(true)
                      Text(cat.name)
                    }
                    .font(EditorialType.badge.weight(active ? .semibold : .medium))
                    .foregroundStyle(active ? EditorialPalette.accessibleText(for: cat.colorHex) : EditorialPalette.mutedText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(Capsule().fill(active ? Color(hex: cat.colorHex).opacity(0.20) : EditorialPalette.subtleFill))
                    .overlay(
                      Capsule().strokeBorder(active ? Color(hex: cat.colorHex).opacity(0.55) : EditorialPalette.hairline, lineWidth: 0.7)
                    )
                  }
                  .buttonStyle(.plain)
                  .accessibilityAddTraits(active ? [.isSelected] : [])
                }
              }
            }
          }

          HStack(spacing: 8) {
            EditorialActionPill(title: "Copy Raw Text", icon: "doc.on.doc") {
              onCopy(tx.rawDescription, "Copied raw bank description.")
            }
            EditorialActionPill(title: "Filter Similar", icon: "line.3.horizontal.decrease") {
              onFilterMerchant()
            }
            Spacer()
          }
        }
        .padding(.leading, 62)
        .padding(.trailing, 14)
        .padding(.bottom, 14)
        .padding(.top, 2)
        .transition(.opacity.combined(with: .move(edge: .top)))
      }
    }
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(
          isExpanded
            ? AppTheme.neutralAccent.opacity(0.09)
            : (isHovered ? EditorialPalette.hoverFill : .clear)
        )
    )
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(isExpanded ? AppTheme.neutralAccent.opacity(0.28) : .clear, lineWidth: 0.75)
    )
    .overlay(alignment: .bottom) {
      if !isExpanded {
        EditorialRule(opacity: 0.55)
          .padding(.leading, 62)
          .padding(.trailing, 12)
      }
    }
    .padding(.vertical, isExpanded ? 3 : 0)
  }
}
