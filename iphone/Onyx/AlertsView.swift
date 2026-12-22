import SwiftUI

struct AlertsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Screen(title: "Alerts") {
            if model.watch.version == 1 {
                Card(tint: Theme.warn) { Text("Install the newest WatchLink on the watch to use these settings.").note() }
            }
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: $model.rules.quietOn.animation(Theme.spring)) { Text("Quiet hours").font(.headline) }
                    if model.rules.quietOn {
                        HStack {
                            time("From", $model.rules.quietFrom)
                            Spacer()
                            time("To", $model.rules.quietTo)
                        }
                        .transition(.opacity.combined(with: .offset(y: -8)))
                    }
                    Text("Alerts still arrive, without a buzz. Calls always ring.").note()
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Apps on the watch").font(.headline)
                    if model.watch.apps.isEmpty { Text("Each app shows up here after its first alert.").note() }
                    ForEach(model.watch.apps) { app in
                        Toggle(app.name, isOn: Binding(
                            get: { !model.rules.muted.contains(app.id) },
                            set: { on in if on { model.rules.muted.remove(app.id) } else { model.rules.muted.insert(app.id) } }))
                        if app.id != model.watch.apps.last?.id { Divider().overlay(Theme.line) }
                    }
                }
            }
            if !model.history.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("What reached the watch").font(.headline)
                        ForEach(model.history.prefix(12)) { r in
                            HStack {
                                Text(r.kindTitle)
                                Spacer()
                                Text(r.outcomeTitle).foregroundStyle(r.outcome == "blocked" ? Theme.bad : Theme.quiet)
                                Text(r.at.formatted(date: .omitted, time: .shortened)).monospacedDigit().foregroundStyle(Theme.quiet)
                            }
                            .font(.subheadline)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .tint(Theme.good)
    }

    private func time(_ label: String, _ minutes: Binding<Int>) -> some View {
        DatePicker(label, selection: Binding(
            get: { Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(minutes.wrappedValue) * 60) },
            set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0) }),
            displayedComponents: .hourAndMinute).fixedSize()
    }
}

extension LogRecord {
    var kindTitle: String { switch kind { case "call": "Call"; case "missed": "Missed call"; case "message": "Message"; default: "App alert" } }
    var outcomeTitle: String {
        switch outcome { case "shown": "Shown"; case "phoneapp": "In Phone app"; case "quiet": "Silent"; case "muted": "Turned off"; case "blocked": "Hidden"; default: outcome ?? "" }
    }
}
