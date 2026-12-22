import SwiftUI

struct RootView: View {
    enum Tab: String { case link, alerts, health, repair }
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var tab = Tab.link

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            if model.onboarded {
                TabView(selection: $tab) {
                    SwiftUI.Tab("Link", systemImage: "point.3.connected.trianglepath.dotted", value: Tab.link) { LinkView(open: { tab = $0 }) }
                    SwiftUI.Tab("Alerts", systemImage: "bell", value: Tab.alerts) { AlertsView() }
                    SwiftUI.Tab("Health", systemImage: "heart", value: Tab.health) { HealthView() }
                    SwiftUI.Tab("Repair", systemImage: "wrench.adjustable", value: Tab.repair) { RepairView() }
                }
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
    @State private var selected: Channel.Kind?

    private var worst: Level { model.channels.map(\.level).max() ?? .unknown }

    var body: some View {
        Screen(title: "Onyx") {
            VStack(alignment: .leading, spacing: 6) {
                Text(headline).font(.headline2).contentTransition(.opacity)
                Text(subline).note()
            }
            LinkLines(channels: model.channels, selected: selected)
            ForEach(model.channels) { c in ChannelCard(channel: c, isOpen: selected == c.kind, fix: fix(c)) { selected = selected == c.kind ? nil : c.kind } }
            if let s = model.watch.status, let p = s.clockProblem() {
                Card(tint: Theme.warn) { Label(p, systemImage: "clock.badge.exclamationmark").foregroundStyle(Theme.warn) }
            }
            if let s = model.watch.status {
                Card {
                    HStack {
                        Label("Watch battery", systemImage: s.charging ? "battery.100percent.bolt" : "battery.75percent")
                        Spacer()
                        Text("\(s.battery)%").monospacedDigit().foregroundStyle(s.battery <= 15 && !s.charging ? Theme.bad : .white)
                    }
                }
            }
        }
        // A new problem opens by itself, so its fix is on screen without looking for it.
        .onChange(of: model.channels.first { $0.level == .bad || $0.level == .warn }?.kind, initial: true) { _, now in
            if model.watch.state == .connected { selected = now }
        }
        .animation(Theme.spring, value: selected)
        .animation(Theme.spring, value: model.channels)
        .sensoryFeedback(.selection, trigger: selected)
        .sensoryFeedback(trigger: worst) { old, new in new == .good ? .success : old == .good ? .warning : nil }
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
            if bad.isEmpty { return worst == .good ? "Everything is working" : "Connected, checking" }
            return bad.count == 1 ? "\(bad[0].kind.title) need\(bad[0].kind == .alerts || bad[0].kind == .calls ? "" : "s") attention" : "\(bad.count) things need attention"
        }
    }

    private var subline: String {
        switch model.watch.state {
        case .notPaired: "Go to Repair and pair the watch."
        case .bluetoothOff: "Turn Bluetooth on in Settings."
        case .notAllowed: "Allow Bluetooth for Onyx in Settings."
        case .searching, .connecting: model.watch.problem ?? "Keep the watch near. It connects by itself."
        case .connected: model.watch.problem ?? model.watch.status.map { "The watch answered \($0.received.ago)." } ?? "Waiting for the watch's first answer."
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

struct ChannelCard: View {
    let channel: Channel
    let isOpen: Bool
    let fix: (String, () -> Void)?
    let toggle: () -> Void

    var body: some View {
        Card(tint: channel.level == .good || channel.level == .unknown ? nil : Theme.color(channel.level)) {
            VStack(alignment: .leading, spacing: 14) {
                Button(action: toggle) {
                    HStack(spacing: 14) {
                        Image(systemName: channel.kind.icon).font(.title3).foregroundStyle(Theme.color(channel.level)).frame(width: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(channel.kind.title).font(.headline)
                            if let d = channel.lastSeen { Text("\(channel.kind == .health ? "Last reading" : "Last one") \(d.ago)").font(.subheadline).foregroundStyle(Theme.quiet) }
                        }
                        Spacer(minLength: 8)
                        Text(channel.summary).font(.subheadline.weight(.medium)).foregroundStyle(Theme.color(channel.level)).multilineTextAlignment(.trailing)
                        Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Theme.quiet).rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(isOpen ? "Hides the details" : "Shows the details")
                if isOpen {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(channel.detail).note()
                        if let fix { Button(fix.0, action: fix.1).buttonStyle(WideButton(filled: channel.level != .good)) }
                    }
                    .transition(.opacity.combined(with: .offset(y: -8)))
                }
            }
        }
    }
}
