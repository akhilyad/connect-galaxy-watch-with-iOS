import SwiftUI

/// Near-black and white. Mint is the link itself, blue is the body's data, amber and coral are trouble. Nothing else has colour.
enum Theme {
    static let ground = Color(red: 0.020, green: 0.024, blue: 0.031)
    static let card = Color(red: 0.075, green: 0.082, blue: 0.098)
    static let line = Color.white.opacity(0.11)
    static let quiet = Color(red: 0.64, green: 0.67, blue: 0.72)
    static let good = Color(red: 0.36, green: 0.93, blue: 0.69)
    static let warn = Color(red: 1.0, green: 0.74, blue: 0.33)
    static let bad = Color(red: 1.0, green: 0.47, blue: 0.44)
    static let body = Color(red: 0.45, green: 0.69, blue: 1.0)

    static func color(_ l: Level) -> Color { switch l { case .good: good; case .unknown: quiet; case .warn: warn; case .bad: bad } }

    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.84)
}

/// Big condensed type that still follows the text size chosen in Settings, up to a limit where words stop fitting.
private struct Display: ViewModifier {
    let size: CGFloat
    @ScaledMetric(relativeTo: .largeTitle) private var hundred: CGFloat = 100
    func body(content: Content) -> some View {
        content.font(.system(size: size * min(hundred / 100, 1.45), weight: .semibold).width(.condensed).monospacedDigit())
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: .rect(cornerRadius: 22))
    }
}

/// A line of text with its trouble spelled out, never by colour alone.
struct Notice: View {
    let text: String
    var level = Level.warn
    var body: some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: level.icon ?? "info.circle") }
            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.color(level))
    }
}

struct Screen<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let title { Text(title).display(42).accessibilityAddTraits(.isHeader).padding(.top, 18).padding(.bottom, 6) }
                content
            }
            .padding(.horizontal, 18).padding(.bottom, 32)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        // Keeps scrolled text from running under the clock and the Dynamic Island.
        .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(Theme.ground) }
        .background(Theme.ground)
    }
}

struct WideButton: ButtonStyle {
    var filled = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(filled ? Theme.ground : .white)
            .background(filled ? Color.white : Color.white.opacity(0.11), in: .rect(cornerRadius: 17))
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Theme.spring, value: configuration.isPressed)
    }
}

/// For whole areas that can be tapped.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect).opacity(configuration.isPressed ? 0.6 : 1).animation(Theme.spring, value: configuration.isPressed)
    }
}

extension View {
    func display(_ size: CGFloat) -> some View { modifier(Display(size: size)) }
    func note() -> some View { font(.subheadline).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) }
}

extension Date {
    var ago: String { Date.now.timeIntervalSince(self) < 60 ? "just now" : formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)) }
}

extension Level {
    var icon: String? { switch self { case .good, .unknown: nil; case .warn: "exclamationmark.triangle.fill"; case .bad: "xmark.octagon.fill" } }
}

extension Channel.Kind {
    var title: String { switch self { case .alerts: "Alerts"; case .calls: "Calls"; case .music: "Music"; case .health: "Health" } }
    var icon: String { switch self { case .alerts: "message.fill"; case .calls: "phone.fill"; case .music: "music.note"; case .health: "heart.fill" } }
    /// Health readings travel from the watch to the phone. Everything else goes the other way.
    var towardsPhone: Bool { self == .health }
}
