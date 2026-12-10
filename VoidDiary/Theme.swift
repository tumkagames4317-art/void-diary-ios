import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

enum Theme {
    static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { t in
            t.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }

    static let bg = dyn(0xF2F2F5, 0x08080B)
    static let card = dyn(0xFFFFFF, 0x131318)
    static let cardHi = dyn(0xEAEAEF, 0x1C1C23)
    static let line = dyn(0xD8D8E0, 0x2B2B34)
    static let text = dyn(0x0A0A10, 0xF3F3F6)
    static let dim = dyn(0x6A6A78, 0x8E8E9C)
    static let glassTint = dyn(0xFFFFFF, 0xFFFFFF).opacity(0.06)
    static let glassEdge = dyn(0xFFFFFF, 0xFFFFFF).opacity(0.18)

    static let accents: [(name: String, color: Color)] = [
        ("Неон", dyn(0x5B3DF5, 0xA796FF)),
        ("Мята", dyn(0x0E8F5F, 0x6EE7B7)),
        ("Лайм", dyn(0x6C8A00, 0xC6F135)),
        ("Коралл", dyn(0xD2452B, 0xFF8A6B)),
        ("Небо", dyn(0x0B6BC9, 0x6DB8FF)),
        ("Роза", dyn(0xC21E73, 0xFF7DB8)),
    ]

    static func accent(_ i: Int) -> Color {
        accents[max(0, min(i, accents.count - 1))].color
    }

    static var bad: Color { dyn(0xD6362B, 0xFF6B6B) }

    /// Цвет оценки или среднего в текущей системе оценок.
    static func markColor(_ v: Double?) -> Color {
        guard let v = v else { return dim }
        let s = GradeScale.current
        // средний балл: уровень по ближайшей «журнальной» границе
        let t = s.tier(v)
        if t >= 5 { return dyn(0x0E9F6E, 0x6EE7B7) }
        if t == 4 { return dyn(0x7DA300, 0xC6F135) }
        if t == 3 { return dyn(0xD98200, 0xFFB454) }
        return bad
    }
}

struct GlassModifier<S: Shape>: ViewModifier {
    let shape: S
    func body(content: Content) -> some View {
        content
            .background(shape.fill(Theme.card))
            .overlay(shape.stroke(Theme.line, lineWidth: 1))
    }
}

struct CardModifier: ViewModifier {
    var pad: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(pad)
            .modifier(GlassModifier(shape: RoundedRectangle(cornerRadius: 20, style: .continuous)))
    }
}

extension View {
    func card(pad: CGFloat = 16) -> some View { modifier(CardModifier(pad: pad)) }
    func glassCard(pad: CGFloat = 16) -> some View { modifier(CardModifier(pad: pad)) }
    func glass<S: Shape>(shape: S) -> some View { modifier(GlassModifier(shape: shape)) }
}

struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct VoidBackground: View {
    var body: some View {
        Theme.bg.ignoresSafeArea()
    }
}

struct PrimaryButton: View {
    let title: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(Capsule().fill(Color.accentColor))
                .foregroundColor(Theme.bg)
        }
    }
}

struct SectionLabel: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .kerning(1.6)
            .foregroundColor(Theme.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MarkChip: View {
    let value: String
    var weight: Int = 1
    var body: some View {
        let c = Theme.markColor(GradeScale.current.value(value.split(separator: "/").first.map(String.init) ?? value))
        HStack(spacing: 1) {
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
            if weight > 1 {
                Text("×\(weight)").font(.system(size: 9, weight: .semibold))
            }
        }
        .foregroundColor(c)
        .padding(.horizontal, 10)
        .frame(minWidth: 34, minHeight: 34)
        .background(Circle().fill(Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(c.opacity(0.8), lineWidth: 1.4))
    }
}

struct Nav<Content: View>: View {
    let content: Content
    init(@ViewBuilder _ c: () -> Content) { content = c() }
    var body: some View {
        NavigationView { content }
            .navigationViewStyle(.stack)
    }
}

extension View {
    @ViewBuilder
    func hideFormBackground() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollContentBackground(.hidden)
        } else {
            self
        }
    }
}

/// Вертикальная прокрутка, содержимое которой не может стать шире экрана.
/// Если что-то внутри окажется шире, вылезет только оно, а не весь экран (заголовок, часы, карточки остаются на месте).
struct ScreenScroll<Content: View>: View {
    var indicators = true
    let content: Content
    init(indicators: Bool = true, @ViewBuilder _ c: () -> Content) {
        self.indicators = indicators
        content = c()
    }
    var body: some View {
        ScrollView(showsIndicators: indicators) {
            content.frame(maxWidth: UIScreen.main.bounds.width)
        }
    }
}
