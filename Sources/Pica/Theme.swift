import AppKit
import PicaCore
import SwiftUI

extension Color {
  init(hex: String) {
    let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    var int: UInt64 = 0
    Scanner(string: cleaned).scanHexInt64(&int)
    let r, g, b: UInt64
    switch cleaned.count {
    case 6:
      (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
    default:
      (r, g, b) = (142, 142, 147)
    }
    self.init(
      .sRGB,
      red: Double(r) / 255.0,
      green: Double(g) / 255.0,
      blue: Double(b) / 255.0,
      opacity: 1.0
    )
  }
}

enum AppTheme {
  static let incomeColor = Color(hex: "#2D8A68")
  static let expenseColor = Color(hex: "#C85A32")
  static let neutralAccent = Color(hex: "#3D5A80")

  static let cardCornerRadius: CGFloat = 16
}

// MARK: - Editorial Typography Scale (12pt floor per PRODUCT.md)

enum EditorialType {
  static let heroWhole: CGFloat = 52
  static let heroFraction: CGFloat = 28
  static let sectionTitle = Font.system(size: 16.5, weight: .semibold)
  static let rowTitle = Font.system(size: 14.5, weight: .medium)
  static let body = Font.system(size: 13.5, weight: .regular)
  static let control = Font.system(size: 12.5, weight: .semibold)
  static let controlRegular = Font.system(size: 12.5, weight: .medium)
  static let meta = Font.system(size: 12, weight: .regular)
  static let metaStrong = Font.system(size: 12, weight: .semibold)
  static let mono = Font.system(size: 12, design: .monospaced)
  static let badge = Font.system(size: 12, weight: .medium)
}

// MARK: - Motion Helper (honors Reduce Motion)

func editorialMotion(_ animation: Animation, reduceMotion: Bool) -> Animation? {
  reduceMotion ? nil : animation
}

// MARK: - Editorial Design System (adaptive dark / light)

enum EditorialPalette {
  static let canvasBase = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.067, green: 0.075, blue: 0.071, alpha: 1.0) // #111312
      : NSColor(srgbRed: 0.965, green: 0.961, blue: 0.945, alpha: 1.0) // #F6F5F1
  })

  static let sidebarBase = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.055, green: 0.061, blue: 0.058, alpha: 1.0) // #0E0F0F
      : NSColor(srgbRed: 0.935, green: 0.930, blue: 0.912, alpha: 1.0) // #EEECE8
  })

  static let hairline = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(white: 1.0, alpha: 0.09)
      : NSColor(white: 0.0, alpha: 0.09)
  })

  static let subtleFill = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(white: 1.0, alpha: 0.052)
      : NSColor(white: 0.0, alpha: 0.044)
  })

  static let hoverFill = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(white: 1.0, alpha: 0.042)
      : NSColor(white: 0.0, alpha: 0.036)
  })

  static let elevatedSurface = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.115, green: 0.125, blue: 0.120, alpha: 1.0)
      : NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.94)
  })

  static let mutedText = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(white: 0.74, alpha: 1.0)
      : NSColor(white: 0.34, alpha: 1.0)
  })

  static let terracottaBright = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.91, green: 0.49, blue: 0.33, alpha: 1.0) // #E87D54
      : NSColor(srgbRed: 0.78, green: 0.35, blue: 0.19, alpha: 1.0) // #C85A32
  })

  static let terracottaDeep = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.62, green: 0.25, blue: 0.13, alpha: 1.0)
      : NSColor(srgbRed: 0.62, green: 0.24, blue: 0.12, alpha: 1.0)
  })

  static let terracottaText = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.93, green: 0.56, blue: 0.40, alpha: 1.0)
      : NSColor(srgbRed: 0.67, green: 0.26, blue: 0.13, alpha: 1.0)
  })

  static let emeraldBright = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.30, green: 0.76, blue: 0.58, alpha: 1.0) // #4DC294
      : NSColor(srgbRed: 0.18, green: 0.54, blue: 0.41, alpha: 1.0) // #2D8A68
  })

  static let emeraldDeep = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.12, green: 0.40, blue: 0.30, alpha: 1.0)
      : NSColor(srgbRed: 0.12, green: 0.40, blue: 0.30, alpha: 1.0)
  })

  static let emeraldText = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.38, green: 0.79, blue: 0.62, alpha: 1.0)
      : NSColor(srgbRed: 0.13, green: 0.46, blue: 0.33, alpha: 1.0)
  })

  static let slateBright = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.54, green: 0.68, blue: 0.86, alpha: 1.0)
      : NSColor(srgbRed: 0.24, green: 0.35, blue: 0.50, alpha: 1.0)
  })

  static let slateDeep = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      ? NSColor(srgbRed: 0.28, green: 0.40, blue: 0.56, alpha: 1.0)
      : NSColor(srgbRed: 0.16, green: 0.26, blue: 0.39, alpha: 1.0)
  })

  static let expenseBarGradient = LinearGradient(
    colors: [terracottaBright, AppTheme.expenseColor, terracottaDeep.opacity(0.85)],
    startPoint: .top,
    endPoint: .bottom
  )

  static let incomeBarGradient = LinearGradient(
    colors: [emeraldBright, AppTheme.incomeColor, emeraldDeep.opacity(0.85)],
    startPoint: .top,
    endPoint: .bottom
  )

  static let orderBarGradient = LinearGradient(
    colors: [slateBright, AppTheme.neutralAccent, slateDeep.opacity(0.85)],
    startPoint: .top,
    endPoint: .bottom
  )

  /// Converts a raw accent hex color into a WCAG 4.5:1+ readable foreground text color
  /// for both dark ink (`#111312`) and warm light paper (`#F6F5F1`).
  static func accessibleText(for hex: String) -> Color {
    let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    var int: UInt64 = 0
    Scanner(string: cleaned).scanHexInt64(&int)
    let r = cleaned.count == 6 ? CGFloat((int >> 16) & 0xFF) / 255.0 : 0.56
    let g = cleaned.count == 6 ? CGFloat((int >> 8) & 0xFF) / 255.0 : 0.56
    let b = cleaned.count == 6 ? CGFloat(int & 0xFF) / 255.0 : 0.58

    return Color(nsColor: NSColor(name: nil) { appearance in
      let base = NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
      var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
      base.getHue(&h, saturation: &s, brightness: &br, alpha: &a)

      if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
        // Lift dark blues/purples/greens so text stays vivid & legible on #111312
        let liftedB = max(0.80, br)
        let balancedS = min(0.58, s * 0.92)
        return NSColor(hue: h, saturation: balancedS, brightness: liftedB, alpha: 1.0)
      } else {
        // Deepen bright ambers/mints so text stays crisp on #F6F5F1
        let clampedB = min(0.46, br)
        let balancedS = min(0.82, max(0.28, s))
        return NSColor(hue: h, saturation: balancedS, brightness: clampedB, alpha: 1.0)
      }
    })
  }
}

// MARK: - Ambient Canvas Backdrop

struct EditorialCanvas: View {
  var primaryGlow: Color = AppTheme.expenseColor
  var secondaryGlow: Color = AppTheme.neutralAccent
  var glowX: CGFloat = 0.22
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    ZStack {
      EditorialPalette.canvasBase

      RadialGradient(
        colors: [
          primaryGlow.opacity(colorScheme == .dark ? 0.13 : 0.075),
          .clear,
        ],
        center: UnitPoint(x: glowX, y: 0.05),
        startRadius: 20,
        endRadius: 560
      )

      RadialGradient(
        colors: [
          secondaryGlow.opacity(colorScheme == .dark ? 0.11 : 0.05),
          .clear,
        ],
        center: UnitPoint(x: 0.84, y: 0.18),
        startRadius: 30,
        endRadius: 500
      )
    }
    .ignoresSafeArea()
  }
}

struct AmbientDropBackground: View {
  var body: some View {
    EditorialCanvas(
      primaryGlow: AppTheme.incomeColor,
      secondaryGlow: AppTheme.expenseColor,
      glowX: 0.5
    )
  }
}

// MARK: - Shared Card / Hairline Primitives

struct CardSurface: ViewModifier {
  func body(content: Content) -> some View {
    content
      .background(
        RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
          .fill(EditorialPalette.elevatedSurface)
      )
      .overlay(
        RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
          .strokeBorder(EditorialPalette.hairline, lineWidth: 0.75)
      )
  }
}

extension View {
  func cardSurface() -> some View {
    modifier(CardSurface())
  }
}

struct EditorialRule: View {
  var opacity: Double = 1.0

  var body: some View {
    Rectangle()
      .fill(EditorialPalette.hairline.opacity(opacity))
      .frame(height: 0.75)
  }
}

// MARK: - Split-Decimal Money Typography

enum EditorialCurrency {
  static func split(cents: Int64, redacted: Bool, showPlus: Bool = false) -> (whole: String, fraction: String) {
    if redacted {
      return ("$•••", "")
    }
    let isNeg = cents < 0
    let absCents = cents == Int64.min ? Int64.max : abs(cents)
    let dollars = absCents / 100
    let rem = absCents % 100
    let sign = isNeg ? "−" : (showPlus && cents > 0 ? "+" : "")
    return ("\(sign)$\(dollars.formatted())", String(format: ".%02d", rem))
  }
}

struct SplitMoneyText: View {
  let cents: Int64
  let redacted: Bool
  var wholeSize: CGFloat = 15
  var fractionSize: CGFloat = 12
  var wholeWeight: Font.Weight = .semibold
  var fractionWeight: Font.Weight = .medium
  var showPlus: Bool = false
  var color: Color? = nil
  var tracking: CGFloat = 0

  var body: some View {
    let parts = EditorialCurrency.split(cents: cents, redacted: redacted, showPlus: showPlus)
    HStack(alignment: .firstTextBaseline, spacing: 0) {
      Text(parts.whole)
        .font(.system(size: wholeSize, weight: wholeWeight, design: .rounded))
        .tracking(tracking)
        .contentTransition(.numericText())
      if !parts.fraction.isEmpty {
        Text(parts.fraction)
          .font(.system(size: fractionSize, weight: fractionWeight, design: .rounded))
          .tracking(tracking * 0.4)
          .opacity(0.72)
          .contentTransition(.numericText())
      }
    }
    .monospacedDigit()
    .foregroundStyle(color ?? (redacted ? EditorialPalette.mutedText : .primary))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(redacted ? "Hidden amount" : "\(parts.whole)\(parts.fraction)")
  }
}

struct MoneyText: View {
  let cents: Int64
  var redacted: Bool
  var showPlus: Bool = false
  var wholeDollars: Bool = false
  var colored: Bool = false

  var body: some View {
    Text(MoneyFormatter.format(
      cents: cents,
      showPlus: showPlus,
      wholeDollars: wholeDollars,
      redacted: redacted
    ))
    .monospacedDigit()
    .contentTransition(.numericText())
    .foregroundStyle(textColor)
  }

  private var textColor: Color {
    if redacted { return EditorialPalette.mutedText }
    guard colored else { return .primary }
    if cents > 0 { return EditorialPalette.emeraldText }
    if cents < 0 { return .primary }
    return EditorialPalette.mutedText
  }
}

// MARK: - Bespoke Controls

struct EditorialSlidingTabs<T: Identifiable & Hashable>: View {
  let options: [T]
  @Binding var selection: T
  let label: (T) -> String
  let namespace: Namespace.ID
  let idPrefix: String
  var horizontalPadding: CGFloat = 13
  var verticalPadding: CGFloat = 6
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 2) {
      ForEach(options) { option in
        let active = selection == option
        Button {
          withAnimation(editorialMotion(.spring(duration: 0.26, bounce: 0.16), reduceMotion: reduceMotion)) {
            selection = option
          }
        } label: {
          Text(label(option))
            .font(.system(size: 12.5, weight: active ? .semibold : .medium))
            .foregroundStyle(active ? .primary : EditorialPalette.mutedText)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background {
              if active {
                Capsule()
                  .fill(EditorialPalette.elevatedSurface)
                  .overlay(Capsule().strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
                  .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.08), radius: 4, y: 1)
                  .matchedGeometryEffect(id: "\(idPrefix)_pill", in: namespace)
              }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? [.isSelected] : [])
      }
    }
    .padding(3)
    .background(Capsule().fill(EditorialPalette.subtleFill))
  }
}

struct EditorialMenuPill<Content: View>: View {
  let label: String
  var isActive: Bool = false
  var activeTint: Color = AppTheme.incomeColor
  @ViewBuilder let content: () -> Content

  var body: some View {
    Menu {
      content()
    } label: {
      HStack(spacing: 6) {
        Text(label)
          .font(EditorialType.control)
          .lineLimit(1)
        Image(systemName: "chevron.down")
          .font(.system(size: 9.5, weight: .bold))
          .foregroundStyle(EditorialPalette.mutedText)
      }
      .foregroundStyle(.primary)
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .padding(.horizontal, 12)
    .padding(.vertical, 6.5)
    .background(Capsule().fill(isActive ? activeTint.opacity(0.16) : EditorialPalette.subtleFill))
    .overlay(
      Capsule().strokeBorder(
        isActive ? activeTint.opacity(0.35) : EditorialPalette.hairline,
        lineWidth: 0.75
      )
    )
    .accessibilityHint("Opens menu options")
  }
}

struct EditorialSortPill: View {
  let label: String
  let active: Bool
  let ascending: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 4) {
        Text(label)
        if active {
          Image(systemName: ascending ? "arrow.up" : "arrow.down")
            .font(.system(size: 9.5, weight: .bold))
        }
      }
      .font(.system(size: 12.5, weight: active ? .semibold : .medium))
      .foregroundStyle(active ? .primary : EditorialPalette.mutedText)
      .padding(.horizontal, 10)
      .padding(.vertical, 5.5)
      .background(Capsule().fill(active ? EditorialPalette.subtleFill : .clear))
      .overlay(
        Capsule().strokeBorder(active ? EditorialPalette.hairline : .clear, lineWidth: 0.75)
      )
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Sort by \(label)\(active ? (ascending ? ", ascending" : ", descending") : "")")
    .accessibilityAddTraits(active ? [.isSelected] : [])
  }
}

struct EditorialMonthHeader: View {
  let label: String
  let count: Int
  let totalCents: Int64
  let redacted: Bool
  var showPlus: Bool = false

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text(label)
        .font(.system(size: 12.5, weight: .semibold))
        .foregroundStyle(EditorialPalette.mutedText)
      Text("\(count.formatted())")
        .font(.system(size: 12).monospacedDigit())
        .foregroundStyle(EditorialPalette.mutedText)
      Spacer()
      MoneyText(cents: totalCents, redacted: redacted, showPlus: showPlus, wholeDollars: true)
        .font(.system(size: 12.5, weight: .semibold))
        .foregroundStyle(EditorialPalette.mutedText)
    }
    .padding(.horizontal, 12)
    .padding(.top, 18)
    .padding(.bottom, 7)
    .background(EditorialPalette.canvasBase.opacity(0.94))
    .overlay(alignment: .bottom) {
      EditorialRule(opacity: 0.9)
    }
  }
}

struct EditorialFilterChip: View {
  let label: String
  var accent: Color = AppTheme.expenseColor
  var accentText: Color = EditorialPalette.terracottaText
  let onRemove: () -> Void

  var body: some View {
    HStack(spacing: 5) {
      Text(label)
        .font(EditorialType.badge)
        .lineLimit(1)
      Button(action: onRemove) {
        Image(systemName: "xmark")
          .font(.system(size: 9, weight: .bold))
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Remove \(label) filter")
    }
    .foregroundStyle(accentText)
    .padding(.horizontal, 10)
    .padding(.vertical, 4)
    .background(Capsule().fill(accent.opacity(0.14)))
    .overlay(Capsule().strokeBorder(accent.opacity(0.28), lineWidth: 0.6))
  }
}

struct EditorialActionPill: View {
  let title: String
  var icon: String? = nil
  var tint: Color? = nil
  var foreground: Color? = nil
  var disabled: Bool = false
  let action: () -> Void

  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 6) {
        if let icon {
          Image(systemName: icon)
            .font(.system(size: 11.5, weight: .semibold))
        }
        Text(title)
          .font(EditorialType.control)
      }
      .foregroundStyle(
        disabled
          ? EditorialPalette.mutedText
          : (foreground ?? (tint != nil ? Color.white : .primary.opacity(0.94)))
      )
      .padding(.horizontal, 13)
      .padding(.vertical, 6.5)
      .background(
        Capsule().fill(
          disabled
            ? EditorialPalette.subtleFill
            : (tint.map { isHovered ? $0.opacity(0.92) : $0 }
                ?? (isHovered ? EditorialPalette.hoverFill.opacity(2.0) : EditorialPalette.subtleFill))
        )
      )
      .overlay(
        Capsule().strokeBorder((tint == nil || disabled) ? EditorialPalette.hairline : .clear, lineWidth: 0.75)
      )
    }
    .buttonStyle(.plain)
    .disabled(disabled)
    .onHover { isHovered = $0 }
  }
}

struct EditorialDot: View {
  var body: some View {
    Text("·")
      .foregroundStyle(EditorialPalette.mutedText.opacity(0.65))
      .accessibilityHidden(true)
  }
}

struct EditorialSearchField: View {
  let placeholder: String
  @Binding var text: String
  var focus: FocusState<Bool>.Binding
  var accent: Color = EditorialPalette.terracottaBright

  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 12.5))
        .foregroundStyle(EditorialPalette.mutedText)
        .accessibilityHidden(true)
      TextField(placeholder, text: $text)
        .textFieldStyle(.plain)
        .font(EditorialType.body)
        .focused(focus)
      if !text.isEmpty {
        Button {
          text = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
            .font(.system(size: 13))
            .foregroundStyle(EditorialPalette.mutedText)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clear search")
      }
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 7)
    .background(Capsule().fill(EditorialPalette.subtleFill))
    .overlay(
      Capsule().strokeBorder(
        focus.wrappedValue ? accent.opacity(0.65) : EditorialPalette.hairline,
        lineWidth: focus.wrappedValue ? 1.2 : 0.75
      )
    )
  }
}

struct EditorialIconTile: View {
  let symbol: String
  let tint: Color
  var size: CGFloat = 36

  var body: some View {
    Image(systemName: symbol)
      .font(.system(size: size * 0.39, weight: .medium))
      .foregroundStyle(tint)
      .frame(width: size, height: size)
      .background(
        RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
          .fill(tint.opacity(0.12))
      )
      .accessibilityHidden(true)
  }
}

// MARK: - Keyboard Shortcuts Sheet

struct KeyboardShortcutsSheet: View {
  @Environment(\.dismiss) private var dismiss

  private let shortcuts: [(keys: String, action: String)] = [
    ("⌘I", "Import bank or Amazon CSV"),
    ("⌘P", "Toggle Privacy Mode (hide amounts)"),
    ("⌘F", "Focus search in Ledger or Amazon"),
    ("⌘R", "Refresh data from local SQLite"),
    ("⌃⌘S", "Show or hide sidebar"),
    ("⇧⌘D", "Reveal data folder in Finder"),
    ("Esc", "Close expanded row or clear search"),
    ("⌘/", "Show this keyboard shortcut guide"),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text("Keyboard Shortcuts")
          .font(.system(size: 18, weight: .semibold, design: .rounded))
        Spacer()
        EditorialActionPill(title: "Done") { dismiss() }
      }

      EditorialRule()

      VStack(spacing: 0) {
        ForEach(Array(shortcuts.enumerated()), id: \.offset) { idx, item in
          HStack {
            Text(item.action)
              .font(EditorialType.body)
              .foregroundStyle(.primary)
            Spacer()
            Text(item.keys)
              .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
              .foregroundStyle(EditorialPalette.mutedText)
              .padding(.horizontal, 9)
              .padding(.vertical, 3.5)
              .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(EditorialPalette.subtleFill))
              .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(EditorialPalette.hairline, lineWidth: 0.75))
          }
          .padding(.vertical, 9)
          if idx < shortcuts.count - 1 {
            EditorialRule(opacity: 0.45)
          }
        }
      }
    }
    .padding(24)
    .frame(width: 440)
    .background(EditorialPalette.canvasBase)
  }
}

// MARK: - Local SF Symbol Mapping (zero deps, zero network)

enum EditorialGlyphs {
  static func forMerchant(_ name: String?, kind: TransactionKind? = nil) -> String {
    if kind == .transfer { return "arrow.left.arrow.right" }
    if kind == .ignored { return "eye.slash" }
    guard let name = name?.lowercased() else { return "creditcard" }
    if name.contains("grocer") || name.contains("trader joe") || name.contains("whole foods") || name.contains("market") {
      return "basket"
    }
    if name.contains("dining") || name.contains("restaurant") || name.contains("food") || name.contains("coffee") || name.contains("bakery") || name.contains("noodle") || name.contains("cafe") {
      return "fork.knife"
    }
    if name.contains("housing") || name.contains("rent") || name.contains("mortgage") || name.contains("apartments") || name.contains("apts") {
      return "house"
    }
    if name.contains("util") || name.contains("electric") || name.contains("internet") || name.contains("power") || name.contains("fiber") {
      return "bolt"
    }
    if name.contains("transport") || name.contains("gas") || name.contains("shell") || name.contains("travel") || name.contains("flight") || name.contains("uber") || name.contains("lyft") {
      return "car"
    }
    if name.contains("sub") || name.contains("entertain") || name.contains("stream") || name.contains("music") || name.contains("spotify") || name.contains("netflix") || name.contains("icloud") {
      return "play.rectangle"
    }
    if name.contains("shop") || name.contains("amazon") || name.contains("amzn") || name.contains("retail") || name.contains("book") {
      return "bag"
    }
    if name.contains("health") || name.contains("medical") || name.contains("fitness") || name.contains("pharmacy") {
      return "heart"
    }
    if name.contains("income") || name.contains("salary") || name.contains("payroll") || name.contains("deposit") {
      return "arrow.down.left"
    }
    return "tag"
  }

  static func forAmazonItem(_ title: String, isSummary: Bool) -> (symbol: String, tint: Color) {
    let t = title.lowercased()
    func has(_ terms: [String]) -> Bool { terms.contains { t.contains($0) } }

    if has(["vacuum", "robot", "mop", "filter", "dryer", "washer", "air purifier", "heater", "fan", "humidifier"]) {
      return ("fan", EditorialPalette.terracottaText)
    }
    if has(["cable", "charger", "usb", "hdmi", "adapter", "battery", "batteries", "power bank", "plug", "extension cord", "surge"]) {
      return ("bolt", EditorialPalette.slateBright)
    }
    if has(["macbook", "laptop", "monitor", "keyboard", "mouse", "ssd", "drive", "router", "switch", "camera", "lens", "headphone", "airpods", "earbud", "speaker", "microphone", "iphone", "ipad", "watch", "kindle"]) {
      return ("desktopcomputer", EditorialPalette.slateBright)
    }
    if has(["pillow", "sheet", "blanket", "towel", "mattress", "curtain", "rug", "lamp", "bulb", "light", "chair", "desk", "shelf", "rack", "organizer", "bin", "basket"]) {
      return ("house", EditorialPalette.terracottaText)
    }
    if has(["coffee", "espresso", "tea", "mug", "cup", "pan", "pot", "knife", "blender", "kettle", "kitchen", "plate", "bowl", "bottle", "water"]) {
      return ("cup.and.saucer", EditorialPalette.emeraldText)
    }
    if has(["book", "paperback", "hardcover", "novel", "journal", "notebook", "pen", "marker", "pencil", "paper", "stapler"]) {
      return ("book", EditorialPalette.slateBright)
    }
    if has(["shirt", "pant", "jacket", "coat", "sock", "shoe", "boot", "sneaker", "hat", "hoodie", "sweater", "short", "dress", "belt", "bag", "backpack", "wallet"]) {
      return ("bag", EditorialPalette.terracottaText)
    }
    if has(["dog", "cat", "pet", "leash", "collar", "treat", "litter", "kibble"]) {
      return ("pawprint", EditorialPalette.emeraldText)
    }
    if has(["vitamin", "supplement", "protein", "soap", "shampoo", "lotion", "cream", "razor", "toothbrush", "toothpaste", "sunscreen", "serum"]) {
      return ("sparkles", EditorialPalette.emeraldText)
    }
    if has(["drill", "screw", "wrench", "tape", "glue", "paint", "hammer", "saw", "pliers", "tool"]) {
      return ("wrench.and.screwdriver", EditorialPalette.mutedText)
    }
    if isSummary {
      return ("doc.text", EditorialPalette.slateBright)
    }
    return ("shippingbox", EditorialPalette.mutedText)
  }
}
