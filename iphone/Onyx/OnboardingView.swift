import SwiftUI

struct OnboardingView: View {
    private enum Step: Int, CaseIterable { case hello, pair, health, log }
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var step = Step.hello
    @State private var shareLog = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { s in
                    Capsule().fill(s.rawValue <= step.rawValue ? Color.white : Theme.line).frame(height: 4)
                }
            }
            .padding(.top, 12)
            .accessibilityElement().accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
            ScrollView {
                page.id(step).padding(.top, 34).frame(maxWidth: .infinity, alignment: .leading)
                    .transition(still ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
            }
            .scrollBounceBehavior(.basedOnSize)
            buttons.padding(.bottom, 14)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 560)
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
                LinkLines(channels: Channel.Kind.allCases.map { Channel(kind: $0, level: .good, summary: "", detail: "") }).accessibilityHidden(true)
                title("Your Galaxy Watch, with this iPhone")
                Text("Calls, messages and music go straight to the watch. Onyx shows whether they arrive, and helps when they don't.").note()
            }
        case .pair:
            VStack(alignment: .leading, spacing: 22) { title("Pair the watch"); PairingSteps() }
        case .health:
            VStack(alignment: .leading, spacing: 18) {
                title("Keep heart rate and steps")
                Text("The watch measures them. Onyx can save them to Apple Health on this iPhone.").note()
                if model.health.status == .on { Label("Saving to Apple Health", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good) }
                else if model.health.status == .notAsked { Button("Save to Apple Health") { Task { await model.health.askAccess() } }.buttonStyle(WideButton(filled: false)) }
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

    private func title(_ s: String) -> some View { Text(s).font(.system(.largeTitle, weight: .semibold).width(.condensed)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader) }

    private var buttons: some View {
        VStack(spacing: 4) {
            Button(step == .log ? "Finish" : step == .pair && model.watch.state != .connected ? "Skip for now" : "Continue") {
                guard let next = Step(rawValue: step.rawValue + 1) else {
                    if shareLog { model.log.turnOn() }
                    model.onboarded = true
                    return
                }
                step = next
            }
            .buttonStyle(WideButton(filled: !(step == .pair && model.watch.state != .connected)))
            if step != .hello { Button("Back") { step = Step(rawValue: step.rawValue - 1) ?? .hello }.frame(minHeight: 44).foregroundStyle(Theme.quiet) }
        }
    }
}

struct PairingSteps: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            row(1, "On the watch, open WatchLink and tap Pair iPhone", "Turn off Bluetooth on any other phone this watch was used with. If it says iPhone connected, go to step 3.")
            row(2, "On this iPhone, open Settings > Bluetooth and tap the watch", "Tap Pair, then allow notifications when asked.")
            row(3, "Let Onyx find it", nil)
            Group {
                switch model.watch.state {
                case .connected: Label("Watch found", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Theme.good)
                case .notPaired: Button("Find the watch") { model.watch.start() }.buttonStyle(WideButton())
                case .bluetoothOff: Text("Turn Bluetooth on first.").foregroundStyle(Theme.warn)
                case .notAllowed: Text("Allow Bluetooth for Onyx in Settings > Privacy & Security > Bluetooth.").foregroundStyle(Theme.warn)
                case .searching, .connecting: HStack(spacing: 12) { ProgressView(); Text(model.watch.state == .searching ? "Looking for the watch" : "Connecting") }
                }
                if let p = model.watch.problem { Text(p).font(.subheadline).foregroundStyle(Theme.warn) }
            }
            .padding(.leading, 44)
        }
    }

    private func row(_ n: Int, _ title: String, _ text: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text("\(n)").font(.headline2).foregroundStyle(Theme.accent).frame(width: 28, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
                if let text { Text(text).note() }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
