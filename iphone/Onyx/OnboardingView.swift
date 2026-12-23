import SwiftUI

struct OnboardingView: View {
    private enum Step: Int, CaseIterable { case hello, pair, health, log }
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var step = Step.hello
    private static let example = Channel.Kind.allCases.map { Channel(kind: $0, level: .good, summary: "", detail: "") }
    @State private var shareLog = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if step != .hello {
                    Button { step = Step(rawValue: step.rawValue - 1) ?? .hello } label: { Image(systemName: "chevron.left").font(.headline).frame(width: 44, height: 44, alignment: .leading).contentShape(.rect) }
                        .accessibilityLabel("Back").transition(.opacity)
                }
                ForEach(Step.allCases, id: \.self) { s in
                    Capsule().fill(s.rawValue <= step.rawValue ? Color.white : Theme.line).frame(height: 4)
                }
            }
            .frame(height: 44)
            .accessibilityElement(children: .contain).accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
            ScrollView {
                page.id(step).padding(.top, 26).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading)
                    .transition(still ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
            }
            .scrollBounceBehavior(.basedOnSize)
            buttons.padding(.bottom, 14)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 560).frame(maxWidth: .infinity)
        .background { Backdrop(light: Theme.good, center: step == .hello ? UnitPoint(x: 0.5, y: 0.31) : .topTrailing) }
        .animation(Theme.spring, value: step)
        .animation(Theme.spring, value: model.watch.state)
        .sensoryFeedback(.success, trigger: model.watch.state) { _, now in now == .connected }
        #if DEBUG
        .onAppear { if Demo.screen == "pair" { step = .pair } }
        #endif
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .hello:
            VStack(alignment: .leading, spacing: 18) {
                VStack(spacing: 84) {
                    WatchFace(size: 184).padding(.top, 50)
                    HStack(spacing: 0) {
                        ForEach(Self.example) { c in
                            VStack(spacing: 8) { ChannelNode(kind: c.kind, level: .good, size: 48); Text(c.kind.title).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7) }.frame(maxWidth: .infinity)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .strands(Self.example, fan: true)
                .padding(.bottom, 22)
                .accessibilityHidden(true)
                title("Your Galaxy Watch, with this iPhone")
                Text("Calls, messages and music go straight to the watch. Onyx shows whether they arrive, and helps when they don't.").note()
            }
        case .pair:
            VStack(alignment: .leading, spacing: 22) { title("Pair the watch"); PairingSteps(hasButton: false) }
        case .health:
            VStack(alignment: .leading, spacing: 18) {
                title("Keep heart rate and steps")
                Text("The watch measures them. Onyx can save them to Apple Health on this iPhone.").note()
                if model.health.status == .on { Label("Saving to Apple Health", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good) }
                if let p = model.health.problem { Notice(text: p, level: .bad) }
            }
        case .log:
            VStack(alignment: .leading, spacing: 18) {
                title("Let family help from afar")
                Text("Onyx can keep a small online log of when the link works and what goes wrong.").note()
                Card { Toggle(isOn: $shareLog) { Text("Share the log").font(.headline) }.tint(Theme.good) }
                Text("It holds times, counts and errors. Messages, names, numbers and health readings are never in it. You can turn it off and delete it under Repair.").note()
            }
        }
    }

    private func title(_ s: String) -> some View { Text(s).heading(34).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader) }

    /// The bright button is always the step itself. Skipping it is the quiet one.
    @ViewBuilder private var buttons: some View {
        VStack(spacing: 10) {
            switch step {
            case .hello: Button("Set up the watch", action: next).buttonStyle(WideButton())
            case .pair where model.watch.state == .connected: Button("Continue", action: next).buttonStyle(WideButton())
            case .pair:
                if model.watch.state == .notPaired { Button("Find the watch") { model.watch.start() }.buttonStyle(WideButton()) }
                Button("Skip for now", action: next).buttonStyle(WideButton(filled: false))
            case .health where model.health.status == .notAsked:
                Button("Save to Apple Health") { Task { await model.health.askAccess() } }.buttonStyle(WideButton())
                Button("Not now", action: next).buttonStyle(WideButton(filled: false))
            case .health: Button("Continue", action: next).buttonStyle(WideButton())
            case .log: Button("Finish", action: next).buttonStyle(WideButton())
            }
        }
    }

    private func next() {
        if let n = Step(rawValue: step.rawValue + 1) { step = n; return }
        if shareLog { model.log.turnOn() }
        model.onboarded = true
    }
}

struct PairingSteps: View {
    var hasButton = true
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Card { VStack(alignment: .leading, spacing: 18) {
            row(1, "On the watch, open WatchLink and tap Pair iPhone", "Turn off Bluetooth on any other phone this watch was used with. If it says iPhone connected, go to step 3.")
            Divide().padding(.leading, 44)
            row(2, "On this iPhone, open Settings > Bluetooth and tap the watch", "Tap Pair, then allow notifications when asked.")
            Divide().padding(.leading, 44)
            row(3, "Let Onyx find it", "Keep the watch next to this iPhone.")
            } }
            Group {
                switch model.watch.state {
                case .connected: Label("Watch found", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Theme.good)
                case .notPaired: if hasButton { Button("Find the watch") { model.watch.start() }.buttonStyle(WideButton()) }
                case .bluetoothOff: Notice(text: "Turn Bluetooth on first.")
                case .notAllowed: Notice(text: "Allow Bluetooth for Onyx in Settings > Privacy & Security > Bluetooth.")
                case .searching, .connecting: HStack(spacing: 12) { ProgressView(); Text(model.watch.state == .searching ? "Looking for the watch" : "Connecting") }
                }
                if let p = model.watch.problem { Notice(text: p) }
            }
            .padding(.horizontal, 4)
        }
    }

    private func row(_ n: Int, _ title: String, _ text: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text("\(n)").display(36).foregroundStyle(Theme.good).frame(minWidth: 28, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
                if let text { Text(text).note() }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
