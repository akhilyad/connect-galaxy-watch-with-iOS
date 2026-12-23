import Charts
import SwiftUI

struct RootView: View {
    enum Tab: String { case link, alerts, health, repair }
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var tab = Tab.link

    var body: some View {
        ZStack {
            Theme.page.ignoresSafeArea()
            if model.onboarded {
                TabView(selection: $tab) {
                    SwiftUI.Tab("Link", systemImage: "link", value: Tab.link) { LinkView(open: { tab = $0 }) }
                    SwiftUI.Tab("Alerts", systemImage: "bell", value: Tab.alerts) { AlertsView() }
                    SwiftUI.Tab("Health", systemImage: "heart", value: Tab.health) { HealthView() }
                    SwiftUI.Tab("Repair", systemImage: "wrench.adjustable", value: Tab.repair) { RepairView() }
                }
                .tint(.white)
                .transition(still ? .opacity : .opacity.combined(with: .scale(scale: 1.04)))
            } else {
                OnboardingView().transition(still ? .opacity : .opacity.combined(with: .move(edge: .leading)))
            }
        }
        .animation(Theme.spring, value: model.onboarded)
        #if DEBUG
        .onAppear { if let t = Demo.screen.flatMap({ Tab(rawValue: $0) }) { tab = t } }
        #endif
    }
}

/// The first screen: does it work, and if not, which part.
struct LinkView: View {
    let open: (RootView.Tab) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selected: Channel.Kind?

    private var worst: Level { model.channels.map(\.level).max() ?? .unknown }

    var body: some View {
        Screen(light: Theme.color(model.watch.state == .connected ? worst : .unknown), center: typeSize.isAccessibilitySize ? UnitPoint(x: 0.3, y: 0.4) : UnitPoint(x: 0.77, y: 0.21)) {
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.top, 48).padding(.bottom, 62).padding(.leading, 4)
                VStack(spacing: 0) {
                    ForEach(model.channels) { c in
                        ChannelRow(channel: c, isOpen: selected == c.kind, isLast: c.kind == model.channels.last?.kind, fix: fix(c)) { selected = selected == c.kind ? nil : c.kind }
                    }
                }
                .padding(.vertical, 4)
                .strandPanel()
            }
            .strands(model.channels)
            if model.watch.state == .connected, let p = model.watch.status?.clockProblem() { Notice(text: p).padding(.vertical, 6) }
            today
        }
        // A new problem opens by itself, so its fix is on screen without looking for it.
        .onChange(of: model.channels.first { $0.level == .bad || $0.level == .warn }?.kind, initial: true) { _, now in
            if model.watch.state == .connected { selected = now }
        }
        .animation(Theme.spring, value: selected)
        .animation(Theme.spring, value: model.channels)
        .animation(Theme.spring, value: model.watch.state)
        .sensoryFeedback(.selection, trigger: selected)
        .sensoryFeedback(trigger: worst) { old, new in new == .good ? .success : old == .good ? .warning : nil }
    }

    private var header: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 76)) : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        return layout {
            VStack(alignment: .leading, spacing: 8) {
                Text(headline).heading(31).contentTransition(.opacity).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(subline).note()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            WatchFace(status: model.watch.status, state: model.watch.state)
        }
    }

    /// The day in figures: heart rate with its shape, then the two counts.
    private var today: some View {
        let pair = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return VStack(spacing: 12) {
            figure("Heart rate", model.heart.map { "\(Int($0.bpm.rounded()))" } ?? "None", unit: model.heart == nil ? nil : "bpm", icon: "heart.fill", color: Theme.body, .health,
                   shape: model.hourly.count > 1 && !typeSize.isAccessibilitySize)
            pair {
                figure("Alerts today", "\(model.alertsToday.count)", icon: "message.fill", color: .white, .alerts)
                figure("Steps today", model.steps.formatted(), icon: "figure.walk", color: Theme.body, .health)
            }
        }
        .padding(.top, 2)
    }

    /// Heart rate at a glance, after the column Sparkline on 21st.dev (Appica UI, MIT), drawn with Swift Charts.
    private var spark: some View {
        Chart(model.hourly) { h in
            BarMark(x: .value("Hour", h.hour), yStart: .value("Lowest", h.low), yEnd: .value("Highest", h.high), width: .fixed(6)).foregroundStyle(Theme.bodyBar).cornerRadius(3)
        }
        .chartXAxis(.hidden).chartYAxis(.hidden)
        .chartXScale(domain: .automatic(includesZero: false), range: .plotDimension(padding: 4))
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(maxWidth: 170).frame(height: 62)
    }

    private func figure(_ label: String, _ value: String, unit: String? = nil, icon: String, color: Color, _ tab: RootView.Tab, shape: Bool = false) -> some View {
        Button { open(tab) } label: {
            Card {
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Plate(icon: icon, color: color)
                            Text(label).font(.subheadline.weight(.medium)).foregroundStyle(Theme.quiet)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(value).display(40).contentTransition(.numericText())
                            if let unit { Text(unit).font(.subheadline).foregroundStyle(Theme.quiet) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if shape { spark }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label).accessibilityValue(unit.map { "\(value) \($0)" } ?? value)
        }
        .buttonStyle(PressStyle())
        .accessibilityHint("Opens \(tab == .alerts ? "Alerts" : "Health")")
    }

    private var headline: String {
        switch model.watch.state {
        case .notPaired: return "No watch yet"
        case .bluetoothOff: return "Bluetooth is off"
        case .notAllowed: return "Bluetooth is blocked"
        case .searching: return "Looking for the watch"
        case .connecting: return "Connecting"
        case .connected:
            let bad = model.channels.filter { $0.level == .bad || $0.level == .warn }
            if bad.isEmpty { return worst == .good ? "Everything works" : "Checking the link" }
            guard bad.count == 1 else { return "\(bad.count) things to fix" }
            return "\(bad[0].kind.title) need\(bad[0].kind == .alerts || bad[0].kind == .calls ? "" : "s") a fix"
        }
    }

    private var subline: String {
        switch model.watch.state {
        case .notPaired: "Go to Repair and pair the watch."
        case .bluetoothOff: "Turn Bluetooth on in Settings."
        case .notAllowed: "Allow Bluetooth for Onyx in Settings."
        case .searching, .connecting: model.watch.problem ?? "Keep the watch near. It connects by itself."
        case .connected: model.watch.problem ?? model.watch.status.map { "Watch answered \($0.received.ago)." } ?? "Waiting for the watch's first answer."
        }
    }

    private func fix(_ c: Channel) -> (String, () -> Void)? {
        switch c.fix {
        case .none: nil
        case .bluetoothSettings: ("Open Settings", { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } })
        case .restartAlerts: c.level == .good ? nil : ("Reconnect", { model.watch.restartAlerts() })
        case .sync: ("Update now", { model.watch.sync() })
        }
    }
}

struct ChannelRow: View {
    let channel: Channel
    let isOpen: Bool
    let isLast: Bool
    let fix: (String, () -> Void)?
    let toggle: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: 14) {
                    ChannelNode(kind: channel.kind, level: channel.level)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(channel.kind.title).font(.title3.weight(.semibold))
                        summary
                        if typeSize.isAccessibilitySize, let d = channel.lastSeen { Text(d.ago).note() }
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 8)
                    if !typeSize.isAccessibilitySize, let d = channel.lastSeen { Text(d.ago).font(.subheadline).monospacedDigit().foregroundStyle(Theme.quiet).fixedSize() }
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Theme.quiet).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.vertical, 10)
                .frame(minHeight: 72)
            }
            .buttonStyle(PressStyle())
            .accessibilityHint(isOpen ? "Hides the details" : "Shows the details")
            if isOpen {
                VStack(alignment: .leading, spacing: 14) {
                    Text(channel.detail).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    if let fix { Button(fix.0, action: fix.1).buttonStyle(WideButton(filled: channel.level != .good)) }
                }
                .padding(.leading, 52).padding(.top, 2).padding(.bottom, 18)
                .transition(.opacity.combined(with: .offset(y: -8)))
            }
            if !isLast { Divide().padding(.leading, 52) }
        }
        .padding(.leading, 46).padding(.trailing, 16)
    }

    @ViewBuilder private var summary: some View {
        if channel.level.icon != nil { Notice(text: channel.summary, level: channel.level) } else { Text(channel.summary).note() }
    }
}
