import PhotosUI
import SwiftUI

/// Onyx's own faces with their colours and photo, then the faces that were already on the watch.
struct FacesPage: View {
    @Environment(AppModel.self) private var model
    @State private var colour = FaceColour.mint
    @State private var picking = false
    @State private var picked: PhotosPickerItem?
    @State private var preparing = false
    @State private var unreadable = false
    private var watch: WatchConnection { model.watch }
    private var choice: FaceChoice? { watch.value("face").flatMap(FaceChoice.init(number:)) }
    /// A watch app that is too old, or a watch that takes no faces from apps.
    private var ready: Bool { (watch.version == 0 || watch.version >= 4) && watch.status?.controls["face"]?.allowed != false }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageTitle("Watch faces").padding(.horizontal, 8).padding(.top, 20)
                LinkNote(needs: 4)
                faces
                if let m = message { Notice(text: m.0, level: m.1).padding(.horizontal, 20).transition(.opacity) }
                photo
                if let c = watch.catalog.current { Rows(title: "On the watch now") { Row(icon: "clock.fill", color: Badge.green, title: c.name) } }
                Steps(title: "Use one of the watch's other faces", steps: ["Touch and hold the watch face.", "Swipe left or right to the one you want.", "Tap it to use it, or tap Customize to change its colours."])
                CatalogList(title: "Installed on the watch", items: watch.catalog.faces, search: "")
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
            .frame(maxWidth: 560).frame(maxWidth: .infinity)
        }
        .background(Theme.ground.ignoresSafeArea())
        .refreshable { await watch.refresh() }
        .photosPicker(isPresented: $picking, selection: $picked, matching: .images)
        .onChange(of: picked) { _, item in if let item { use(item) } }
        .onChange(of: choice, initial: true) { _, c in if let c { colour = c.colour } }
        .animation(Theme.spring, value: choice)
        .animation(Theme.spring, value: colour)
        .animation(Theme.spring, value: watch.status?.faceState)
        .sensoryFeedback(.selection, trigger: choice)
    }

    private var faces: some View {
        Card(padding: 16) {
            VStack(spacing: 20) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), spacing: 12, alignment: .top)], spacing: 18) {
                    ForEach(OnyxFace.allCases) { f in
                        Button { choose(f) } label: { tile(f) }
                            .buttonStyle(PressStyle())
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(f.title) face")
                            .accessibilityValue(choice?.face == f ? caption : "")
                            .accessibilityAddTraits(choice?.face == f ? [.isButton, .isSelected] : .isButton)
                    }
                }
                HStack(spacing: 0) {
                    ForEach(FaceColour.allCases) { c in
                        Button { pick(c) } label: {
                            Circle().fill(c.color).frame(width: 32, height: 32)
                                .overlay { Circle().strokeBorder(.black.opacity(0.12), lineWidth: 1) }
                                .padding(4)
                                .overlay { if colour == c { Circle().strokeBorder(Theme.ink, lineWidth: 2) } }
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel(c.name.capitalized)
                        .accessibilityAddTraits(colour == c ? .isSelected : [])
                    }
                }
            }
        }
        .disabled(!ready)
        .opacity(ready ? 1 : 0.5)
    }

    private func tile(_ f: OnyxFace) -> some View {
        VStack(spacing: 8) {
            Image(FaceChoice(f, colour).picture).resizable().scaledToFit().clipShape(.circle)
                .padding(5)
                .overlay { if choice?.face == f { Circle().strokeBorder(Theme.ink, lineWidth: 2.5) } }
                .frame(maxWidth: 170)
            Text(f.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
            Text(choice?.face == f ? caption : " ").font(.footnote).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity)
    }

    private var caption: String {
        if watch.changes.changes["face"] != nil { return watch.state == .connected ? "Putting it on the watch" : "Waiting for the watch" }
        return watch.status?.faceState == .showing ? "On the watch now" : "Saved on the watch"
    }

    /// What the wearer has to do, or what went wrong.
    private var message: (String, Level)? {
        if let p = watch.failures["face"], p != .done { return ("The watch didn't take the face. Try again.", .bad) }
        if watch.status?.controls["face"]?.allowed == false { return ("This watch doesn't take faces from Onyx.", .unknown) }
        guard watch.changes.changes["face"] == nil, choice != nil else { return nil }
        switch watch.status?.faceState {
        case .asking: return ("On the watch, tap the notification “New watch face”, then tap Allow. This is needed once.", .warn)
        case .installed: return ("On the watch, touch and hold the face, swipe to the Onyx face and tap it. After that it changes from here.", .warn)
        default: return nil
        }
    }

    private var photo: some View {
        Rows(title: "Photo for the Photo face", note: "It goes straight to the watch over Bluetooth and is never uploaded.") {
            Button { picking = true } label: {
                HStack(spacing: 16) {
                    if let p = watch.photo, let image = UIImage(data: p) { Image(uiImage: image).resizable().scaledToFill().frame(width: 52, height: 52).clipShape(.circle).accessibilityHidden(true) }
                    else { RoundIcon(icon: "photo.fill", color: Badge.blue) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(watch.hasPhoto ? "Change the photo" : "Choose a photo").foregroundStyle(Theme.ink)
                        if let s = photoState { Text(s.0).font(.subheadline).foregroundStyle(s.1).monospacedDigit().contentTransition(.opacity) }
                    }
                    Spacer(minLength: 8)
                    if preparing || watch.photoProgress != nil { ProgressView() }
                }
                .multilineTextAlignment(.leading).padding(.horizontal, 20).padding(.vertical, 12).frame(minHeight: 64).contentShape(.rect)
            }
            .buttonStyle(PressStyle()).disabled(preparing || !ready)
            if watch.hasPhoto {
                Button { watch.setPhoto(Data()) } label: { Row(title: "Remove the photo", detail: "From this app and from the watch") }.buttonStyle(PressStyle()).disabled(!ready)
            }
        }
    }

    private var photoState: (String, Color)? {
        if unreadable { return ("That photo can't be read. Choose another.", Theme.bad) }
        if preparing { return ("Making it fit", Theme.quiet) }
        if let p = watch.photoProgress { return ("Sending, \(Int(p * 100))%", Theme.quiet) }
        guard watch.hasPhoto else { return nil }
        if watch.photoInStep { return ("On the watch", Theme.quiet) }
        if watch.state != .connected { return ("Waiting for the watch", Theme.quiet) }
        return watch.photoFailed ? ("It didn't arrive. Pull down to try again.", Theme.bad) : ("Waiting to be sent", Theme.quiet)
    }

    private func choose(_ f: OnyxFace) {
        // The photo comes first, or the face would be empty.
        if f == .photo, !watch.hasPhoto { picking = true; return }
        watch.set("face", FaceChoice(f, colour).number)
    }

    private func pick(_ c: FaceColour) {
        colour = c
        if let now = choice, now.colour != c { watch.set("face", FaceChoice(now.face, c).number) }
    }

    private func use(_ item: PhotosPickerItem) {
        let first = !watch.hasPhoto
        picked = nil; preparing = true; unreadable = false
        Task {
            let raw = try? await item.loadTransferable(type: Data.self)
            let small = await Task.detached(priority: .userInitiated) { raw.flatMap(WatchPhoto.prepare) }.value
            preparing = false
            guard let small else { unreadable = true; return }
            watch.setPhoto(small)
            if first { watch.set("face", FaceChoice(.photo, colour).number) }
        }
    }
}

/// Onyx's own tile, with the lines chosen here, then the steps for adding and moving tiles.
struct TilesPage: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    private var watch: WatchConnection { model.watch }
    private var number: Int { watch.value("tile") ?? TileLine.first }
    private var ready: Bool { watch.version == 0 || watch.version >= 4 }

    var body: some View {
        Screen(title: Route.tiles.title) {
            LinkNote(needs: 4)
            if search.isEmpty {
                Card {
                    VStack(spacing: 14) {
                        TilePreview(lines: TileLine.chosen(number), status: watch.status, heart: model.heart.map { Int($0.bpm.rounded()) }, steps: model.steps)
                        Text(state).font(.footnote).foregroundStyle(watch.failures["tile"] == nil ? Theme.quiet : Theme.bad).contentTransition(.opacity)
                    }
                    .frame(maxWidth: .infinity)
                }
                Rows(title: "On the Onyx tile", note: "Up to three lines, so they stay easy to read.") {
                    ForEach(TileLine.allCases) { l in
                        let on = number & l.bit != 0
                        let count = TileLine.allCases.filter { number & $0.bit != 0 }.count
                        Toggle(isOn: Binding(get: { on }, set: { watch.set("tile", $0 ? number | l.bit : number & ~l.bit) })) {
                            HStack(spacing: 16) { RoundIcon(icon: l.icon, color: l.badge); Text(l.title) }
                        }
                        .tint(Theme.good)
                        .disabled(!ready || (on ? count == 1 : count >= TileLine.most))
                        .padding(.horizontal, 20).padding(.vertical, 12).frame(minHeight: 64)
                    }
                }
                Steps(title: watch.status?.tileAdded == true ? "Move or remove tiles on the watch" : "Add the Onyx tile on the watch",
                      steps: ["On the watch, swipe left past the last tile and tap Add tiles.", "Choose Onyx, or any other tile.", "To move or remove one, touch and hold it."])
            }
            CatalogList(title: "Tiles you can add", items: watch.catalog.tiles, search: search)
        }
        .searchable(text: $search, prompt: "Search tiles")
        .refreshable { await watch.refresh() }
        .animation(Theme.spring, value: number)
    }

    private var state: String {
        if watch.changes.changes["tile"] != nil { return watch.state == .connected ? "Sending" : "Waiting for the watch" }
        if watch.failures["tile"] != nil { return "Not changed, try again" }
        return watch.status?.tileAdded == true ? "On the watch" : "Not added on the watch yet"
    }
}

/// The tile as the watch draws it.
private struct TilePreview: View {
    let lines: [TileLine], status: WatchStatus?, heart: Int?, steps: Int
    var body: some View {
        VStack(spacing: 7) {
            ForEach(lines) { l in
                VStack(spacing: 0) {
                    Text(value(l)).font(.system(size: l == .music || l == .link ? 18 : 25, weight: .medium)).monospacedDigit().foregroundStyle(.white)
                    Text(l.caption).font(.system(size: 12)).foregroundStyle(l.color)
                }
                .transition(.opacity)
            }
        }
        .frame(width: 190, height: 190).background(.black, in: .circle)
        .overlay { Circle().strokeBorder(Color(white: 0.3), lineWidth: 5) }
        .accessibilityElement(children: .combine).accessibilityLabel("Preview of the tile")
    }

    private func value(_ l: TileLine) -> String {
        switch l {
        case .steps: steps > 0 ? steps.formatted() : "–"
        case .heart: heart.map(String.init) ?? "–"
        case .battery: status.map { "\($0.battery)%" } ?? "–"
        case .music: "Song title"
        case .link: "Linked"
        }
    }
}
