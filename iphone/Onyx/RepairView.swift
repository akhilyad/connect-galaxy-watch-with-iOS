import SwiftUI

struct RepairView: View {
    @Environment(AppModel.self) private var model
    @State private var contactsOn = ContactsSender.isOn
    @State private var confirmForget = false
    @State private var pairing = false
    private var connected: Bool { model.watch.state == .connected }

    var body: some View {
        Screen(title: "Repair") {
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Sync").font(.headline)
                        Spacer()
                        if model.watch.isSyncing { ProgressView() } else if let d = model.watch.lastSynced { Text(d.ago).foregroundStyle(Theme.quiet) }
                    }
                    Button(model.watch.isSyncing ? "Updating" : "Update now") { model.watch.sync() }.buttonStyle(WideButton()).disabled(!connected || model.watch.isSyncing)
                    Button(model.watch.isFinding ? "Stop the sound" : "Find the watch") { model.watch.find(!model.watch.isFinding) }.buttonStyle(WideButton(filled: false)).disabled(!connected || model.watch.version < 2)
                    Button("Reconnect alerts and music") { model.watch.restartAlerts() }.buttonStyle(WideButton(filled: false)).disabled(!connected || model.watch.version < 2)
                }
            }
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
                    if let p = model.log.problem { Text(p).font(.subheadline).foregroundStyle(Theme.warn) }
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: $contactsOn) { Text("Call back by name").font(.headline) }
                    Text("Sends contact names and numbers to the watch, and nowhere else.").note()
                }
            }
            Card {
                VStack(spacing: 12) {
                    Button("Pairing steps") { pairing = true }.buttonStyle(WideButton(filled: false))
                    if model.watch.state != .notPaired {
                        Button("Forget this watch", role: .destructive) { confirmForget = true }.frame(minHeight: 44).foregroundStyle(Theme.bad)
                    }
                }
            }
            Text("Onyx \(OnlineLog.version)\(model.watch.status.map { ", WatchLink \($0.app)" } ?? "")").note().padding(.horizontal, 4)
        }
        .tint(Theme.good)
        .sheet(isPresented: $pairing) { NavigationStack { ScrollView { PairingSteps().padding(22) }.background(Theme.ground).navigationTitle("Pair the watch").toolbar { Button("Done") { pairing = false } } } }
        .onChange(of: contactsOn) { _, on in
            guard on != ContactsSender.isOn else { return }
            guard on else { return ContactsSender.turnOff() }
            Task { contactsOn = await ContactsSender.turnOn(); if contactsOn { model.watch.sendContacts() } }
        }
        .confirmationDialog("Forget this watch?", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("Forget", role: .destructive) { model.watch.forget() }
        } message: { Text("Also remove it in Settings > Bluetooth to stop alerts and calls.") }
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
