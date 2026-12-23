import SwiftUI

/// Blue-black slate, lit from above. Mint is the link itself, blue is the body's data, amber and coral are trouble. Nothing else has colour.
enum Theme {
    static let ground = Color(red: 0.043, green: 0.063, blue: 0.082)
    static let line = Color.white.opacity(0.12)
    static let quiet = Color(red: 0.71, green: 0.75, blue: 0.80)
    static let good = Color(red: 0.36, green: 0.93, blue: 0.69)
    static let warn = Color(red: 1.0, green: 0.74, blue: 0.33)
    static let bad = Color(red: 1.0, green: 0.47, blue: 0.44)
    static let body = Color(red: 0.45, green: 0.69, blue: 1.0)

    static func color(_ l: Level) -> Color { switch l { case .good: good; case .unknown: quiet; case .warn: warn; case .bad: bad } }

    /// The page: lighter where the light comes from.
    static let page = LinearGradient(colors: [Color(red: 0.094, green: 0.133, blue: 0.165), ground, Color(red: 0.027, green: 0.039, blue: 0.051)], startPoint: .top, endPoint: .bottom)
    static let card = LinearGradient(colors: [Color(red: 0.153, green: 0.192, blue: 0.227), Color(red: 0.098, green: 0.129, blue: 0.157)], startPoint: .top, endPoint: .bottom)
    /// A hairline that catches the light along the top edge and fades down the sides.
    static let edge = LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.09), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom)
    static let bright = LinearGradient(colors: [.white, Color(red: 0.84, green: 0.89, blue: 0.92)], startPoint: .top, endPoint: .bottom)
    static let bodyBar = LinearGradient(colors: [Color(red: 0.62, green: 0.80, blue: 1.0), Color(red: 0.30, green: 0.53, blue: 0.93)], startPoint: .top, endPoint: .bottom)

    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.84)
}

/// Big type that still follows the text size chosen in Settings, up to a limit where words stop fitting.
/// Condensed is for measurements, the normal width is for words.
private struct Display: ViewModifier {
    let size: CGFloat
    let isNumber: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var hundred: CGFloat = 100
    func body(content: Content) -> some View {
        let points = size * min(hundred / 100, 1.45)
        if isNumber { content.font(.system(size: points, weight: .semibold).width(.condensed).monospacedDigit()) }
        else { content.font(.system(size: points, weight: .bold)).tracking(points * -0.03) }
    }
}

/// The page behind every screen, with one soft light: in the corner, or behind the watch where there is one.
struct Backdrop: View {
    var light = Color.clear
    var center = UnitPoint.topTrailing
    var body: some View {
        ZStack {
            Theme.page
            RadialGradient(colors: center == .topTrailing ? [light.opacity(0.20), light.opacity(0.06), .clear] : [light.opacity(0.38), light.opacity(0.12), light.opacity(0.03), .clear], center: center, startRadius: 0, endRadius: center == .topTrailing ? 440 : 330)
                .animation(Theme.spring, value: light)
        }
        .ignoresSafeArea()
    }
}

/// What cards are made of. The light, if any, is the colour of what the card measures.
/// The lit card also gets an outer frame whose edge glows where the light falls, after the
/// Glowing Effect card on 21st.dev (Manu Arora, Aceternity UI, MIT), redrawn for SwiftUI and without the pointer tracking.
struct Surface: View {
    var light: Color?
    var radius: CGFloat = 26
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(Theme.card)
            .overlay { if let light { shape.fill(RadialGradient(colors: [light.opacity(0.20), .clear], center: .topTrailing, startRadius: 0, endRadius: 300)) } }
            .overlay { shape.strokeBorder(Theme.edge, lineWidth: 1) }
            .shadow(color: .black.opacity(0.30), radius: 16, y: 10)
            .background { if let light { rim(light) } }
    }

    private func rim(_ light: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius + 5, style: .continuous)
        return shape.fill(.white.opacity(0.035))
            .overlay { shape.strokeBorder(.white.opacity(0.10), lineWidth: 1) }
            .overlay {
                // Brightest at the top right, gone a quarter of the way round on both sides.
                shape.strokeBorder(AngularGradient(stops: [.init(color: light.opacity(0), location: 0), .init(color: light.opacity(0), location: 0.58), .init(color: light.opacity(0.95), location: 0.87), .init(color: light.opacity(0), location: 1)], center: .center), lineWidth: 1.5)
            }
            .padding(-5)
    }
}

struct Card<Content: View>: View {
    var light: Color?
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { Surface(light: light) }
    }
}

/// A small icon plate for list rows and tiles.
struct Plate: View {
    let icon: String
    var color = Color.white
    var body: some View {
        Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(color)
            .frame(width: 32, height: 32)
            .background(Color.white.opacity(0.07), in: .rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1) }
            .accessibilityHidden(true)
    }
}

struct Divide: View { var body: some View { Rectangle().fill(Theme.line).frame(height: 1) } }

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
    var light = Color.clear
    var center = UnitPoint.topTrailing
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let title { Text(title).heading(36).accessibilityAddTraits(.isHeader).padding(.top, 20).padding(.bottom, 8).padding(.leading, 4) }
                content
            }
            .padding(.horizontal, 16).padding(.bottom, 32)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        // Keeps scrolled text from running under the clock and the Dynamic Island.
        .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14); Color.black }.ignoresSafeArea(edges: [.bottom, .horizontal]) }
        .background { Backdrop(light: light, center: center) }
        .toolbarBackground(Theme.ground, for: .tabBar)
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
            .background {
                let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
                if filled { shape.fill(Theme.bright) } else { shape.fill(.white.opacity(0.10)).overlay { shape.strokeBorder(Theme.edge, lineWidth: 1) } }
            }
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
    func display(_ size: CGFloat) -> some View { modifier(Display(size: size, isNumber: true)) }
    func heading(_ size: CGFloat) -> some View { modifier(Display(size: size, isNumber: false)) }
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
