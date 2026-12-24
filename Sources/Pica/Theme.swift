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

struct CardSurface: ViewModifier {
  func body(content: Content) -> some View {
    content
      .background(
        RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
          .fill(Color(nsColor: .controlBackgroundColor))
          .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
      )
      .overlay(
        RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
          .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.75)
      )
  }
}

struct AmbientDropBackground: View {
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    let base: Color = colorScheme == .dark ? Color(hex: "#141817") : Color(hex: "#F6F5F1")
    let mistA: Color = colorScheme == .dark ? Color(hex: "#1D332B") : Color(hex: "#DFECE5")
    let mistB: Color = colorScheme == .dark ? Color(hex: "#1E2630") : Color(hex: "#E5EBF2")
    let warm: Color = colorScheme == .dark ? Color(hex: "#2B211B") : Color(hex: "#F3E8DE")

    MeshGradient(
      width: 3,
      height: 3,
      points: [
        [0.0, 0.0], [0.5, 0.0], [1.0, 0.0],
        [0.0, 0.5], [0.48, 0.46], [1.0, 0.5],
        [0.0, 1.0], [0.5, 1.0], [1.0, 1.0],
      ],
      colors: [
        mistA, base, mistB,
        base, base, warm,
        mistB, base, mistA,
      ]
    )
    .ignoresSafeArea()
  }
}

extension View {
  func cardSurface() -> some View {
    modifier(CardSurface())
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
    if redacted { return .secondary }
    guard colored else { return .primary }
    if cents > 0 { return AppTheme.incomeColor }
    if cents < 0 { return .primary }
    return .secondary
  }
}
