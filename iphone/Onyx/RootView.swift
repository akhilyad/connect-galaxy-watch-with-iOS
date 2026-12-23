import SwiftUI

/// The three pages of the lower dock.
enum Page: String, CaseIterable, Hashable {
    case faces, watch, settings
    var title: String { switch self { case .faces: "Watch faces"; case .watch: "Watch"; case .settings: "Settings" } }
    var icon: String { switch self { case .faces: "clock"; case .watch: "applewatch"; case .settings: "list.bullet" } }
}

/// Everything that opens on top of them.
enum Route: String, Hashable {
    case notifications, quick, tiles, apps, link, health, log, pairing
    static let shortcuts: [Route] = [.notifications, .quick, .tiles, .apps]
    var title: String {
        switch self {
        case .notifications: "Notifications"; case .quick: "Quick panel"; case .tiles: "Tiles"; case .apps: "Apps screen"
        case .link: "Link"; case .health: "Health"; case .log: "Online log"; case .pairing: "Pair the watch"
        }
    }
    var icon: String {
        switch self {
        case .notifications: "bell"; case .quick: "switch.2"; case .tiles: "square.stack"; case .apps: "circle.grid.3x3"
        case .link: "link"; case .health: "heart"; case .log: "icloud"; case .pairing: "plus"
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var page = Page.watch
    @State private var path: [Route] = []

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            if model.onboarded { main.transition(still ? .opacity : .opacity.combined(with: .scale(scale: 1.03))) }
            else { OnboardingView().transition(.opacity) }
        }
        .foregroundStyle(Theme.ink)
        .animation(Theme.spring, value: model.onboarded)
        #if DEBUG
        .onAppear {
            guard let s = Demo.screen else { return }
            if let p = Page(rawValue: s) { page = p } else if let r = Route(rawValue: s) { path = [r] }
        }
        #endif
    }

    private var main: some View {
        NavigationStack(path: $path) {
            ZStack {
                switch page {
                case .faces: FacesPage()
                case .watch: WatchPage(open: { path.append($0) })
                case .settings: SettingsPage(open: { path.append($0) })
                }
            }
            .transition(.opacity)
            .safeAreaInset(edge: .bottom, spacing: 0) { docks }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { r in
                switch r {
                case .notifications: NotificationsPage()
                case .quick: QuickPanelPage()
                case .tiles: TilesPage()
                case .apps: AppsPage()
                case .link: LinkPage()
                case .health: HealthView()
                case .log: LogPage()
                case .pairing: Screen(title: Route.pairing.title) { PairingSteps() }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: page)
    }

    private var docks: some View {
        VStack(spacing: 12) {
            if page == .watch {
                ShortcutDock { path.append($0) }
                    .transition(still ? .opacity : .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.94)))
            }
            PageDock(page: $page)
        }
        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 6)
        .frame(maxWidth: 480).frame(maxWidth: .infinity)
        .background {
            // Lists fade out before they pass behind the docks.
            LinearGradient(colors: [Theme.ground.opacity(0), Theme.ground.opacity(0.92)], startPoint: .top, endPoint: .center).ignoresSafeArea().allowsHitTesting(false)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .animation(Theme.spring, value: page)
    }
}

/// The upper dock: the four things people change most.
struct ShortcutDock: View {
    let open: (Route) -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Route.shortcuts, id: \.self) { r in
                Button { open(r) } label: {
                    VStack(spacing: 7) {
                        Image(systemName: r.icon).font(.system(size: 22, weight: .regular)).frame(height: 28)
                        Text(r.title).font(.caption).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 72)
                }
                .buttonStyle(PressStyle())
                .accessibilityShowsLargeContentViewer { Label(r.title, systemImage: r.icon) }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 8)
        .floating(30)
    }
}

/// The lower dock: which page is shown.
struct PageDock: View {
    @Binding var page: Page
    @Namespace private var space
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Page.allCases, id: \.self) { p in
                Button { page = p } label: {
                    Image(systemName: p.icon).font(.system(size: 21, weight: page == p ? .semibold : .regular))
                        .foregroundStyle(page == p ? Theme.ink : Theme.quiet)
                        .frame(width: 76, height: 48)
                        .background { if page == p { Capsule().fill(Theme.pill).matchedGeometryEffect(id: "chosen", in: space) } }
                        .contentShape(.capsule)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(p.title)
                .accessibilityAddTraits(page == p ? .isSelected : [])
                .accessibilityShowsLargeContentViewer { Label(p.title, systemImage: p.icon) }
            }
        }
        .padding(6)
        .floating(30)
        .accessibilityElement(children: .contain)
    }
}
