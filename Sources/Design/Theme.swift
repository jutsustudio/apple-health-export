import SwiftUI

/// The look shared with the author's other apps: a black ground, colour that
/// arrives as light (tinted gradients and glows, never grey shadows), white text
/// at stepped opacities, rounded numerals. Glass is kept for the controls that
/// float over content and never used for the content itself.
enum Palette {
    /// The green from the app's own icon lineage, used as the tint.
    static let accent = Color(hex: "#0F9D74")
    /// The same green lifted for a black ground, where the icon green reads dull.
    static let glow = Color(hex: "#34D399")
    static let danger = Color(hex: "#FF6B4A")

    static let ground = Color.black
    /// The fill behind list rows and cards.
    static let surface = Color.white.opacity(0.06)
    static let label = Color.white.opacity(0.48)
    static let caption = Color.white.opacity(0.32)

    /// One tint per kind of thing, so a row is recognisable before it is read.
    enum Tint {
        static let scope = Color(red: 0.31, green: 0.84, blue: 0.97)
        static let formats = Color(red: 0.63, green: 0.38, blue: 1.00)
        static let data = Color(red: 0.93, green: 0.34, blue: 0.55)
        static let workouts = Color(red: 1.00, green: 0.55, blue: 0.27)
        static let files = Color(red: 1.00, green: 0.78, blue: 0.27)
        static let upload = Color(red: 0.36, green: 0.42, blue: 1.00)
        static let health = Color(red: 1.00, green: 0.33, blue: 0.42)
    }
}

enum Radius {
    static let hero: CGFloat = 30
    static let card: CGFloat = 24
    static let panel: CGFloat = 18
}

enum Typo {
    static let hero = Font.system(size: 46, weight: .semibold, design: .rounded)
    static let value = Font.system(.headline, design: .rounded, weight: .semibold)
    static let stat = Font.system(size: 15, weight: .semibold, design: .rounded)
    static let overline = Font.caption2.weight(.semibold)
}

extension View {
    /// Digits that do not jitter as they count, and roll when they change.
    func numeral(tracking: CGFloat = 0) -> some View {
        monospacedDigit().tracking(tracking).contentTransition(.numericText())
    }

    func overline() -> some View {
        font(Typo.overline).textCase(.uppercase).tracking(0.6).foregroundStyle(Palette.caption)
    }

    /// A List restyled onto the black ground. Each Section still sets
    /// `.listRowBackground(Palette.surface)`: on the List itself it is ignored.
    func groundedList() -> some View {
        listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Palette.ground.ignoresSafeArea())
    }

    /// For a row that should sit on the ground itself, such as a hero card.
    func bareRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// The icon chip in front of a row: a tinted square that glows faintly.
struct GlowIcon: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 30

    init(_ symbol: String, tint: Color, size: CGFloat = 30) {
        self.symbol = symbol
        self.tint = tint
        self.size = size
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        shape
            .fill(tint.opacity(0.16))
            .overlay { shape.strokeBorder(tint.opacity(0.38), lineWidth: 0.75) }
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(tint)
                    .shadow(color: tint.opacity(0.9), radius: size * 0.14)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A row label with its chip: `Label { Text(...) } icon: { GlowIcon(...) }`
/// written once.
struct GlowLabel: View {
    let title: LocalizedStringKey
    let symbol: String
    let tint: Color

    init(_ title: LocalizedStringKey, symbol: String, tint: Color) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            GlowIcon(symbol, tint: tint)
        }
    }
}

/// A small caption over a rounded number.
struct StatBlock: View {
    let label: LocalizedStringKey
    let value: String
    var tint: Color = .white
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 1) {
            Text(label).overline()
            Text(value).font(Typo.stat).numeral().foregroundStyle(tint)
        }
    }
}

/// The dark card that glows upward from its bottom edge in `tint`.
struct GlowCard<Content: View>: View {
    var tint: Color = Palette.glow
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.hero, style: .continuous)
        content
            .foregroundStyle(.white)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape.fill(Color(white: 0.04))
                    .overlay {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0.2),
                            .init(color: tint.opacity(0.45), location: 0.75),
                            .init(color: tint.opacity(0.85), location: 1),
                        ], startPoint: .top, endPoint: .bottom)
                        .clipShape(shape)
                    }
                    .overlay {
                        RadialGradient(colors: [.white.opacity(0.35), .clear],
                                       center: .bottom, startRadius: 0, endRadius: 150)
                            .blendMode(.plusLighter)
                            .clipShape(shape)
                    }
                    .overlay {
                        shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)],
                                                          startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    }
            }
            .shadow(color: tint.opacity(0.35), radius: 24, y: 12)
    }
}

/// `.glassProminent` and `.glass` are different types, so a ternary cannot
/// pick between them.
struct ActionButtonStyle: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        if prominent {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.glass)
        }
    }
}

extension Color {
    init(hex: String) {
        let digits = hex.dropFirst(hex.hasPrefix("#") ? 1 : 0)
        let value = UInt64(digits, radix: 16) ?? 0
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
}
