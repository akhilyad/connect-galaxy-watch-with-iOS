import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var pairing = false
    @State private var contactsOn = ContactsSender.isOn
    @State private var confirmForget = false

    var body: some View {
        NavigationStack {
            List {
                Section { status }
                Section("From the watch") {
                    LabeledContent("Heart rate") {
                        if let h = model.heart { Text("\(Int(h.bpm.rounded())) bpm, \(h.date.formatted(.relative(presentation: .named)))") } else { Text("No reading yet") }
                    }
                    LabeledContent("Steps today", value: model.steps.formatted())
                }
                Section {
                    appleHealth
                    if let p = model.health.problem { Text(p).foregroundStyle(.red) }
                }
                Section {
                    Toggle("Call back by name", isOn: $contactsOn)
                } footer: { Text("Sends contact names and numbers to the watch, and nowhere else.") }
                Section {
                    Button("Pairing guide") { pairing = true }
                    if model.watch.state != .notPaired { Button("Forget this watch", role: .destructive) { confirmForget = true } }
                }
            }
            .navigationTitle("Galaxy Watch")
            .sheet(isPresented: $pairing) { PairingView() }
            .onAppear { if model.watch.state == .notPaired { pairing = true } }
            .onChange(of: contactsOn) { _, on in
                guard on != ContactsSender.isOn else { return }
                guard on else { return ContactsSender.turnOff() }
                Task {
                    contactsOn = await ContactsSender.turnOn()
                    if contactsOn { model.watch.sendContacts() }
                }
            }
            .confirmationDialog("Forget this watch?", isPresented: $confirmForget, titleVisibility: .visible) {
                Button("Forget", role: .destructive) { model.watch.forget() }
            } message: { Text("Also remove it in Settings > Bluetooth to stop notifications.") }
        }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(model.watch.state.title, systemImage: model.watch.state == .connected ? "checkmark.circle.fill" : "applewatch.slash")
                .font(.title2.bold())
                .foregroundStyle(model.watch.state == .connected ? Color.accentColor : .primary)
            if let help = model.watch.state.help { Text(help) }
            if let p = model.watch.problem { Text(p).foregroundStyle(.red) }
            HStack {
                if model.watch.isSyncing { ProgressView(); Text("Getting readings") }
                else if let d = model.watch.lastSynced { Text("Last updated \(d.formatted(.relative(presentation: .named)))") }
                Spacer()
                if model.watch.state == .connected && !model.watch.isSyncing { Button("Update now") { model.watch.sync() }.buttonStyle(.bordered) }
            }
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private var appleHealth: some View {
        switch model.health.status {
        case .on: Label("Saving to Apple Health", systemImage: "heart.fill")
        case .notAsked: Button("Save to Apple Health") { Task { await model.health.askAccess() } }
        case .off: Text("Apple Health is off. Turn it on in the Health app: your picture, Apps, WatchLink.")
        case .unavailable: Text("Apple Health is not available on this device.")
        }
    }
}

extension WatchConnection.State {
    var title: String {
        switch self {
        case .notPaired: "No watch yet"
        case .bluetoothOff: "Bluetooth is off"
        case .notAllowed: "Bluetooth is blocked"
        case .searching: "Looking for the watch"
        case .connecting: "Connecting"
        case .connected: "Watch connected"
        }
    }

    var help: String? {
        switch self {
        case .notPaired: "Open the pairing guide below."
        case .bluetoothOff: "Turn Bluetooth on in Settings."
        case .notAllowed: "Allow Bluetooth for WatchLink in Settings > Apps."
        case .searching: "Keep the watch close, with WatchLink open on it."
        case .connecting, .connected: nil
        }
    }
}

struct PairingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                step(1, "Open WatchLink on the watch", "Allow everything it asks for. It should say “Looking for iPhone”.")
                Section {
                    step(2, "Connect", "When iPhone asks to pair, tap Pair. Confirm on the watch if it asks too.")
                    if model.watch.state == .connected { Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
                    else if model.watch.state == .notPaired { Button("Find the watch") { model.watch.start() }.bold() }
                    else { LabeledContent(model.watch.state.title) { ProgressView() } }
                    if let p = model.watch.problem { Text(p).foregroundStyle(.red) }
                }
                Section {
                    step(3, "Turn on notifications", "In Settings > Bluetooth, tap the (i) next to the watch and turn on Share System Notifications.")
                    Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }
                }
                step(4, "Check calls", "On the same Bluetooth page, the watch must also be connected for calls. Then ask someone to ring this iPhone.")
            }
            .navigationTitle("Pair the watch")
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func step(_ n: Int, _ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(n). \(title)").font(.headline)
            Text(text).foregroundStyle(.secondary)
        }
    }
}
