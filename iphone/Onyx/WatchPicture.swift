import SwiftUI

/// The watch as it is now: its own clock, battery and newest readings, in a round case on its strap.
struct WatchPicture: View {
    var status: WatchStatus?
    var state = WatchConnection.State.connected
    var heart: Int?
    var steps: Int?
    /// Width of the case. The strap makes the whole picture 1.9 times as high.
    var size: CGFloat = 230
    @Environment(\.accessibilityReduceMotion) private var still

    private var on: Bool { state == .connected }
    private var low: Bool { status.map { $0.battery <= 15 && !$0.charging } ?? false }

    var body: some View {
        ZStack {
            strap
            crown
            caseAndGlass
            dial.frame(width: size * 0.80, height: size * 0.80).clipShape(.circle)
        }
        .frame(width: size * 1.06, height: size * 1.9)
        .environment(\.dynamicTypeSize, .large)   // a picture of a watch, so its letters stay in proportion
        .accessibilityElement()
        .accessibilityLabel("Watch")
        .accessibilityValue(on ? status.map { "Battery \($0.battery) percent\($0.charging ? ", charging" : "")" } ?? "Connected" : "Not connected")
    }

    private var strap: some View {
        VStack(spacing: size * 0.62) {
            band.mask(LinearGradient(colors: [.clear, .black.opacity(0.9), .black], startPoint: .top, endPoint: .bottom))
            band.scaleEffect(y: -1).mask(LinearGradient(colors: [.black, .black.opacity(0.9), .clear], startPoint: .top, endPoint: .bottom))
        }
    }

    private var band: some View {
        StrapShape().fill(LinearGradient(colors: [Color(white: 0.30), Color(white: 0.20), Color(white: 0.26)], startPoint: .leading, endPoint: .trailing))
            .overlay { StrapShape().stroke(.white.opacity(0.12), lineWidth: 1) }
            .frame(width: size * 0.66, height: size * 0.64)
    }

    private var crown: some View {
        VStack(spacing: size * 0.17) {
            ForEach(0..<2, id: \.self) { _ in
                Capsule().fill(LinearGradient(colors: [Color(white: 0.42), Color(white: 0.24)], startPoint: .top, endPoint: .bottom)).frame(width: size * 0.05, height: size * 0.15)
            }
        }
        .offset(x: size * 0.502)
    }

    private var caseAndGlass: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(white: 0.52), Color(white: 0.24), Color(white: 0.34)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(0.28), radius: size * 0.09, y: size * 0.06)
            Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1)
            Circle().fill(Color(white: 0.05)).padding(size * 0.035)
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .clear, .white.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5).padding(size * 0.035)
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder private var dial: some View {
        ZStack {
            if on {
                RadialGradient(colors: [Color(red: 0.12, green: 0.27, blue: 0.23), Color(red: 0.02, green: 0.05, blue: 0.05)], center: .init(x: 0.5, y: 0.1), startRadius: 0, endRadius: size * 0.7)
                battery
                VStack(spacing: size * 0.012) {
                    TimelineView(.everyMinute) { t in
                        let now = t.date.addingTimeInterval(clockOffset)
                        VStack(spacing: size * 0.005) {
                            Text(now, format: .dateTime.weekday(.abbreviated).day()).font(.system(size: size * 0.062, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                            Text(now, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute()).font(.system(size: size * 0.235, weight: .semibold).monospacedDigit()).tracking(-size * 0.006).foregroundStyle(.white)
                        }
                    }
                    HStack(spacing: size * 0.05) {
                        if let heart { figure("heart.fill", "\(heart)", Color(red: 1, green: 0.52, blue: 0.50)) }
                        if let steps, steps > 0 { figure("figure.walk", steps.formatted(), Color(red: 0.50, green: 0.90, blue: 0.70)) }
                    }
                }
            } else {
                Color(white: 0.03)
                if state == .searching || state == .connecting {
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { t in
                        Circle().trim(from: 0, to: 0.2).stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: size * 0.018, lineCap: .round))
                            .rotationEffect(.degrees(still ? -90 : t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6 * 360)).padding(size * 0.28)
                    }
                } else { Image(systemName: "applewatch.slash").font(.system(size: size * 0.13)).foregroundStyle(.white.opacity(0.5)) }
            }
        }
        .animation(still ? nil : .easeInOut(duration: 0.5), value: on)
    }

    private var battery: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: size * 0.016)
            Circle().trim(from: 0, to: status.map { Double($0.battery) / 100 } ?? 0)
                .stroke(low ? Color(red: 1, green: 0.5, blue: 0.47) : Color(red: 0.45, green: 0.88, blue: 0.68), style: StrokeStyle(lineWidth: size * 0.016, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(size * 0.03)
    }

    private func figure(_ icon: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: size * 0.018) { Image(systemName: icon).font(.system(size: size * 0.05)).foregroundStyle(color); Text(text).font(.system(size: size * 0.066, weight: .medium).monospacedDigit()).foregroundStyle(.white) }
    }

    /// What the watch shows differs from this iPhone only when its clock is wrong or it is in another time zone.
    private var clockOffset: TimeInterval {
        guard let s = status, s.received > .distantPast else { return 0 }
        let drift = s.clock.timeIntervalSince(s.received)
        return (abs(drift) >= 120 ? drift : 0) + Double(s.utcOffset - TimeZone.current.secondsFromGMT())
    }
}

/// Half a strap: narrow at the far end, wide where it meets the case.
private struct StrapShape: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            let inset = r.width * 0.10
            p.move(to: CGPoint(x: r.minX + inset, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX - inset, y: r.minY))
            p.addCurve(to: CGPoint(x: r.maxX, y: r.maxY), control1: CGPoint(x: r.maxX - inset, y: r.midY), control2: CGPoint(x: r.maxX - inset * 0.3, y: r.maxY * 0.8))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.addCurve(to: CGPoint(x: r.minX + inset, y: r.minY), control1: CGPoint(x: r.minX + inset * 0.3, y: r.maxY * 0.8), control2: CGPoint(x: r.minX + inset, y: r.midY))
        }
    }
}
