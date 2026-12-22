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
        Screen {
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.top, 48).padding(.bottom, 60)
                ForEach(model.channels) { c in
                    ChannelRow(channel: c, isOpen: selected == c.kind, isLast: c.kind == model.channels.last?.kind, fix: fix(c)) { selected = selected == c.kind ? nil : c.kind }
                }
            }
            .strands(model.channels)
            if model.watch.state == .connected, let p = model.watch.status?.clockProblem() { Notice(text: p).padding(.vertical, 6) }
            today.padding(.top, 14)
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
                Text(headline).display(40).lineSpacing(-2).contentTransition(.opacity).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(subline).note()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            WatchFace(status: model.watch.status, state: model.watch.state)
        }
    }

    private var today: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18)) : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return Card {
            layout {
                figure("Alerts today", "\(model.alertsToday.count)", .alerts)
                figure("Heart rate", model.heart.map { "\(Int($0.bpm.rounded()))" } ?? "None", .health)
                figure("Steps today", model.steps.formatted(), .health)
            }
        }
    }

    private func figure(_ label: String, _ value: String, _ tab: RootView.Tab) -> some View {
        Button { open(tab) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(value).display(32).contentTransition(.numericText())
                Text(label).font(.footnote).foregroundStyle(Theme.quiet)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label).accessibilityValue(value)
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
            if !isLast { Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 52) }
        }
        .padding(.leading, 32)
    }

    @ViewBuilder private var summary: some View {
        if channel.level.icon != nil { Notice(text: channel.summary, level: channel.level) } else { Text(channel.summary).note() }
    }
}
