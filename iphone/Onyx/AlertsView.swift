import SwiftUI

struct NotificationsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Screen(title: Route.notifications.title) {
            LinkNote()
            if model.watch.state == .connected, model.watch.rulesInStep == false { Text("Sending your choices to the watch.").note().padding(.horizontal, 20) }
            Card { VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(model.alertsToday.count)").display(72).contentTransition(.numericText())
                    Text("today").font(.title3).foregroundStyle(Theme.quiet)
                }
                .accessibilityElement(children: .combine)
                DayStrip(alerts: model.alertsToday, rules: model.rules)
            }
            }
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: $model.rules.quietOn.animation(Theme.spring)) { Text("Quiet hours").font(.headline) }
                    if model.rules.quietOn {
                        ViewThatFits(in: .horizontal) {
                            HStack { times($model.rules.quietFrom, $model.rules.quietTo) }
                            VStack(alignment: .leading) { times($model.rules.quietFrom, $model.rules.quietTo) }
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
                        if app.id != model.watch.apps.first?.id { Divide() }
                        Toggle(app.name, isOn: Binding(
                            get: { !model.rules.muted.contains(app.id) },
                            set: { on in if on { model.rules.muted.remove(app.id) } else { model.rules.muted.insert(app.id) } }))
                            .frame(minHeight: 44)
                    }
                }
            }
            if !model.history.isEmpty {
                Card { VStack(alignment: .leading, spacing: 0) {
                    Text("Latest").font(.headline).padding(.bottom, 8)
                    ForEach(model.history.prefix(12)) { r in
                        if r.id != model.history.first?.id { Divide().padding(.leading, 46) }
                        HStack(spacing: 14) {
                            RoundIcon(icon: r.kindIcon, color: r.outcome == "blocked" ? Badge.red : Badge.grey, size: 32)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(r.kindTitle)
                                Text(r.outcomeTitle).font(.subheadline).foregroundStyle(r.outcome == "blocked" ? Theme.bad : Theme.quiet)
                            }
                            Spacer()
                            Text(r.at.formatted(date: Calendar.current.isDateInToday(r.at) ? .omitted : .abbreviated, time: .shortened)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.quiet)
                        }
                        .padding(.vertical, 11)
                        .accessibilityElement(children: .combine)
                    }
                }
                }
            }
        }
        .tint(Theme.good)
        .animation(Theme.spring, value: model.rules)
        .refreshable { await model.watch.refresh() }
    }

    @ViewBuilder private func times(_ from: Binding<Int>, _ to: Binding<Int>) -> some View {
        time("From", from)
        Spacer(minLength: 12)
        time("To", to)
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
    var kindIcon: String { switch kind { case "call": "phone.fill"; case "missed": "phone.arrow.down.left.fill"; case "message": "message.fill"; default: "app.badge.fill" } }
    var outcomeTitle: String {
        switch outcome { case "shown": "Shown on the watch"; case "phoneapp": "Rang in the watch's Phone app"; case "quiet": "Arrived silently"; case "muted": "App turned off"; case "blocked": "Hidden by the watch"; default: outcome ?? "" }
    }
}

/// Today from midnight to midnight: a mark for every alert, with the quiet hours shaded behind them.
struct DayStrip: View {
    let alerts: [LogRecord]
    let rules: AlertRules

    private enum Mark: Int, CaseIterable {
        case shown, silent, off, hidden
        init(_ outcome: String?) { switch outcome { case "quiet": self = .silent; case "muted": self = .off; case "blocked": self = .hidden; default: self = .shown } }
        var title: String { switch self { case .shown: "shown"; case .silent: "silent"; case .off: "turned off"; case .hidden: "hidden" } }
        var color: Color { switch self { case .shown: Theme.ink; case .silent, .off: Theme.quiet; case .hidden: Theme.bad } }
        var height: CGFloat { switch self { case .shown, .hidden: 34; case .silent: 20; case .off: 8 } }
    }

    private func count(_ m: Mark) -> Int { alerts.filter { Mark($0.outcome) == m }.count }
    private var summary: String { Mark.allCases.filter { count($0) > 0 }.map { "\(count($0)) \($0.title)" }.joined(separator: ", ") }
    private static func minute(_ d: Date) -> CGFloat { CGFloat(d.timeIntervalSince(Calendar.current.startOfDay(for: d)) / 60) }
    /// Quiet hours that pass midnight are two pieces of the same day.
    private var quiet: [ClosedRange<CGFloat>] {
        guard rules.quietOn, rules.quietFrom != rules.quietTo else { return [] }
        let f = CGFloat(rules.quietFrom), t = CGFloat(rules.quietTo)
        return f < t ? [f...t] : [0...t, f...1440]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { g in
                let unit = g.size.width / 1440, floor = g.size.height
                ZStack(alignment: .topLeading) {
                    ForEach(Array(quiet.enumerated()), id: \.offset) { _, q in
                        RoundedRectangle(cornerRadius: 8).fill(Theme.pill)
                            .frame(width: max(2, (q.upperBound - q.lowerBound) * unit), height: floor)
                            .offset(x: q.lowerBound * unit)
                            .transition(.opacity)
                    }
                    Rectangle().fill(Theme.line).frame(height: 2).offset(y: floor - 2)
                    Rectangle().fill(Theme.quiet).frame(width: Self.minute(.now) * unit, height: 2).offset(y: floor - 2)
                    ForEach(alerts) { r in
                        let m = Mark(r.outcome)
                        Capsule().fill(m.color).frame(width: 4, height: m.height)
                            .offset(x: min(g.size.width - 4, Self.minute(r.at) * unit), y: floor - m.height - 6)
                    }
                }
            }
            .frame(height: 52)
            HStack { ForEach([0, 6, 12, 18, 24], id: \.self) { h in Text("\(h)h"); if h < 24 { Spacer() } } }
                .font(.caption).monospacedDigit().foregroundStyle(Theme.quiet)
            if !alerts.isEmpty { Text(summary.prefix(1).uppercased() + summary.dropFirst()).note() }
        }
        .accessibilityElement()
        .accessibilityLabel("Alerts through the day")
        .accessibilityValue(alerts.isEmpty ? "None yet" : summary)
    }
}
