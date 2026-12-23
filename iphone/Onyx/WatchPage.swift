import SwiftUI

/// The first page: the watch itself, its battery, and one line that says whether everything works.
struct WatchPage: View {
    let open: (Route) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    private var worst: Level { model.linkLevel }

    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    Spacer(minLength: 12)
                    VStack(spacing: 18) {
                        Button { open(.link) } label: {
                            WatchPicture(status: model.watch.status, state: model.watch.state, heart: model.heart.map { Int($0.bpm.rounded()) }, steps: model.steps,
                                         size: min(g.size.width * 0.60, typeSize.isAccessibilitySize ? 170 : max(150, (g.size.height - 210) / 1.75), 270))
                        }
                        .buttonStyle(PressStyle()).accessibilityHint("Opens the link's details")
                        state
                    }
                    .frame(maxWidth: .infinity)
                    Spacer(minLength: 22)
                }
                .padding(.horizontal, 24).padding(.top, 20)
                .frame(minHeight: g.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Theme.stage.ignoresSafeArea())
        .animation(Theme.spring, value: model.watch.state)
        .sensoryFeedback(trigger: worst) { old, new in new == .good ? .success : old == .good ? .warning : nil }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                PageTitle(model.watch.status?.title ?? "Galaxy Watch")
                if let s = model.watch.status {
                    HStack(spacing: 6) {
                        Image(systemName: s.charging ? "battery.100percent.bolt" : s.battery <= 15 ? "battery.0percent" : s.battery < 60 ? "battery.50percent" : "battery.100percent")
                        Text("\(s.battery)%\(s.charging ? ", charging" : "")").monospacedDigit().contentTransition(.numericText(value: Double(s.battery)))
                        if model.watch.state != .connected { Text(s.received.ago) }
                    }
                    .font(.subheadline).foregroundStyle(s.battery <= 15 && !s.charging ? Theme.bad : Theme.quiet)
                    .accessibilityElement(children: .combine)
                }
            }
            Spacer()
            Menu {
                Button("Update now", systemImage: "arrow.triangle.2.circlepath") { model.watch.sync() }.disabled(model.watch.state != .connected)
                Button(model.watch.isFinding ? "Stop the sound" : "Find my watch", systemImage: "speaker.wave.3") { model.watch.find(!model.watch.isFinding) }.disabled(model.watch.state != .connected)
                Button("Reconnect alerts and music", systemImage: "arrow.clockwise") { model.watch.restartAlerts() }.disabled(model.watch.state != .connected)
            } label: {
                Image(systemName: "ellipsis").rotationEffect(.degrees(90)).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink).frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("More")
        }
    }

    private var state: some View {
        Button { open(model.watch.state == .notPaired ? .pairing : .link) } label: {
            HStack(spacing: 9) {
                if let icon = worst.icon, model.watch.state == .connected { Image(systemName: icon).foregroundStyle(Theme.color(worst)) }
                else if model.watch.state == .searching || model.watch.state == .connecting { ProgressView().controlSize(.small) }
                else { Circle().fill(Theme.color(model.watch.state == .connected ? worst : .unknown)).frame(width: 9, height: 9) }
                Text(model.headline).font(.subheadline.weight(.medium)).contentTransition(.opacity)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.quiet)
            }
            .padding(.horizontal, 18).frame(minHeight: 44)
            .floating(22)
        }
        .buttonStyle(PressStyle())
    }
}

extension AppModel {
    var linkLevel: Level { channels.map(\.level).max() ?? .unknown }

    var headline: String {
        switch watch.state {
        case .notPaired: return "Pair the watch"
        case .bluetoothOff: return "Bluetooth is off"
        case .notAllowed: return "Bluetooth is blocked"
        case .searching: return "Looking for the watch"
        case .connecting: return "Connecting"
        case .connected:
            let bad = channels.filter { $0.level == .bad || $0.level == .warn }
            if bad.isEmpty { return linkLevel == .good ? "Everything works" : "Checking the link" }
            guard bad.count == 1 else { return "\(bad.count) things to fix" }
            return "\(bad[0].kind.title) need\(bad[0].kind == .alerts || bad[0].kind == .calls ? "" : "s") a fix"
        }
    }

    var linkExplanation: String {
        switch watch.state {
        case .notPaired: "Open Settings in Onyx, then Pair the watch."
        case .bluetoothOff: "Turn Bluetooth on in the iPhone's Settings."
        case .notAllowed: "Allow Bluetooth for Onyx in the iPhone's Settings."
        case .searching, .connecting: watch.problem ?? "Keep the watch near. It connects by itself."
        case .connected: watch.problem ?? watch.status.map { "The watch answered \($0.received.ago)." } ?? "Waiting for the watch's first answer."
        }
    }
}

/// What works and what doesn't, one row per thing the watch does, each with its own fix.
struct LinkPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var chosen: Channel.Kind?

    var body: some View {
        Screen(title: Route.link.title) {
            Card {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.headline).font(.title3.weight(.semibold))
                    Text(model.linkExplanation).note()
                }
            }
            if model.watch.state == .connected, let p = model.watch.status?.clockProblem() { Notice(text: p).padding(.horizontal, 20) }
            Rows { ForEach(model.channels) { row($0) } }
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Alerts or music stopped?").font(.headline)
                    Text("Reconnecting takes a few seconds and changes no settings.").note()
                    Button("Reconnect alerts and music") { model.watch.restartAlerts() }.buttonStyle(WideButton(filled: false)).disabled(model.watch.state != .connected)
                }
            }
            if !model.problems.isEmpty {
                Rows(title: "Problems since Onyx started") {
                    ForEach(model.problems.prefix(6)) { p in
                        Row(title: p.problemTitle) { Text(p.at.formatted(date: .omitted, time: .shortened)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.quiet) }
                    }
                }
            }
        }
        // A new problem opens by itself, so its fix is on screen without looking for it.
        .onChange(of: model.channels.first { $0.level == .bad || $0.level == .warn }?.kind, initial: true) { _, now in if model.watch.state == .connected { chosen = now } }
        .animation(Theme.spring, value: chosen)
        .animation(Theme.spring, value: model.channels)
        .refreshable { await model.watch.refresh() }
    }

    private func row(_ c: Channel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { chosen = chosen == c.kind ? nil : c.kind } label: {
                Row(icon: c.kind.icon, color: c.kind.color, title: c.kind.title, detail: c.lastSeen.map { "\(c.summary), \($0.ago)" } ?? c.summary, detailColor: Theme.color(c.level == .good ? .unknown : c.level)) {
                    HStack(spacing: 10) {
                        Image(systemName: c.level.icon ?? (c.level == .good ? "checkmark.circle.fill" : "ellipsis.circle")).foregroundStyle(Theme.color(c.level)).accessibilityHidden(true)
                        Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Theme.quiet).rotationEffect(.degrees(chosen == c.kind ? 180 : 0)).accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(PressStyle())
            .accessibilityHint(chosen == c.kind ? "Hides the details" : "Shows the details")
            if chosen == c.kind {
                VStack(alignment: .leading, spacing: 14) {
                    Text(c.detail).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    if let fix = fix(c) { Button(fix.0, action: fix.1).buttonStyle(WideButton(filled: c.level != .good)) }
                }
                .padding(.leading, 72).padding(.trailing, 20).padding(.bottom, 18)
                .transition(.opacity)
            }
        }
        .clipped()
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

extension LogRecord {
    var problemTitle: String {
        switch code {
        case "silent": "Connected, but the watch didn't answer"
        case "setup": "Setting up the link failed"
        case "write": "A message to the watch failed"
        case "control": "A change didn't reach the watch"
        case "refused": "The watch refused a change"
        default: "A transfer was interrupted"
        }
    }
}
