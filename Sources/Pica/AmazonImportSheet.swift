import PicaCore
import SwiftUI

struct AmazonImportSheet: View {
  @Bindable var state: AppState
  let pending: PendingAmazonImport
  @Environment(\.dismiss) private var dismiss

  private var preview: AmazonImportPreview { pending.preview }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text("Import Amazon History")
            .font(.title3.weight(.semibold))
          Text("\(preview.sourceFilename) · \(preview.totalRows.formatted()) rows")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        Spacer()
        Label("Amazon format detected", systemImage: "shippingbox.fill")
          .font(.caption.weight(.medium))
          .foregroundStyle(AppTheme.incomeColor)
      }
      .padding(20)

      Divider()

      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          // Summary Strip
          LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            statTile(
              title: "Orders",
              value: preview.uniqueOrderCount.formatted(),
              subtitle: rangeSubtitle
            )
            statTile(
              title: "Items Kept",
              value: (preview.itemizedRowCount + preview.summaryOnlyCount).formatted(),
              subtitle: "\(preview.places.count) shipping location\(preview.places.count == 1 ? "" : "s")"
            )
            statTile(
              title: "Total Spend",
              value: MoneyFormatter.format(cents: preview.estimatedTotalCents, wholeDollars: true, redacted: state.privacyMode),
              subtitle: "Exact integer cents"
            )
          }

          // Dedupe & Isolation Notice
          VStack(alignment: .leading, spacing: 8) {
            Label("Stored separately from bank accounts", systemImage: "checkmark.shield.fill")
              .font(.callout.weight(.semibold))
              .foregroundStyle(AppTheme.incomeColor)
            Text("Amazon orders live in their own local table and sidebar view, so they will not double-count against credit card or checking CSVs.")
              .font(.caption)
              .foregroundStyle(.secondary)

            if preview.collapsedSummaryCount > 0 || preview.summaryOnlyCount > 0 || preview.zeroAmountCount > 0 || preview.skippedCount > 0 {
              Divider()
                .padding(.vertical, 2)
              VStack(alignment: .leading, spacing: 4) {
                if preview.collapsedSummaryCount > 0 {
                  bullet(
                    icon: "arrow.triangle.merge",
                    color: AppTheme.incomeColor,
                    text: "\(preview.collapsedSummaryCount) overlapping order summary row\(preview.collapsedSummaryCount == 1 ? "" : "s") automatically collapsed (keeping itemized lines)"
                  )
                }
                if preview.summaryOnlyCount > 0 {
                  bullet(
                    icon: "doc.text",
                    color: AppTheme.neutralAccent,
                    text: "\(preview.summaryOnlyCount) summary-only row\(preview.summaryOnlyCount == 1 ? "" : "s") kept (no itemized lines present)"
                  )
                }
                if preview.zeroAmountCount > 0 {
                  bullet(
                    icon: "eye.slash",
                    color: .secondary,
                    text: "\(preview.zeroAmountCount) $0.00 row\(preview.zeroAmountCount == 1 ? "" : "s") imported (hidden by default in the Amazon view)"
                  )
                }
                if preview.skippedCount > 0 {
                  bullet(
                    icon: "exclamationmark.triangle",
                    color: AppTheme.expenseColor,
                    text: "\(preview.skippedCount) row\(preview.skippedCount == 1 ? "" : "s") skipped (missing date, title, ID, or amount)"
                  )
                }
              }
            }
          }
          .padding(14)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))

          // Sample Preview
          VStack(alignment: .leading, spacing: 8) {
            Text("Sample Parsed Items")
              .font(.caption.weight(.semibold))
              .foregroundStyle(.secondary)

            if preview.sampleItems.isEmpty {
              Text("No valid rows found in this file.")
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
              VStack(spacing: 0) {
                ForEach(Array(preview.sampleItems.enumerated()), id: \.element.id) { idx, item in
                  HStack(spacing: 10) {
                    Text(item.purchasedDate)
                      .font(.caption.monospacedDigit())
                      .foregroundStyle(.secondary)
                      .frame(width: 78, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                      Text(item.shortTitle)
                        .font(.caption)
                        .lineLimit(1)
                      HStack(spacing: 6) {
                        Text(item.orderId)
                          .font(.caption2.monospaced())
                          .foregroundStyle(.tertiary)
                        if item.isSummary {
                          Text("Summary")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(AppTheme.neutralAccent)
                        } else if let qty = item.quantity, qty > 1 {
                          Text("Qty ×\(qty)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                      }
                    }
                    Spacer()
                    MoneyText(cents: item.amountCents, redacted: state.privacyMode)
                      .font(.caption.weight(.semibold))
                  }
                  .padding(.horizontal, 12)
                  .padding(.vertical, 8)
                  if idx < preview.sampleItems.count - 1 {
                    Divider()
                  }
                }
              }
              .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
              .overlay(
                RoundedRectangle(cornerRadius: 10)
                  .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.75)
              )
            }
          }
        }
        .padding(20)
      }

      Divider()

      HStack {
        Button("Cancel") {
          state.pendingAmazonImport = nil
          dismiss()
        }
        Spacer()
        Button("Import Locally") {
          state.completeAmazonImport()
        }
        .buttonStyle(.glassProminent)
        .tint(AppTheme.incomeColor)
        .disabled(preview.sampleItems.isEmpty)
      }
      .padding(16)
    }
    .frame(width: 600, height: 560)
  }

  private var rangeSubtitle: String {
    guard let start = preview.dateRangeStart, let end = preview.dateRangeEnd else {
      return "No dates"
    }
    let y1 = String(start.prefix(4))
    let y2 = String(end.prefix(4))
    return y1 == y2 ? y1 : "\(y1)–\(y2)"
  }

  private func statTile(title: String, value: String, subtitle: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title)
        .font(.caption2.weight(.medium))
        .foregroundStyle(.secondary)
      Text(value)
        .font(.title3.weight(.semibold))
        .monospacedDigit()
      Text(subtitle)
        .font(.caption2)
        .foregroundStyle(.tertiary)
        .lineLimit(1)
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .cardSurface()
  }

  private func bullet(icon: String, color: Color, text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 7) {
      Image(systemName: icon)
        .font(.caption2)
        .foregroundStyle(color)
        .frame(width: 12)
      Text(text)
        .font(.caption)
        .foregroundStyle(.secondary)
    }
  }
}
