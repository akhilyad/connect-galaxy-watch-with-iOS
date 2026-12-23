import SwiftUI

/// Sound, screen and Do Not Disturb on the watch. Every row shows what the watch reported, or that a change is still on its way.
struct QuickPanelPage: View {
    @Environment(AppModel.self) private var model
    private var watch: WatchConnection { model.watch }

    private struct Setting { let key: String, title: String, icon: String, color: Color; var slider = false }
    private static let sound = [Setting(key: "media", title: "Media volume", icon: "music.note", color: Badge.violet, slider: true),
                                Setting(key: "ring", title: "Ringtone volume", icon: "phone.fill", color: Badge.green, slider: true),
                                Setting(key: "alert", title: "Notification volume", icon: "bell.fill", color: Badge.orange, slider: true)]
    private static let display = [Setting(key: "dnd", title: "Do Not Disturb", icon: "moon.fill", color: Badge.violet),
                                  Setting(key: "bright", title: "Brightness", icon: "sun.max.fill", color: Badge.orange, slider: true),
                                  Setting(key: "always", title: "Always-on display", icon: "clock.fill", color: Badge.teal),
                                  Setting(key: "tilt", title: "Raise wrist to wake", icon: "hand.raised.fill", color: Badge.blue),
                                  Setting(key: "touch", title: "Touch screen to wake", icon: "hand.tap.fill", color: Badge.blue)]

    var body: some View {
        Screen(title: Route.quick.title) {
            LinkNote(needs: 3)
            settings
            Rows {
                Button { watch.find(!watch.isFinding) } label: {
                    Row(icon: "speaker.wave.3.fill", color: Badge.blue, title: watch.isFinding ? "Stop the sound" : "Find my watch", detail: watch.isFinding ? "Ringing now" : "Makes it ring and buzz for 20 seconds")
                }
                .buttonStyle(PressStyle()).disabled(watch.state != .connected)
            }
            Steps(title: "Change the buttons in the watch's quick panel", steps: ["On the watch, swipe down from the top.", "Swipe left until you see the plus sign, then tap it.", "Tap plus or minus to add or remove a button."])
        }
        .animation(Theme.spring, value: watch.status?.controls)
        .animation(Theme.spring, value: watch.changes)
        .refreshable { await watch.refresh() }
    }

    @ViewBuilder private var settings: some View {
        let c: [String: WatchControl] = watch.status?.controls ?? [:]
        let sound: [Setting] = Self.sound.filter { c[$0.key] != nil }
        let open: [Setting] = Self.display.filter { c[$0.key]?.allowed == true }
        let shut: [Setting] = Self.display.filter { c[$0.key]?.allowed == false }
        if !sound.isEmpty { Rows(title: "Sound") { ForEach(sound, id: \.key) { s in row(s, c[s.key]!) } } }
        if !open.isEmpty { Rows(title: "Screen and quiet") { ForEach(open, id: \.key) { s in row(s, c[s.key]!) } } }
        if !shut.isEmpty {
            Rows(title: "Only on the watch for now", note: "WatchLink isn't allowed to change these yet. Change them in the watch's own quick panel or settings.") {
                ForEach(shut, id: \.key) { s in Row(icon: s.icon, color: Badge.grey, title: s.title, detail: reading(s, c[s.key]!)) }
            }
        }
    }

    private func reading(_ s: Setting, _ c: WatchControl) -> String? {
        guard let v = c.value else { return nil }
        if s.slider { return "\((v - c.min) * 100 / (c.max - c.min))%" }
        return v == 1 ? "On" : "Off"
    }

    @ViewBuilder private func row(_ s: Setting, _ c: WatchControl) -> some View {
        let note = note(s.key)
        if s.slider {
            HStack(spacing: 16) {
                RoundIcon(icon: s.icon, color: s.color)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) { Text(s.title); Spacer(); if let note { Text(note.0).font(.footnote).foregroundStyle(note.1) } }
                    ConfirmedSlider(value: watch.value(s.key) ?? c.min, range: c.min...c.max, label: s.title) { watch.set(s.key, $0) }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        } else {
            Toggle(isOn: Binding(get: { watch.value(s.key) == 1 }, set: { watch.set(s.key, $0 ? 1 : 0) })) {
                HStack(spacing: 16) {
                    RoundIcon(icon: s.icon, color: s.color)
                    VStack(alignment: .leading, spacing: 2) { Text(s.title); if let note { Text(note.0).font(.footnote).foregroundStyle(note.1) } }
                }
            }
            .tint(Theme.good)
            .padding(.horizontal, 20).padding(.vertical, 12).frame(minHeight: 64)
        }
    }

    private func note(_ key: String) -> (String, Color)? {
        if watch.changes.changes[key] != nil { return (watch.state == .connected ? "Sending" : "Waiting for the watch", Theme.quiet) }
        switch watch.failures[key] {
        case .none, .done: return nil
        case .notAllowed: return ("The watch refused", Theme.bad)
        case .different: return ("The watch kept its own", Theme.bad)
        case .unknown, .silent: return ("Not changed, try again", Theme.bad)
        }
    }
}

/// Follows the finger at once and tells the watch when it is let go, so a drag is one change.
private struct ConfirmedSlider: View {
    let value: Int, range: ClosedRange<Int>, label: String
    let done: (Int) -> Void
    @State private var at: Double?
    private var now: Double { at ?? Double(value) }
    private var percent: Int { (Int(now) - range.lowerBound) * 100 / (range.upperBound - range.lowerBound) }

    var body: some View {
        let position = Binding<Double>(get: { now }, set: { at = $0 })
        let bounds: ClosedRange<Double> = Double(range.lowerBound)...Double(range.upperBound)
        Slider(value: position, in: bounds, step: 1, label: { Text(label) }, onEditingChanged: letGo)
        .tint(Theme.ink)
        .accessibilityValue("\(percent) percent")
    }
}

private extension ConfirmedSlider {
    func letGo(_ dragging: Bool) {
        guard !dragging, let a = at else { return }
        if Int(a) != value { done(Int(a)) }
        at = nil
    }
}

/// Says why a page can't be fully used right now, or nothing.
struct LinkNote: View {
    var needs = 2
    @Environment(AppModel.self) private var model
    var body: some View {
        let w = model.watch
        if w.state == .connected, w.version > 0, w.version < needs { Notice(text: "Install the newest WatchLink on the watch to use this page.").padding(.horizontal, 20) }
        else if w.state != .connected {
            Text(w.status == nil ? "The watch isn't connected yet." : "The watch isn't connected. This is how it was \(w.status!.received.ago). Changes are sent when it is back.").note().padding(.horizontal, 20)
        }
    }
}

struct TilesPage: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    var body: some View {
        Screen(title: Route.tiles.title) {
            LinkNote(needs: 3)
            Steps(title: "Choose tiles on the watch", steps: ["On the watch, swipe left past the last tile and tap Add tiles.", "To move one, touch and hold it, then drag it.", "To remove one, touch and hold it, then tap the minus sign."])
            CatalogList(title: "Tiles you can add", items: model.watch.catalog.tiles, search: search)
        }
        .searchable(text: $search, prompt: "Search tiles")
        .refreshable { await model.watch.refresh() }
    }
}

struct AppsPage: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    var body: some View {
        Screen(title: Route.apps.title) {
            LinkNote(needs: 3)
            CatalogList(title: "Tap an app to open it on the watch", items: model.watch.catalog.apps, search: search, busy: model.watch.opening) { model.watch.open($0) }
                .disabled(model.watch.state != .connected || model.watch.opening != nil)
            Text("The order of the apps can only be changed with Samsung's own phone app.").note().padding(.horizontal, 20)
        }
        .searchable(text: $search, prompt: "Search apps")
        .refreshable { await model.watch.refresh() }
        .safeAreaInset(edge: .bottom) { if let o = model.watch.opened { result(o).transition(.move(edge: .bottom).combined(with: .opacity)) } }
        .animation(Theme.spring, value: model.watch.opened)
        .sensoryFeedback(.success, trigger: model.watch.opened) { _, now in if case .failed = now { false } else { now != nil } }
    }

    private func result(_ o: WatchConnection.Opened) -> some View {
        let text = switch o {
        case .shown(let n): "\(n) is open on the watch"
        case .asked(let n): "On the watch, tap the notification to open \(n)"
        case .failed(let n): "\(n) didn't open. Try again."
        }
        return Text(text).font(.subheadline.weight(.medium)).multilineTextAlignment(.center).padding(.horizontal, 22).padding(.vertical, 14).floating(24).padding(.horizontal, 20).padding(.bottom, 8)
    }
}

struct FacesPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageTitle("Watch faces").padding(.horizontal, 8).padding(.top, 20)
                if let c = model.watch.catalog.current { Rows(title: "On the watch now") { Row(icon: "clock.fill", color: Badge.green, title: c.name) } }
                Steps(title: "Change the face on the watch", steps: ["Touch and hold the watch face.", "Swipe left or right to the one you want.", "Tap it to use it, or tap Customize to change its colours."])
                CatalogList(title: "Installed on the watch", items: model.watch.catalog.faces, search: "")
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background(Theme.ground.ignoresSafeArea())
        .refreshable { await model.watch.refresh() }
    }
}

/// Names from the watch, with a coloured letter to find them by.
struct CatalogList: View {
    let title: String
    let items: [WatchCatalog.Item]
    let search: String
    var busy: WatchCatalog.Item?
    var tap: ((WatchCatalog.Item) -> Void)?
    private var found: [WatchCatalog.Item] { search.isEmpty ? items : items.filter { $0.name.localizedCaseInsensitiveContains(search) } }

    var body: some View {
        if items.isEmpty { Text("The list appears here after the first update from the watch.").note().padding(.horizontal, 20) }
        else if found.isEmpty { Text("Nothing on the watch is called “\(search)”.").note().padding(.horizontal, 20) }
        else {
            Rows(title: title) {
                ForEach(found) { i in
                    if let tap { Button { tap(i) } label: { row(i) }.buttonStyle(PressStyle()) } else { row(i) }
                }
            }
        }
    }

    private func row(_ i: WatchCatalog.Item) -> some View {
        HStack(spacing: 16) {
            Text(i.name.prefix(1).uppercased()).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).frame(width: 36, height: 36).background(Badge.color(for: i.name), in: .circle).accessibilityHidden(true)
            Text(i.name).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if busy == i { ProgressView() }
        }
        .padding(.horizontal, 20).padding(.vertical, 10).frame(minHeight: 56).contentShape(.rect)
    }
}
