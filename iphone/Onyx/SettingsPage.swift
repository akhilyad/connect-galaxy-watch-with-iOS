import SwiftUI

struct SettingsPage: View {
    let open: (Route) -> Void
    @Environment(AppModel.self) private var model
    @State private var contactsOn = ContactsSender.isOn
    @State private var confirmForget = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private var connected: Bool { model.watch.state == .connected }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageTitle("Watch settings").padding(.horizontal, 8).padding(.top, 20)
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    BigButton(title: model.watch.isFinding ? "Stop the sound" : "Find my watch", icon: "speaker.wave.3.fill", active: model.watch.isFinding) { model.watch.find(!model.watch.isFinding) }
                    BigButton(title: model.watch.isSyncing ? "Updating" : "Update now", icon: "arrow.triangle.2.circlepath", active: model.watch.isSyncing) { model.watch.sync() }
                }
                .disabled(!connected)
                Rows {
                    link(.link, icon: "link", color: Badge.teal, detail: model.headline)
                    link(.health, icon: "heart.fill", color: Badge.red, detail: model.heart.map { "\(Int($0.bpm.rounded())) bpm \($0.date.ago), \(model.steps.formatted()) steps today" } ?? "Heart rate and steps")
                }
                Rows {
                    link(.notifications, icon: "bell.fill", color: Badge.orange, detail: model.rules.muted.isEmpty ? "All apps" : "\(model.rules.muted.count) app\(model.rules.muted.count == 1 ? "" : "s") turned off")
                    link(.quick, icon: "speaker.wave.2.fill", color: Badge.violet, title: "Sound and screen", detail: "Volume, Do Not Disturb, brightness")
                    link(.tiles, icon: "square.stack.fill", color: Badge.blue, detail: nil)
                    link(.apps, icon: "circle.grid.3x3.fill", color: Badge.green, detail: nil)
                }
                Rows(note: "Names and numbers go to the watch, and nowhere else.") {
                    Toggle(isOn: $contactsOn) { HStack(spacing: 16) { RoundIcon(icon: "person.fill", color: Badge.blue); Text("Call back by name") } }
                        .tint(Theme.good).padding(.horizontal, 20).padding(.vertical, 12).frame(minHeight: 64)
                }
                Rows {
                    link(.log, icon: "icloud.fill", color: Badge.grey, detail: model.log.isOn ? "On" : "Off")
                    link(.pairing, icon: "plus", color: Badge.grey, detail: nil)
                    if model.watch.state != .notPaired {
                        Button { confirmForget = true } label: { Row(icon: "trash.fill", color: Badge.grey, title: "Forget this watch") }.buttonStyle(PressStyle())
                    }
                }
                Text("Onyx \(OnlineLog.version)\(model.watch.status.map { ", WatchLink \($0.app)" } ?? "")").note().padding(.horizontal, 20)
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background(Theme.ground.ignoresSafeArea())
        .onChange(of: contactsOn) { _, on in
            guard on != ContactsSender.isOn else { return }
            guard on else { return ContactsSender.turnOff() }
            Task { contactsOn = await ContactsSender.turnOn(); if contactsOn { model.watch.sendContacts() } }
        }
        .confirmationDialog("Forget this watch?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Forget watch", role: .destructive) { model.watch.forget() }
        } message: { Text("Also remove it in Settings > Bluetooth to stop alerts and calls.") }
    }

    private func link(_ r: Route, icon: String, color: Color, title: String? = nil, detail: String?) -> some View {
        Button { open(r) } label: {
            Row(icon: icon, color: color, title: title ?? r.title, detail: detail) { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.quiet).accessibilityHidden(true) }
        }
        .buttonStyle(PressStyle())
    }
}

/// The two dark buttons at the top of the settings.
private struct BigButton: View {
    let title: String, icon: String, active: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold)).symbolEffect(.pulse, isActive: active)
                Text(title).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
            }
            .foregroundStyle(Theme.onSolid).padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Theme.solid, in: .capsule)
            .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(PressStyle())
    }
}

struct LogPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Screen(title: Route.log.title) {
            Rows(note: "Lets your family see from afar why the link fails. It holds times, counts and errors. Messages, names, numbers, app names and health readings are never in it. Turning it off deletes it.") {
                Toggle(isOn: Binding(get: { model.log.isOn }, set: { on in
                    if on { model.log.turnOn(); Task { await model.sendLog() } } else { Task { await model.log.turnOff() } }
                })) { Text("Online log") }
                .tint(Theme.good).padding(.horizontal, 20).padding(.vertical, 12).frame(minHeight: 60)
            }
            if model.log.isOn {
                Text(model.log.waiting == 0 ? model.log.lastSent.map { "Up to date, sent \($0.ago)." } ?? "Nothing sent yet." : "\(model.log.waiting) entries waiting.").note().padding(.horizontal, 20)
            }
            if let p = model.log.problem { Notice(text: p).padding(.horizontal, 20) }
        }
    }
}
