import SwiftUI

/// Near-black, one hairline, and colour only where it means something.
enum Theme {
    static let ground = Color(red: 0.027, green: 0.031, blue: 0.039)
    static let card = Color(red: 0.071, green: 0.078, blue: 0.094)
    static let line = Color.white.opacity(0.09)
    static let quiet = Color(red: 0.61, green: 0.64, blue: 0.69)
    static let accent = Color(red: 0.56, green: 0.75, blue: 1.0)
    static let good = Color(red: 0.36, green: 0.93, blue: 0.69)
    static let warn = Color(red: 1.0, green: 0.74, blue: 0.33)
    static let bad = Color(red: 1.0, green: 0.42, blue: 0.40)

    static func color(_ l: Level) -> Color { switch l { case .good: good; case .unknown: quiet; case .warn: warn; case .bad: bad } }

    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.82)
}

extension Font {
    /// Big readings: narrow, so a long number still fits next to its unit.
    static let reading = Font.system(.largeTitle, design: .default, weight: .semibold).width(.condensed).monospacedDigit()
    static let headline2 = Font.system(.title, weight: .semibold).width(.condensed)
}

struct Card<Content: View>: View {
    var tint: Color?
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: .rect(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(tint?.opacity(0.45) ?? Theme.line) }
    }
}

struct Screen<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { content }
                    .padding(.horizontal, 18).padding(.bottom, 28)
                    .frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
            .background(Theme.ground)
            .navigationTitle(title)
            .toolbarBackground(Theme.ground, for: .navigationBar)
        }
    }
}

struct WideButton: ButtonStyle {
    var filled = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(filled ? Theme.ground : .white)
            .background(filled ? AnyShapeStyle(.white) : AnyShapeStyle(Color.white.opacity(0.09)), in: .rect(cornerRadius: 16))
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Theme.spring, value: configuration.isPressed)
    }
}

extension View {
    func note() -> some View { font(.subheadline).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) }
}

extension Date {
    var ago: String { Date.now.timeIntervalSince(self) < 60 ? "just now" : formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)) }
}

extension Channel.Kind {
    var title: String { switch self { case .alerts: "Alerts"; case .calls: "Calls"; case .music: "Music"; case .health: "Health" } }
    var icon: String { switch self { case .alerts: "message.fill"; case .calls: "phone.fill"; case .music: "music.note"; case .health: "heart.fill" } }
    /// Health readings travel from the watch to the phone. Everything else goes the other way.
    var towardsPhone: Bool { self == .health }
}
