import PicaCore
import SwiftUI

struct AmazonImportSheet: View {
  @Bindable var state: AppState
  let pending: PendingAmazonImport
  @Environment(\.dismiss) private var dismiss

  private var preview: AmazonImportPreview { pending.preview }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        EditorialIconTile(symbol: "shippingbox.fill", tint: EditorialPalette.terracottaText, size: 40)
        VStack(alignment: .leading, spacing: 2) {
          Text("Import Amazon History")
            .font(.system(size: 18, weight: .semibold, design: .rounded))
          Text("\(preview.sourceFilename) · \(preview.totalRows.formatted()) rows")
            .font(EditorialType.meta)
            .foregroundStyle(EditorialPalette.mutedText)
        }
        Spacer()
        Text("Amazon CSV")
          .font(EditorialType.badge.weight(.semibold))
          .foregroundStyle(EditorialPalette.terracottaText)
          .padding(.horizontal, 10)
          .padding(.vertical, 4)
          .background(Capsule().fill(AppTheme.expenseColor.opacity(0.15)))
      }
      .padding(20)

      EditorialRule()

      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          VStack(alignment: .leading, spacing: 4) {
            SplitMoneyText(
              cents: preview.estimatedTotalCents,
              redacted: state.privacyMode,
              wholeSize: 36,
              fractionSize: 20,
              tracking: -1.1
            )
            HStack(spacing: 10) {
              Text("\(preview.uniqueOrderCount.formatted()) orders")
              EditorialDot()
              Text("\((preview.itemizedRowCount + preview.summaryOnlyCount).formatted()) items kept")
              EditorialDot()
              Text(rangeSubtitle)
            }
            .font(EditorialType.meta)
            .foregroundStyle(EditorialPalette.mutedText)
            .monospacedDigit()
          }

          VStack(alignment: .leading, spacing: 8) {
            Label("Stored separately from bank accounts", systemImage: "lock.shield.fill")
              .font(EditorialType.rowTitle.weight(.semibold))
              .foregroundStyle(EditorialPalette.emeraldText)
            Text("Amazon orders stay in their own local table so they never double-count against credit card or checking exports.")
              .font(EditorialType.meta)
              .foregroundStyle(EditorialPalette.mutedText)

            if preview.collapsedSummaryCount > 0 || preview.summaryOnlyCount > 0 || preview.zeroAmountCount > 0 || preview.skippedCount > 0 {
              EditorialRule(opacity: 0.7)
                .padding(.vertical, 4)
              VStack(alignment: .leading, spacing: 6) {
                if preview.collapsedSummaryCount > 0 {
                  bullet(
                    icon: "arrow.triangle.merge",
                    color: EditorialPalette.emeraldText,
                    text: "\(preview.collapsedSummaryCount.formatted()) overlapping order summary row\(preview.collapsedSummaryCount == 1 ? "" : "s") collapsed (keeping itemized lines)"
                  )
                }
                if preview.summaryOnlyCount > 0 {
                  bullet(
                    icon: "doc.text",
                    color: EditorialPalette.slateBright,
                    text: "\(preview.summaryOnlyCount.formatted()) summary-only row\(preview.summaryOnlyCount == 1 ? "" : "s") kept"
                  )
                }
                if preview.zeroAmountCount > 0 {
                  bullet(
                    icon: "eye.slash",
                    color: EditorialPalette.mutedText,
                    text: "\(preview.zeroAmountCount.formatted()) $0.00 row\(preview.zeroAmountCount == 1 ? "" : "s") imported (hidden by default)"
                  )
                }
                if preview.skippedCount > 0 {
                  bullet(
                    icon: "exclamationmark.triangle",
                    color: EditorialPalette.terracottaText,
                    text: "\(preview.skippedCount.formatted()) row\(preview.skippedCount == 1 ? "" : "s") skipped (cancelled, unshipped, or missing required fields)"
                  )
                }
              }
            }
          }
          .padding(16)
          .frame(maxWidth: .infinity, alignment: .leading)
          .cardSurface()

          VStack(alignment: .leading, spacing: 8) {
            Text("Sample Parsed Items")
              .font(EditorialType.metaStrong)
              .foregroundStyle(EditorialPalette.mutedText)

            if preview.sampleItems.isEmpty {
              Text("No valid rows found in this file.")
                .font(EditorialType.body)
                .foregroundStyle(EditorialPalette.mutedText)
            } else {
              VStack(spacing: 0) {
                ForEach(Array(preview.sampleItems.enumerated()), id: \.element.id) { idx, item in
                  HStack(spacing: 12) {
                    Text(item.purchasedDate)
                      .font(EditorialType.meta.monospacedDigit())
                      .foregroundStyle(EditorialPalette.mutedText)
                      .frame(width: 86, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                      Text(item.shortTitle)
                        .font(EditorialType.body.weight(.medium))
                        .lineLimit(1)
                      HStack(spacing: 6) {
                        Text(item.orderId)
                          .font(EditorialType.mono)
                          .foregroundStyle(EditorialPalette.mutedText)
                        if item.isSummary {
                          Text("Summary")
                            .font(EditorialType.badge)
                            .foregroundStyle(EditorialPalette.slateBright)
                        } else if let qty = item.quantity, qty > 1 {
                          Text("×\(qty)")
                            .font(EditorialType.badge)
                            .foregroundStyle(EditorialPalette.mutedText)
                        }
                      }
                    }
                    Spacer()
                    SplitMoneyText(
                      cents: item.amountCents,
                      redacted: state.privacyMode,
                      wholeSize: 13.5,
                      fractionSize: 11.5
                    )
                  }
                  .padding(.horizontal, 12)
                  .padding(.vertical, 9)
                  if idx < preview.sampleItems.count - 1 {
                    EditorialRule(opacity: 0.55)
                  }
                }
              }
              .cardSurface()
            }
          }
        }
        .padding(20)
      }

      EditorialRule()

      HStack {
        EditorialActionPill(title: "Cancel") {
          state.pendingAmazonImport = nil
          dismiss()
        }
        Spacer()
        EditorialActionPill(
          title: "Import Locally",
          icon: "square.and.arrow.down",
          tint: AppTheme.incomeColor,
          disabled: preview.sampleItems.isEmpty
        ) {
          state.completeAmazonImport()
        }
      }
      .padding(16)
    }
    .frame(width: 620, height: 550)
    .background(EditorialPalette.canvasBase)
  }

  private var rangeSubtitle: String {
    guard let start = preview.dateRangeStart, let end = preview.dateRangeEnd else {
      return "No dates"
    }
    let y1 = String(start.prefix(4))
    let y2 = String(end.prefix(4))
    return y1 == y2 ? y1 : "\(y1)–\(y2)"
  }

  private func bullet(icon: String, color: Color, text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Image(systemName: icon)
        .font(.system(size: 11.5))
        .foregroundStyle(color)
        .frame(width: 14)
        .accessibilityHidden(true)
      Text(text)
        .font(EditorialType.meta)
        .foregroundStyle(EditorialPalette.mutedText)
    }
  }
}
