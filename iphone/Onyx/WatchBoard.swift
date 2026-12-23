import SwiftUI

/// The watch as it is now: its own clock, and its battery around the edge. Its strap is drawn as four lines, one per channel.
struct WatchFace: View {
    var status: WatchStatus?
    var state = WatchConnection.State.connected
    var size: CGFloat = 158
    var light = Theme.good
    @Environment(\.accessibilityReduceMotion) private var still

    private var on: Bool { state == .connected }
    private var low: Bool { status.map { $0.battery <= 15 && !$0.charging } ?? false }

    var body: some View {
        ZStack {
            // Dark glass in a metal rim, so the watch is the deepest thing on a lit page.
            Circle().fill(LinearGradient(colors: [Color(red: 0.055, green: 0.071, blue: 0.086), Color(red: 0.012, green: 0.016, blue: 0.024)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.45), radius: 18, y: 12)
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.12), .white.opacity(0.28)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
            Circle().stroke(Color.white.opacity(0.14), lineWidth: 6).padding(9)
            if on {
                Circle().trim(from: 0, to: status.map { Double($0.battery) / 100 } ?? 1)
                    .stroke(low ? Theme.bad : .white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(9)
                face
            } else if state == .searching || state == .connecting {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { time in
                    Circle().trim(from: 0, to: 0.18)
                        .stroke(.white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(still ? -90 : time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6 * 360)).padding(9)
                }
            }
        }
        .frame(width: size, height: size)
        .background(alignment: .top) { strap }
        .background { Circle().fill(RadialGradient(colors: [light.opacity(0.34), light.opacity(0.10), .clear], center: .center, startRadius: size * 0.42, endRadius: size * 1.25)).frame(width: size * 2.5, height: size * 2.5).animation(Theme.spring, value: light) }
        .anchorPreference(key: BoardAnchors.self, value: .bounds) { BoardAnchors.Value(watch: $0) }
        .accessibilityElement()
        .accessibilityLabel("Watch")
        .accessibilityValue(on ? status.map { "Battery \($0.battery) percent\($0.charging ? ", charging" : "")" } ?? "Connected" : "Not connected")
    }

    private var face: some View {
        VStack(spacing: 0) {
            TimelineView(.everyMinute) { time in
                Text(time.date.addingTimeInterval(clockOffset), format: .dateTime.hour(.conversationalDefaultDigits(amPM: .omitted)).minute())
                    .font(.system(size: size * 0.27, weight: .semibold).width(.condensed).monospacedDigit())
            }
            if let s = status {
                HStack(spacing: 3) {
                    if s.charging { Image(systemName: "bolt.fill") }
                    Text("\(s.battery)%").monospacedDigit().contentTransition(.numericText(value: Double(s.battery)))
                }
                .font(.system(size: size * 0.11, weight: .medium)).foregroundStyle(low ? Theme.bad : Theme.quiet)
            }
        }
    }

    /// What the watch shows differs from this iPhone only when its clock is wrong or it is in another time zone.
    private var clockOffset: TimeInterval {
        guard let s = status, s.received > .distantPast else { return 0 }
        let drift = s.clock.timeIntervalSince(s.received)
        return (abs(drift) >= 120 ? drift : 0) + Double(s.utcOffset - TimeZone.current.secondsFromGMT())
    }

    private var strap: some View {
        HStack(spacing: Strap.gap - 2) { ForEach(0..<4, id: \.self) { _ in Capsule().fill(Color.white.opacity(0.3)).frame(width: 2) } }
            .frame(height: 64)
            .mask(LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom))
            .offset(y: -62)
    }
}

enum Strap { static let gap: CGFloat = 14 }

/// Where the watch and the channel icons ended up, so the lines can be drawn between them.
struct BoardAnchors: PreferenceKey {
    struct Value { var watch: Anchor<CGRect>?; var panel: Anchor<CGRect>?; var nodes: [Channel.Kind: Anchor<CGRect>] = [:] }
    static var defaultValue: Value { Value() }
    static func reduce(value: inout Value, nextValue: () -> Value) {
        let n = nextValue()
        value.watch = value.watch ?? n.watch
        value.panel = value.panel ?? n.panel
        value.nodes.merge(n.nodes) { a, _ in a }
    }
}

struct ChannelNode: View {
    let kind: Channel.Kind
    let level: Level
    var size: CGFloat = 38
    private var trouble: Bool { level == .warn || level == .bad }
    var body: some View {
        Image(systemName: kind.icon)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(trouble ? Theme.ground : .white)
            .frame(width: size, height: size)
            .background(trouble ? Theme.color(level) : Theme.ground, in: .circle)
            .overlay { Circle().strokeBorder(Theme.color(level).opacity(trouble ? 1 : 0.6), lineWidth: 2) }
            .anchorPreference(key: BoardAnchors.self, value: .bounds) { BoardAnchors.Value(nodes: [kind: $0]) }
            .accessibilityHidden(true)
    }
}

/// From the strap down, across, and down the left edge into a row. The lines run beside each other and never cross.
struct RailPath: Shape, Equatable {
    var start: CGPoint, end: CGPoint, lane: CGFloat, rail: CGFloat
    let turn: CGFloat, drop: CGFloat

    var animatableData: AnimatablePair<CGPoint.AnimatableData, AnimatablePair<CGPoint.AnimatableData, AnimatablePair<CGFloat, CGFloat>>> {
        get { .init(start.animatableData, .init(end.animatableData, .init(lane, rail))) }
        set { start.animatableData = newValue.first; end.animatableData = newValue.second.first; lane = newValue.second.second.first; rail = newValue.second.second.second }
    }

    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: start)
            p.addArc(tangent1End: CGPoint(x: start.x, y: lane), tangent2End: CGPoint(x: rail, y: lane), radius: turn)
            p.addArc(tangent1End: CGPoint(x: rail, y: lane), tangent2End: CGPoint(x: rail, y: end.y), radius: drop)
            p.addArc(tangent1End: CGPoint(x: rail, y: end.y), tangent2End: end, radius: 9)
            p.addLine(to: end)
        }
    }
}

/// From the strap straight down to an icon below the watch.
struct FanPath: Shape, Equatable {
    var start: CGPoint, end: CGPoint
    var animatableData: AnimatablePair<CGPoint.AnimatableData, CGPoint.AnimatableData> {
        get { .init(start.animatableData, end.animatableData) }
        set { start.animatableData = newValue.first; end.animatableData = newValue.second }
    }
    func path(in rect: CGRect) -> Path {
        Path { p in
            let half = (end.y - start.y) * 0.55
            p.move(to: start)
            p.addCurve(to: end, control1: CGPoint(x: start.x, y: start.y + half), control2: CGPoint(x: end.x, y: end.y - half))
        }
    }
}

/// One channel. Working: a solid line with a pulse in the direction things travel. In doubt: dashed. Broken: a gap.
struct Strand<P: Shape & Equatable>: View {
    let path: P
    let channel: Channel
    let index: Int
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var still

    private var color: Color { Theme.color(channel.level) }

    var body: some View {
        ZStack {
            switch channel.level {
            case .good:
                line(0, 1).stroke(color.opacity(0.6), lineWidth: 2)
                if !still && drawn {
                    TimelineView(.animation(minimumInterval: 1 / 30)) { time in pulse(time.date.timeIntervalSinceReferenceDate) }
                }
            case .warn, .unknown:
                line(0, 1).stroke(color.opacity(0.9), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 7]))
            case .bad:
                line(0, 0.26).stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                line(0.4, 1).stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
        }
        .animation(Theme.spring, value: path)
        .animation(still ? nil : .easeInOut(duration: 0.9).delay(0.12 + Double(index) * 0.1), value: drawn)
        .onAppear { drawn = true }
    }

    private func line(_ from: CGFloat, _ to: CGFloat) -> some Shape { path.trim(from: from, to: drawn || still ? to : from) }

    private func pulse(_ t: Double) -> some View {
        var at = (t * 0.24 + Double(index) * 0.31).truncatingRemainder(dividingBy: 1) * 1.3 - 0.15
        if !channel.kind.towardsPhone { at = 1 - at }   // the path starts at the watch
        let from = min(1, max(0, at - 0.07)), to = min(1, max(0, at + 0.07))
        return path.trim(from: from, to: to).stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round)).opacity(to > from ? 1 : 0)
    }
}

extension View {
    /// The card the lines run into. It is drawn together with them, so it stays underneath.
    func strandPanel() -> some View { transformAnchorPreference(key: BoardAnchors.self, value: .bounds) { $0.panel = $1 } }

    /// Draws the channels' lines behind a view that holds a WatchFace and ChannelNodes.
    func strands(_ channels: [Channel], fan: Bool = false) -> some View {
        backgroundPreferenceValue(BoardAnchors.self) { a in
            GeometryReader { g in
                let panel = a.panel.map { g[$0] }
                if let panel { Surface().frame(width: panel.width, height: panel.height).offset(x: panel.minX, y: panel.minY).animation(Theme.spring, value: panel) }
                if let w = a.watch {
                    let watch = g[w]
                    ForEach(Array(channels.enumerated()), id: \.element.id) { i, c in
                        if let n = a.nodes[c.kind] {
                            if fan { Strand(path: fanPath(watch, g[n], i, channels.count), channel: c, index: i) }
                            else { Strand(path: railPath(watch, g[n], i, channels.count, left: panel.map { $0.minX + 14 } ?? 1), channel: c, index: i) }
                        }
                    }
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func leave(_ watch: CGRect, _ place: Int, _ count: Int) -> CGPoint {
        let dx = (CGFloat(place) - CGFloat(count - 1) / 2) * Strap.gap, r = watch.width / 2
        return CGPoint(x: watch.midX + dx, y: watch.midY + (r * r - dx * dx).squareRoot())
    }

    private func fanPath(_ watch: CGRect, _ node: CGRect, _ i: Int, _ count: Int) -> FanPath {
        FanPath(start: leave(watch, i, count), end: CGPoint(x: node.midX, y: node.minY))
    }

    /// The lowest row takes the leftmost strap line, the highest lane and the outermost rail. That order keeps them apart.
    private func railPath(_ watch: CGRect, _ node: CGRect, _ i: Int, _ count: Int, left: CGFloat) -> RailPath {
        let place = count - 1 - i, p = CGFloat(place)
        return RailPath(start: leave(watch, place, count), end: CGPoint(x: node.minX, y: node.midY),
                        lane: watch.maxY + 16 + p * 9, rail: left + p * 6, turn: 12 + p * 9, drop: 10 + CGFloat(i) * 6)
    }
}
