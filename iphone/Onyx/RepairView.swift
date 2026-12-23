import SwiftUI

struct RepairView: View {
    @Environment(AppModel.self) private var model
    @State private var contactsOn = ContactsSender.isOn
    @State private var confirmForget = false
    @State private var pairing = false
    @Environment(\.dynamicTypeSize) private var typeSize
    private var connected: Bool { model.watch.state == .connected }

    var body: some View {
        Screen(title: "Repair") {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Tile(title: model.watch.isFinding ? "Stop the sound" : "Find the watch", text: model.watch.isFinding ? "Ringing now" : "Makes it ring", filled: true) {
                    Image(systemName: "speaker.wave.3.fill").symbolEffect(.variableColor.iterative, isActive: model.watch.isFinding)
                } action: { model.watch.find(!model.watch.isFinding) }
                .disabled(!connected || model.watch.version < 2)
                Tile(title: model.watch.isSyncing ? "Updating" : "Update now", text: model.watch.lastSynced.map { "Updated \($0.ago)" } ?? "Not updated yet", filled: false) {
                    Image(systemName: "arrow.triangle.2.circlepath").symbolEffect(.rotate, isActive: model.watch.isSyncing)
                } action: { model.watch.sync() }
                .disabled(!connected || model.watch.isSyncing)
            }
            .fixedSize(horizontal: false, vertical: true)
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Alerts or music stopped?").font(.headline)
                    Text("Reconnecting takes a few seconds and changes no settings.").note()
                    Button("Reconnect alerts and music") { model.watch.restartAlerts() }.buttonStyle(WideButton(filled: false)).disabled(!connected || model.watch.version < 2)
                }
            }
            if !connected { Notice(text: "These work once the watch is connected.").padding(.horizontal, 4) }
            if !model.problems.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Problems since Onyx started").font(.headline)
                        ForEach(model.problems.prefix(6)) { p in
                            HStack(alignment: .firstTextBaseline) {
                                Text(p.problemTitle)
                                Spacer()
                                Text(p.at.formatted(date: .omitted, time: .shortened)).monospacedDigit().foregroundStyle(Theme.quiet)
                            }
                            .font(.subheadline)
                        }
                    }
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: Binding(get: { model.log.isOn }, set: { on in
                        if on { model.log.turnOn(); Task { await model.sendLog() } } else { Task { await model.log.turnOff() } }
                    })) { Text("Online log").font(.headline) }
                    Text("Lets your family see from afar why the link fails. It holds times, counts and errors. Messages, names, numbers and health readings are never in it. Turning it off deletes it.").note()
                    if model.log.isOn {
                        Text(model.log.waiting == 0 ? model.log.lastSent.map { "Up to date, sent \($0.ago)." } ?? "Nothing sent yet." : "\(model.log.waiting) entries waiting.").note()
                    }
                    if let p = model.log.problem { Notice(text: p) }
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: $contactsOn) { Text("Call back by name").font(.headline) }
                    Text("Sends contact names and numbers to the watch, and nowhere else.").note()
                }
            }
            Button("Show pairing steps") { pairing = true }.buttonStyle(WideButton(filled: false)).padding(.top, 6)
            if model.watch.state != .notPaired {
                Button("Forget this watch", role: .destructive) { confirmForget = true }.frame(maxWidth: .infinity, minHeight: 44).foregroundStyle(Theme.bad)
            }
            Text("Onyx \(OnlineLog.version)\(model.watch.status.map { ", WatchLink \($0.app)" } ?? "")").note().padding(.horizontal, 4)
        }
        .tint(Theme.good)
        .sheet(isPresented: $pairing) { NavigationStack { ScrollView { PairingSteps().padding(16) }.background { Backdrop(light: Theme.good) }.navigationTitle("Pair the watch").toolbar { Button("Done") { pairing = false } } } }
        .onChange(of: contactsOn) { _, on in
            guard on != ContactsSender.isOn else { return }
            guard on else { return ContactsSender.turnOff() }
            Task { contactsOn = await ContactsSender.turnOn(); if contactsOn { model.watch.sendContacts() } }
        }
        .confirmationDialog("Forget this watch?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Forget watch", role: .destructive) { model.watch.forget() }
        } message: { Text("Also remove it in Settings > Bluetooth to stop alerts and calls.") }
    }
}

/// A large button with its state underneath.
struct Tile<Icon: View>: View {
    let title: String, text: String
    let filled: Bool
    @ViewBuilder let icon: Icon
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                icon.font(.title2.weight(.semibold)).frame(minHeight: 30, alignment: .topLeading)
                Spacer(minLength: 26)
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(filled ? Theme.ground.opacity(0.72) : Theme.quiet)
            }
            .multilineTextAlignment(.leading)
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .foregroundStyle(filled ? Theme.ground : .white)
            .background { if filled { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.bright).shadow(color: .black.opacity(0.30), radius: 16, y: 10) } else { Surface() } }
            .opacity(enabled ? 1 : 0.4)
        }
        .buttonStyle(PressStyle())
        .animation(Theme.spring, value: title)
    }
}

extension LogRecord {
    var problemTitle: String {
        switch code {
        case "silent": "Connected, but the watch didn't answer"
        case "setup": "Setting up the link failed"
        case "write": "A message to the watch failed"
        default: "A transfer was interrupted"
        }
    }
}
