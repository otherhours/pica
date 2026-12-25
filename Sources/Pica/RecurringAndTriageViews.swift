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
                let tint = EditorialPalette.terracottaText
                let barColor = AppTheme.expenseColor

                VStack(alignment: .leading, spacing: 8) {
                  HStack(spacing: 14) {
                    EditorialIconTile(
                      symbol: EditorialGlyphs.forMerchant(series.merchant),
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

                        let effectiveClass = DiscretionaryAnalytics.effectiveSpendClass(
                          forSeries: series.merchant,
                          transactions: state.transactions
                        )
                        Button {
                          let next: SpendClass = effectiveClass == .fixed ? .discretionary : .fixed
                          state.setMerchantSpendClass(merchant: series.merchant, spendClass: next)
                        } label: {
                          Text(effectiveClass.label)
                            .font(EditorialType.badge)
                            .foregroundStyle(effectiveClass == .fixed ? EditorialPalette.slateBright : EditorialPalette.terracottaText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(
                              Capsule().fill(
                                (effectiveClass == .fixed ? AppTheme.neutralAccent : AppTheme.expenseColor).opacity(0.15)
                              )
                            )
                        }
                        .buttonStyle(.plain)
                        .help("Click to count \(series.merchant) as \(effectiveClass == .fixed ? "Discretionary" : "Fixed") in Spending")
                      }

                      HStack(spacing: 6) {
                        Text("\(series.occurrences) charges").monospacedDigit()
                        EditorialDot()
                        Text("Next ~\(DateHelpers.shortDateLabel(series.nextExpectedDate))")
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

// MARK: - Transfers View

struct TriageView: View {
  @Bindable var state: AppState
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ZStack {
      EditorialCanvas(
        primaryGlow: state.transferCandidates.isEmpty ? AppTheme.incomeColor : AppTheme.neutralAccent,
        secondaryGlow: AppTheme.incomeColor,
        glowX: 0.5
      )

      ScrollView {
        VStack(alignment: .leading, spacing: 26) {
          HStack(alignment: .bottom, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
              Text(
                state.transferCandidates.isEmpty
                  ? "No suggested transfers"
                  : "\(state.transferCandidates.count) suggested transfer\(state.transferCandidates.count == 1 ? "" : "s")"
              )
              .font(.system(size: 42, weight: .semibold, design: .rounded))
              .tracking(-1.2)
              Text(
                state.transferCandidates.isEmpty
                  ? "Equal-and-opposite moves across accounts are matched here so cash flow never double-counts."
                  : "Linking removes double-counting from Cash Flow, Spending, and Flows."
              )
              .font(.system(size: 14))
              .foregroundStyle(EditorialPalette.mutedText)
            }

            Spacer()

            if state.highConfidenceTransferCount > 0 {
              EditorialActionPill(
                title: "Auto-link \(state.highConfidenceTransferCount) confident",
                icon: "arrow.left.arrow.right",
                tint: AppTheme.neutralAccent
              ) {
                state.autoLinkTransfers()
              }
            }
          }

          if !state.transferCandidates.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
              EditorialRule()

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
          } else {
            VStack(spacing: 12) {
              EditorialIconTile(symbol: "checkmark", tint: EditorialPalette.emeraldText, size: 56)
              Text("All clear")
                .font(.title3.weight(.semibold))
              Text("New imports will surface likely internal transfers right here.")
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
}
