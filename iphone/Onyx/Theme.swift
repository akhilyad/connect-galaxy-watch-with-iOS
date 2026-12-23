import SwiftUI

/// Soft grey-green daylight, or black at night, following the iPhone's own setting. Cards and docks float on it.
/// Colour is kept for two jobs: round icons that tell rows apart, and the state of the link.
enum Theme {
    private static func tone(_ light: UInt32, _ dark: UInt32) -> Color {
        func color(_ v: UInt32) -> UIColor { UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
        return Color(UIColor { $0.userInterfaceStyle == .dark ? color(dark) : color(light) })
    }

    static let ground = tone(0xF1F3F2, 0x000000)
    static let card = tone(0xFFFFFF, 0x19191C)
    static let ink = tone(0x15181A, 0xF3F5F5)
    static let quiet = tone(0x5B646A, 0xA9B0B5)
    static let line = tone(0xE6E9E8, 0x2D2E32)
    /// Behind the chosen item of a dock, and behind quiet buttons.
    static let pill = tone(0xE8EBEA, 0x343539)
    static let solid = tone(0x1B1E20, 0xF1F3F3)
    static let onSolid = tone(0xFFFFFF, 0x101214)
    static let good = tone(0x0B7A4B, 0x4FD69B)
    static let warn = tone(0x925300, 0xFFBE55)
    static let bad = tone(0xBC2F28, 0xFF8078)
    static let body = tone(0x2360C4, 0x7FB0FF)

    /// The watch page: a wash of colour that lets the watch stand out.
    static let stage = LinearGradient(colors: [tone(0xDCE5E0, 0x1C2622), tone(0xE9EEEA, 0x0E1311), tone(0xF1F3F2, 0x000000)], startPoint: .top, endPoint: .bottom)

    static func color(_ l: Level) -> Color { switch l { case .good: good; case .unknown: quiet; case .warn: warn; case .bad: bad } }

    static let spring = Animation.spring(response: 0.4, dampingFraction: 0.86)
}

/// The round icons of the settings rows. White on each is at least 3 to 1.
enum Badge {
    static let green = Color(red: 0.10, green: 0.58, blue: 0.36), blue = Color(red: 0.16, green: 0.46, blue: 0.90), violet = Color(red: 0.45, green: 0.34, blue: 0.88)
    static let orange = Color(red: 0.82, green: 0.41, blue: 0.05), red = Color(red: 0.84, green: 0.25, blue: 0.24), grey = Color(red: 0.41, green: 0.45, blue: 0.48), teal = Color(red: 0.05, green: 0.52, blue: 0.56)
    private static let all = [green, blue, violet, orange, red, teal, grey]
    /// The same name always gets the same colour.
    static func color(for name: String) -> Color { all[name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % all.count] }
}

/// Big type that still follows the text size chosen in Settings, up to a limit where words stop fitting.
private struct Display: ViewModifier {
    let size: CGFloat, weight: Font.Weight
    @ScaledMetric(relativeTo: .largeTitle) private var hundred: CGFloat = 100
    func body(content: Content) -> some View { content.font(.system(size: size * min(hundred / 100, 1.45), weight: weight).monospacedDigit()) }
}

extension View {
    func display(_ size: CGFloat) -> some View { modifier(Display(size: size, weight: .medium)) }
    func heading(_ size: CGFloat) -> some View { modifier(Display(size: size, weight: .regular)) }
    func note() -> some View { font(.subheadline).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) }
    /// What docks are made of.
    func floating(_ radius: CGFloat) -> some View {
        background { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.card).shadow(color: .black.opacity(0.10), radius: 18, y: 8).shadow(color: .black.opacity(0.05), radius: 2, y: 1) }
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: .rect(cornerRadius: 26, style: .continuous))
    }
}

/// Rows in one card with lines between them. The lines start after the icon.
struct Rows<Content: View>: View {
    var title: String?
    var note: String?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.quiet).padding(.leading, 20).accessibilityAddTraits(.isHeader) }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { r in
                        r
                        if r.id != rows.last?.id { Divide().padding(.leading, 20) }
                    }
                }
            }
            .background(Theme.card, in: .rect(cornerRadius: 26, style: .continuous))
            if let note { Text(note).note().padding(.horizontal, 20) }
        }
    }
}

struct Divide: View { var body: some View { Rectangle().fill(Theme.line).frame(height: 1) } }

struct RoundIcon: View {
    let icon: String
    var color = Badge.grey
    var size: CGFloat = 36
    var body: some View {
        Image(systemName: icon).font(.system(size: size * 0.44, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size).background(color, in: .circle).accessibilityHidden(true)
    }
}

/// A settings row: icon, title, what it is set to now.
struct Row<Trailing: View>: View {
    var icon: String?
    var color = Badge.grey
    let title: String
    var detail: String?
    var detailColor = Theme.quiet
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 16) {
            if let icon { RoundIcon(icon: icon, color: color) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).foregroundStyle(Theme.ink)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(detailColor).contentTransition(.opacity) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 20).padding(.vertical, 12).frame(minHeight: 64)
        .contentShape(.rect)
    }
}
extension Row where Trailing == EmptyView {
    init(icon: String? = nil, color: Color = Badge.grey, title: String, detail: String? = nil, detailColor: Color = Theme.quiet) {
        self.init(icon: icon, color: color, title: title, detail: detail, detailColor: detailColor) { EmptyView() }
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

/// Numbered steps for things only the watch itself can do.
struct Steps: View {
    let title: String
    let steps: [String]
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.headline)
                ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text("\(i + 1)").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.quiet).frame(minWidth: 14)
                        Text(s).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// A page opened from the docks or the settings list.
struct Screen<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 32)
                .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle(title).navigationBarTitleDisplayMode(.large)
        .toolbar(.visible, for: .navigationBar)
    }
}

/// The large title of a page that has the docks below it.
struct PageTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).heading(36).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader) }
}

struct WideButton: ButtonStyle {
    var filled = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.horizontal, 20).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(filled ? Theme.onSolid : Theme.ink)
            .background(filled ? Theme.solid : Theme.pill, in: .capsule)
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Theme.spring, value: configuration.isPressed)
    }
}

/// For whole areas that can be tapped.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect).opacity(configuration.isPressed ? 0.55 : 1).animation(Theme.spring, value: configuration.isPressed)
    }
}

extension Date {
    var ago: String { Date.now.timeIntervalSince(self) < 60 ? "just now" : formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)) }
}

extension Level {
    var icon: String? { switch self { case .good, .unknown: nil; case .warn: "exclamationmark.triangle.fill"; case .bad: "xmark.octagon.fill" } }
}

extension Channel.Kind {
    var title: String { switch self { case .alerts: "Alerts"; case .calls: "Calls"; case .music: "Music"; case .health: "Health" } }
    var icon: String { switch self { case .alerts: "bell.fill"; case .calls: "phone.fill"; case .music: "music.note"; case .health: "heart.fill" } }
    var color: Color { switch self { case .alerts: Badge.orange; case .calls: Badge.green; case .music: Badge.violet; case .health: Badge.red } }
}
