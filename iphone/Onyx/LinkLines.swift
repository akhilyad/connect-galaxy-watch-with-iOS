import SwiftUI

/// The link drawn as it is: one line per channel between the phone and the watch. A working line carries a moving pulse,
/// a troubled one is dashed, and a broken one stops halfway.
struct LinkLines: View {
    let channels: [Channel]
    var selected: Channel.Kind?
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still || !channels.contains { $0.level == .good })) { time in
            Canvas { g, size in draw(g, size, still ? 0.5 : time.date.timeIntervalSinceReferenceDate) }
        }
        .frame(height: 168)
        .accessibilityElement()
        .accessibilityLabel("Link between iPhone and watch")
        .accessibilityValue(channels.map { "\($0.kind.title): \($0.summary)" }.joined(separator: ", "))
    }

    private func draw(_ g: GraphicsContext, _ size: CGSize, _ t: Double) {
        let phone = CGRect(x: 4, y: size.height / 2 - 62, width: 62, height: 124)
        let watch = CGRect(x: size.width - 82, y: size.height / 2 - 39, width: 78, height: 78)
        let outline = GraphicsContext.Shading.color(.white.opacity(0.75))
        g.stroke(Path(roundedRect: phone, cornerRadius: 15), with: outline, lineWidth: 2)
        g.fill(Path(roundedRect: CGRect(x: phone.midX - 9, y: phone.minY + 9, width: 18, height: 5), cornerRadius: 2.5), with: outline)
        // A round watch in a squarish case, with its strap.
        for y in [watch.minY - 21, watch.maxY + 3] { g.fill(Path(roundedRect: CGRect(x: watch.midX - 20, y: y, width: 40, height: 18), cornerRadius: 6), with: .color(.white.opacity(0.16))) }
        g.stroke(Path(ellipseIn: watch), with: outline, lineWidth: 2)
        g.stroke(Path(ellipseIn: watch.insetBy(dx: 7, dy: 7)), with: .color(.white.opacity(0.18)), lineWidth: 1)

        for (i, c) in channels.enumerated() {
            let spread = CGFloat(i) - CGFloat(channels.count - 1) / 2
            let a = CGPoint(x: phone.maxX + 8, y: size.height / 2 + spread * 26)
            let b = CGPoint(x: watch.minX - 6 + abs(spread) * 3, y: size.height / 2 + spread * 15)
            let mid = (a.x + b.x) / 2
            let path = Path { p in p.move(to: a); p.addCurve(to: b, control1: CGPoint(x: mid, y: a.y + spread * 10), control2: CGPoint(x: mid, y: b.y + spread * 10)) }
            let color = Theme.color(c.level)
            let strength = selected == nil || selected == c.kind ? 1.0 : 0.3
            switch c.level {
            case .good:
                g.stroke(path, with: .color(color.opacity(0.28 * strength)), lineWidth: 2)
                var at = (t * 0.42 + Double(i) * 0.27).truncatingRemainder(dividingBy: 1)
                if c.kind.towardsPhone { at = 1 - at }
                let pulse = path.trimmedPath(from: max(0, at - 0.09), to: min(1, at + 0.09))
                g.stroke(pulse, with: .color(color.opacity(strength)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            case .warn, .unknown:
                g.stroke(path, with: .color(color.opacity(0.8 * strength)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 7]))
            case .bad:
                g.stroke(path.trimmedPath(from: 0, to: 0.36), with: .color(color.opacity(strength)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                g.stroke(path.trimmedPath(from: 0.64, to: 1), with: .color(color.opacity(strength)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
        }
    }
}
