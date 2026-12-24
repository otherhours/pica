import PicaCore
import SwiftUI

struct RecurringView: View {
  @Bindable var state: AppState

  private var estimatedMonthly: Int64 {
    state.recurringSeries.reduce(0) { $0 + $1.estimatedMonthlyCents }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        HStack(spacing: 14) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Estimated Monthly Recurring")
              .font(.caption.weight(.medium))
              .foregroundStyle(.secondary)
            MoneyText(cents: estimatedMonthly, redacted: state.privacyMode)
              .font(.largeTitle.weight(.semibold))
          }
          Spacer()
          VStack(alignment: .trailing, spacing: 4) {
            Text("Annualized")
              .font(.caption.weight(.medium))
              .foregroundStyle(.secondary)
            MoneyText(cents: estimatedMonthly * 12, redacted: state.privacyMode, wholeDollars: true)
              .font(.title2.weight(.semibold))
              .foregroundStyle(.secondary)
          }
        }
        .padding(20)
        .cardSurface()

        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Text("Detected Subscriptions & Bills")
              .font(.headline)
            Spacer()
            Text("Heuristic: matching merchant, ±15% amount, regular cadence")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          Divider()

          if state.recurringSeries.isEmpty {
            ContentUnavailableView(
              "No recurring series yet",
              systemImage: "repeat",
              description: Text("Import at least 2 months of exports to spot monthly bills and subscriptions locally.")
            )
            .frame(minHeight: 220)
          } else {
            ForEach(state.recurringSeries) { series in
              HStack(spacing: 14) {
                let cat = series.categoryId.flatMap { state.categoryMap[$0] }
                Circle()
                  .fill(Color(hex: cat?.colorHex ?? "#8E8E93"))
                  .frame(width: 10, height: 10)

                VStack(alignment: .leading, spacing: 2) {
                  Text(series.merchant)
                    .font(.body.weight(.medium))
                  HStack(spacing: 8) {
                    Text(series.cadence.label)
                      .font(.caption2.weight(.medium))
                      .padding(.horizontal, 6)
                      .padding(.vertical, 2)
                      .background(Capsule().fill(Color.primary.opacity(0.07)))
                    Text("\(series.occurrences) charges")
                      .font(.caption)
                      .foregroundStyle(.secondary)
                    Text("· Next ~\(DateHelpers.shortDateLabel(series.nextExpectedDate))")
                      .font(.caption)
                      .foregroundStyle(.secondary)
                  }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                  MoneyText(cents: abs(series.averageAmountCents), redacted: state.privacyMode)
                    .font(.body.weight(.semibold))
                  if series.cadence != .monthly {
                    Text("\(MoneyFormatter.format(cents: series.estimatedMonthlyCents, redacted: state.privacyMode))/mo")
                      .font(.caption2)
                      .foregroundStyle(.secondary)
                  }
                }
              }
              .padding(.vertical, 6)
              Divider().opacity(0.5)
            }
          }
        }
        .padding(20)
        .cardSurface()
      }
      .padding(24)
    }
    .scrollEdgeEffectStyle(.soft, for: .top)
  }
}

struct TriageView: View {
  @Bindable var state: AppState
  @State private var rememberRule = true
  @State private var merchantDraft = ""
  @State private var patternDraft = ""

  private var currentItem: Transaction? {
    state.uncategorizedTransactions.first
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        // Section 1: Internal Transfers
        if !state.transferCandidates.isEmpty {
          VStack(alignment: .leading, spacing: 12) {
            HStack {
              Label("Suggested Internal Transfers", systemImage: "arrow.left.arrow.right")
                .font(.headline)
              Spacer()
              Text("Linking removes double-counting from Cash Flow")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Divider()

            ForEach(state.transferCandidates) { candidate in
              HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                  Text("\(state.accountMap[candidate.outflowTx.accountId]?.name ?? "Account")  →  \(state.accountMap[candidate.inflowTx.accountId]?.name ?? "Account")")
                    .font(.callout.weight(.semibold))
                  Text("\(DateHelpers.shortDateLabel(candidate.outflowTx.postedDate)) · \(candidate.daysApart)d apart · \(candidate.outflowTx.cleanMerchant)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer()
                MoneyText(cents: abs(candidate.outflowTx.amountCents), redacted: state.privacyMode)
                  .font(.callout.weight(.semibold))
                Button("Link") {
                  state.linkTransfer(candidate)
                }
                .buttonStyle(.glassProminent)
                .tint(AppTheme.incomeColor)
                .controlSize(.small)
                Button("Dismiss") {
                  state.dismissTransfer(candidate)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
              }
              .padding(.vertical, 4)
            }
          }
          .padding(20)
          .cardSurface()
        }

        // Section 2: Uncategorized Single-Card Queue
        VStack(alignment: .leading, spacing: 14) {
          HStack {
            Label("Uncategorized Queue", systemImage: "tray.full")
              .font(.headline)
            Spacer()
            if !state.uncategorizedTransactions.isEmpty {
              Text("\(state.uncategorizedTransactions.count) remaining")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
          }
          Divider()

          if let tx = currentItem {
            VStack(alignment: .leading, spacing: 16) {
              HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                  Text(tx.cleanMerchant)
                    .font(.title2.weight(.semibold))
                  Text(tx.rawDescription)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                  Text("\(DateHelpers.shortDateLabel(tx.postedDate))  ·  \(state.accountMap[tx.accountId]?.name ?? "Account")")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                }
                Spacer()
                MoneyText(cents: tx.amountCents, redacted: state.privacyMode, showPlus: true, colored: true)
                  .font(.title.weight(.semibold))
              }

              // Optional Rule Creator
              VStack(alignment: .leading, spacing: 8) {
                Toggle("Remember as rule for future imports", isOn: $rememberRule)
                  .font(.callout)
                if rememberRule {
                  HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                      Text("If bank text contains")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                      TextField("Match text", text: $patternDraft)
                        .textFieldStyle(.roundedBorder)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                      Text("Clean merchant name")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                      TextField("Merchant name", text: $merchantDraft)
                        .textFieldStyle(.roundedBorder)
                    }
                  }
                }
              }
              .padding(12)
              .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))

              Text("Pick a category")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)

              let availableCats = state.categories.filter { cat in
                tx.amountCents > 0 ? (cat.group == .income || cat.group == .discretionary) : cat.group != .income
              }

              GlassEffectContainer(spacing: 10) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 10)], spacing: 10) {
                  ForEach(availableCats) { category in
                    Button {
                      state.categorizeTransaction(
                        tx,
                        categoryId: category.id,
                        merchantOverride: merchantDraft,
                        createRulePattern: rememberRule ? patternDraft : nil
                      )
                    } label: {
                      HStack(spacing: 8) {
                        Circle()
                          .fill(Color(hex: category.colorHex))
                          .frame(width: 9, height: 9)
                        Text(category.name)
                          .font(.callout)
                          .lineLimit(1)
                        Spacer()
                      }
                      .padding(.horizontal, 12)
                      .padding(.vertical, 9)
                      .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 11))
                    }
                    .buttonStyle(.plain)
                  }
                }
              }

              HStack {
                Spacer()
                Button("Ignore Transaction") {
                  state.ignoreTransaction(tx)
                }
                .buttonStyle(.glass)
                .controlSize(.small)
              }
            }
            .onAppear { syncDrafts(for: tx) }
            .onChange(of: tx.id) { _, _ in syncDrafts(for: tx) }
          } else if state.transferCandidates.isEmpty {
            ContentUnavailableView(
              "Inbox zero",
              systemImage: "checkmark.circle",
              description: Text("Every transaction is categorized and no unlinked transfers remain.")
            )
            .frame(minHeight: 240)
          } else {
            Text("All transactions are categorized! Review the suggested transfers above.")
              .font(.callout)
              .foregroundStyle(.secondary)
          }
        }
        .padding(20)
        .cardSurface()
      }
      .padding(24)
    }
    .scrollEdgeEffectStyle(.soft, for: .top)
  }

  private func syncDrafts(for tx: Transaction) {
    merchantDraft = tx.cleanMerchant
    patternDraft = tx.cleanMerchant.uppercased()
  }
}
