import PicaCore
import SwiftUI

// MARK: - Recurring View

struct RecurringView: View {
  @Bindable var state: AppState

  private var estimatedMonthly: Int64 {
    state.recurringSeries.reduce(0) { $0 + $1.estimatedMonthlyCents }
  }

  private var maxMonthly: Int64 {
    state.recurringSeries.map(\.estimatedMonthlyCents).max() ?? 1
  }

  var body: some View {
    ZStack {
      EditorialCanvas(
        primaryGlow: AppTheme.incomeColor,
        secondaryGlow: AppTheme.neutralAccent,
        glowX: 0.25
      )

      ScrollView {
        VStack(alignment: .leading, spacing: 26) {
          VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
              SplitMoneyText(
                cents: estimatedMonthly,
                redacted: state.privacyMode,
                wholeSize: EditorialType.heroWhole,
                fractionSize: EditorialType.heroFraction,
                tracking: -1.8
              )
              Text("/ month")
                .font(.title3.weight(.medium))
                .foregroundStyle(EditorialPalette.mutedText)
            }

            HStack(spacing: 14) {
              Text("\(MoneyFormatter.format(cents: estimatedMonthly * 12, wholeDollars: true, redacted: state.privacyMode)) annualized")
                .monospacedDigit()
              EditorialDot()
              Text("\(state.recurringSeries.count) detected series")
                .monospacedDigit()
              EditorialDot()
              Text("Matched by merchant & steady cadence")
            }
            .font(.system(size: 13.5))
            .foregroundStyle(EditorialPalette.mutedText)
          }

          EditorialRule()

          if state.recurringSeries.isEmpty {
            VStack(spacing: 12) {
              EditorialIconTile(symbol: "repeat", tint: EditorialPalette.mutedText, size: 52)
              Text("No recurring series yet")
                .font(.title3.weight(.semibold))
              Text("Import at least 2 months of exports to detect monthly bills and subscriptions locally.")
                .font(EditorialType.body)
                .foregroundStyle(EditorialPalette.mutedText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 52)
          } else {
            LazyVStack(spacing: 2) {
              ForEach(state.recurringSeries) { series in
                let cat = series.categoryId.flatMap { state.categoryMap[$0] }
                let tint = cat.map { EditorialPalette.accessibleText(for: $0.colorHex) } ?? EditorialPalette.uncategorized
                let barColor = cat.map { Color(hex: $0.colorHex) } ?? EditorialPalette.uncategorized

                VStack(alignment: .leading, spacing: 8) {
                  HStack(spacing: 14) {
                    EditorialIconTile(
                      symbol: EditorialGlyphs.forCategory(cat?.name ?? series.merchant),
                      tint: tint,
                      size: 38
                    )

                    VStack(alignment: .leading, spacing: 3) {
                      HStack(spacing: 8) {
                        Text(series.merchant)
                          .font(.system(size: 15, weight: .medium))
                          .foregroundStyle(.primary)
                        Text(series.cadence.label)
                          .font(EditorialType.badge)
                          .foregroundStyle(EditorialPalette.mutedText)
                          .padding(.horizontal, 8)
                          .padding(.vertical, 2)
                          .background(Capsule().fill(EditorialPalette.subtleFill))
                      }

                      HStack(spacing: 6) {
                        Text("\(series.occurrences) charges").monospacedDigit()
                        EditorialDot()
                        Text("Next ~\(DateHelpers.shortDateLabel(series.nextExpectedDate))")
                        if let catName = cat?.name {
                          EditorialDot()
                          Text(catName)
                        }
                      }
                      .font(EditorialType.meta)
                      .foregroundStyle(EditorialPalette.mutedText)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                      SplitMoneyText(
                        cents: abs(series.averageAmountCents),
                        redacted: state.privacyMode,
                        wholeSize: 15.5,
                        fractionSize: 12
                      )
                      if series.cadence != .monthly {
                        Text("\(MoneyFormatter.format(cents: series.estimatedMonthlyCents, redacted: state.privacyMode))/mo")
                          .font(EditorialType.meta)
                          .foregroundStyle(EditorialPalette.mutedText)
                          .monospacedDigit()
                      } else {
                        Text("\(MoneyFormatter.format(cents: series.estimatedMonthlyCents * 12, wholeDollars: true, redacted: state.privacyMode))/yr")
                          .font(EditorialType.meta)
                          .foregroundStyle(EditorialPalette.mutedText)
                          .monospacedDigit()
                      }
                    }
                  }

                  GeometryReader { geo in
                    ZStack(alignment: .leading) {
                      Capsule().fill(EditorialPalette.hairline)
                      Capsule()
                        .fill(barColor.opacity(0.85))
                        .frame(width: max(5, geo.size.width * (Double(series.estimatedMonthlyCents) / Double(max(1, maxMonthly)))))
                    }
                  }
                  .frame(height: 3.5)
                  .padding(.leading, 52)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) {
                  EditorialRule(opacity: 0.45)
                    .padding(.leading, 64)
                    .padding(.trailing, 12)
                }
              }
            }
          }
        }
        .padding(.horizontal, 36)
        .padding(.top, 26)
        .padding(.bottom, 48)
        .frame(maxWidth: 1000, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
      }
      .scrollEdgeEffectStyle(.soft, for: .top)
    }
  }
}

// MARK: - Triage View (Inbox Zero Editorial Flow)

struct TriageView: View {
  @Bindable var state: AppState
  @State private var rememberRule = true
  @State private var merchantDraft = ""
  @State private var patternDraft = ""
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var currentItem: Transaction? {
    state.uncategorizedTransactions.first
  }

  private var totalToTriage: Int {
    state.uncategorizedTransactions.count + state.transferCandidates.count
  }

  var body: some View {
    ZStack {
      EditorialCanvas(
        primaryGlow: totalToTriage == 0 ? AppTheme.incomeColor : AppTheme.expenseColor,
        secondaryGlow: AppTheme.neutralAccent,
        glowX: 0.5
      )

      ScrollView {
        VStack(alignment: .leading, spacing: 26) {
          VStack(alignment: .leading, spacing: 8) {
            Text(totalToTriage == 0 ? "Inbox zero" : "\(totalToTriage) to review")
              .font(.system(size: 42, weight: .semibold, design: .rounded))
              .tracking(-1.2)
            Text(
              totalToTriage == 0
                ? "Every transaction is categorized and no unlinked transfers remain."
                : "\(state.transferCandidates.count) suggested transfer\(state.transferCandidates.count == 1 ? "" : "s") · \(state.uncategorizedTransactions.count) uncategorized"
            )
            .font(.system(size: 14))
            .foregroundStyle(EditorialPalette.mutedText)
          }

          if !state.transferCandidates.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
              EditorialRule()

              HStack {
                Text("Suggested Transfers")
                  .font(EditorialType.sectionTitle)
                Spacer()
                Text("Linking removes double-counting from Cash Flow")
                  .font(EditorialType.meta)
                  .foregroundStyle(EditorialPalette.mutedText)
              }
              .padding(.top, 4)

              VStack(spacing: 4) {
                ForEach(state.transferCandidates) { candidate in
                  HStack(spacing: 14) {
                    EditorialIconTile(symbol: "arrow.left.arrow.right", tint: EditorialPalette.slateBright, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                      Text("\(state.accountMap[candidate.outflowTx.accountId]?.name ?? "Account") → \(state.accountMap[candidate.inflowTx.accountId]?.name ?? "Account")")
                        .font(EditorialType.rowTitle)
                      Text("\(DateHelpers.shortDateLabel(candidate.outflowTx.postedDate)) · \(candidate.daysApart)d apart · \(candidate.outflowTx.cleanMerchant)")
                        .font(EditorialType.meta)
                        .foregroundStyle(EditorialPalette.mutedText)
                        .lineLimit(1)
                    }
                    Spacer()
                    SplitMoneyText(
                      cents: abs(candidate.outflowTx.amountCents),
                      redacted: state.privacyMode,
                      wholeSize: 15,
                      fractionSize: 12
                    )
                    EditorialActionPill(title: "Link", tint: AppTheme.incomeColor) {
                      withAnimation(editorialMotion(.spring(duration: 0.25), reduceMotion: reduceMotion)) {
                        state.linkTransfer(candidate)
                      }
                    }
                    EditorialActionPill(title: "Dismiss") {
                      withAnimation(editorialMotion(.spring(duration: 0.25), reduceMotion: reduceMotion)) {
                        state.dismissTransfer(candidate)
                      }
                    }
                  }
                  .padding(.horizontal, 12)
                  .padding(.vertical, 10)
                  .overlay(alignment: .bottom) {
                    EditorialRule(opacity: 0.45)
                      .padding(.leading, 62)
                      .padding(.trailing, 12)
                  }
                }
              }
            }
          }

          if let tx = currentItem {
            VStack(alignment: .leading, spacing: 20) {
              HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                  Text(tx.cleanMerchant)
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .tracking(-0.4)
                  Text(tx.rawDescription)
                    .font(EditorialType.mono)
                    .foregroundStyle(EditorialPalette.mutedText)
                    .textSelection(.enabled)
                  HStack(spacing: 8) {
                    Text(DateHelpers.shortDateLabel(tx.postedDate))
                    EditorialDot()
                    Text(state.accountMap[tx.accountId]?.name ?? "Account")
                  }
                  .font(EditorialType.meta)
                  .foregroundStyle(EditorialPalette.mutedText)
                }

                Spacer()

                SplitMoneyText(
                  cents: tx.amountCents,
                  redacted: state.privacyMode,
                  wholeSize: 34,
                  fractionSize: 20,
                  showPlus: true,
                  color: state.privacyMode
                    ? EditorialPalette.mutedText
                    : (tx.amountCents > 0 ? EditorialPalette.emeraldText : .primary),
                  tracking: -0.9
                )
              }

              EditorialRule()

              VStack(alignment: .leading, spacing: 10) {
                Button {
                  withAnimation(editorialMotion(.easeOut(duration: 0.16), reduceMotion: reduceMotion)) {
                    rememberRule.toggle()
                  }
                } label: {
                  HStack(spacing: 8) {
                    Image(systemName: rememberRule ? "checkmark.circle.fill" : "circle")
                      .font(.system(size: 14))
                      .foregroundStyle(rememberRule ? EditorialPalette.emeraldBright : EditorialPalette.mutedText)
                    Text("Remember as rule for future imports")
                      .font(EditorialType.body.weight(.medium))
                      .foregroundStyle(.primary)
                  }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(rememberRule ? [.isSelected] : [])

                if rememberRule {
                  HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                      Text("If bank text contains")
                        .font(EditorialType.meta.weight(.medium))
                        .foregroundStyle(EditorialPalette.mutedText)
                      TextField("Match text", text: $patternDraft)
                        .textFieldStyle(.plain)
                        .font(EditorialType.mono)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(EditorialPalette.subtleFill))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                      Text("Clean merchant name")
                        .font(EditorialType.meta.weight(.medium))
                        .foregroundStyle(EditorialPalette.mutedText)
                      TextField("Merchant name", text: $merchantDraft)
                        .textFieldStyle(.plain)
                        .font(EditorialType.body)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(EditorialPalette.subtleFill))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
                    }
                  }
                }
              }

              let availableCats = state.categories.filter { cat in
                tx.amountCents > 0 ? (cat.group == .income || cat.group == .discretionary) : cat.group != .income
              }

              LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 10)], spacing: 10) {
                ForEach(availableCats) { category in
                  TriageCategoryPill(category: category) {
                    withAnimation(editorialMotion(.spring(duration: 0.25, bounce: 0.12), reduceMotion: reduceMotion)) {
                      state.categorizeTransaction(
                        tx,
                        categoryId: category.id,
                        merchantOverride: merchantDraft,
                        createRulePattern: rememberRule ? patternDraft : nil
                      )
                    }
                  }
                }
              }

              HStack {
                Text("\(state.uncategorizedTransactions.count) remaining in queue")
                  .font(EditorialType.meta)
                  .foregroundStyle(EditorialPalette.mutedText)
                  .monospacedDigit()
                Spacer()
                EditorialActionPill(title: "Ignore transaction", icon: "eye.slash") {
                  withAnimation(editorialMotion(.spring(duration: 0.25), reduceMotion: reduceMotion)) {
                    state.ignoreTransaction(tx)
                  }
                }
              }
            }
            .padding(26)
            .cardSurface()
            .onAppear { syncDrafts(for: tx) }
            .onChange(of: tx.id) { _, _ in syncDrafts(for: tx) }
          } else if state.transferCandidates.isEmpty {
            VStack(spacing: 12) {
              EditorialIconTile(symbol: "checkmark", tint: EditorialPalette.emeraldText, size: 56)
              Text("You’re all caught up")
                .font(.title3.weight(.semibold))
              Text("New imports will drop uncategorized rows and likely transfers right here.")
                .font(EditorialType.body)
                .foregroundStyle(EditorialPalette.mutedText)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 52)
          }
        }
        .padding(.horizontal, 36)
        .padding(.top, 26)
        .padding(.bottom, 48)
        .frame(maxWidth: 940, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
      }
      .scrollEdgeEffectStyle(.soft, for: .top)
    }
  }

  private func syncDrafts(for tx: Transaction) {
    merchantDraft = tx.cleanMerchant
    patternDraft = tx.cleanMerchant.uppercased()
  }
}

private struct TriageCategoryPill: View {
  let category: PicaCore.Category
  let action: () -> Void
  @State private var isHovered = false

  var body: some View {
    let baseColor = Color(hex: category.colorHex)
    let textTint = EditorialPalette.accessibleText(for: category.colorHex)
    Button(action: action) {
      HStack(spacing: 10) {
        EditorialIconTile(symbol: EditorialGlyphs.forCategory(category.name), tint: textTint, size: 30)
        Text(category.name)
          .font(EditorialType.body.weight(.medium))
          .foregroundStyle(.primary)
          .lineLimit(1)
        Spacer()
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 8)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(isHovered ? baseColor.opacity(0.16) : EditorialPalette.subtleFill)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .strokeBorder(isHovered ? baseColor.opacity(0.50) : EditorialPalette.hairline, lineWidth: 0.75)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .accessibilityHint("Categorizes this transaction as \(category.name)")
  }
}
