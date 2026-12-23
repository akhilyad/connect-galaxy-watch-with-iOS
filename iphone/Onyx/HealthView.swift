import Charts
import SwiftUI

struct HealthView: View {
    @Environment(AppModel.self) private var model
    @State private var hour: Int?
    private var picked: HourHeart? { hour.flatMap { h in model.hourly.first { $0.hour == h } } }

    var body: some View {
        Screen(title: "Health", light: Theme.body) {
            Card(light: Theme.body) { VStack(alignment: .leading, spacing: 0) {
                Text("Heart rate").font(.headline)
                if let h = model.heart {
                    let bpm = picked?.average ?? h.bpm
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(Int(bpm.rounded()))").display(92).contentTransition(.numericText(value: bpm))
                        Text(picked == nil ? "bpm" : "bpm on average").font(.title3).foregroundStyle(Theme.quiet)
                    }
                    .accessibilityElement(children: .combine)
                    Text(caption(h)).note().monospacedDigit().contentTransition(.opacity)
                } else { Text("The first reading can take a while. Keep the watch on the wrist.").note().padding(.top, 6) }
                if model.hourly.count > 1 { heartChart.padding(.top, 20) }
            } }
            Card { VStack(alignment: .leading, spacing: 0) {
                Text("Steps today").font(.headline)
                Text(model.steps.formatted()).display(56).contentTransition(.numericText(value: Double(model.steps)))
                if model.stepHours.count > 1 { stepChart.padding(.top, 14) }
            } }
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Apple Health").font(.headline)
                    switch model.health.status {
                    case .on: Text("Heart rate and steps are saved to Apple Health.").note()
                    case .notAsked: Text("Keep these readings with the rest of your health data.").note()
                        Button("Save to Apple Health") { Task { await model.health.askAccess() } }.buttonStyle(WideButton())
                    case .off: Text("Turned off. To change it: Health app, your picture, Apps, Onyx.").note()
                    case .unavailable: Text("Apple Health is not available on this device.").note()
                    }
                    if let p = model.health.problem { Notice(text: p, level: .bad) }
                }
            }
            Text("Sleep, ECG and blood pressure stay in Samsung's own apps. They are not available to Onyx.").note().padding(.horizontal, 4)
        }
        .animation(Theme.spring, value: model.steps)
        .animation(Theme.spring, value: model.heart)
        .animation(Theme.spring, value: picked)
        .sensoryFeedback(.selection, trigger: picked?.hour)
    }

    private func caption(_ h: HeartReading) -> String {
        if let p = picked { return "\(p.hour):00 to \(p.hour + 1):00, from \(Int(p.low)) to \(Int(p.high))" }
        guard let low = model.hourly.map(\.low).min(), let high = model.hourly.map(\.high).max() else { return h.date.ago }
        return "\(h.date.ago). Today from \(Int(low)) to \(Int(high))."
    }

    private var heartChart: some View {
        Chart(model.hourly) { h in
            BarMark(x: .value("Hour", h.hour), yStart: .value("Lowest", h.low), yEnd: .value("Highest", h.high), width: .fixed(9))
                .foregroundStyle(Theme.bodyBar.opacity(picked == nil || picked == h ? 1 : 0.4)).cornerRadius(4.5)
            PointMark(x: .value("Hour", h.hour), y: .value("Average", h.average)).symbolSize(22).foregroundStyle(Theme.ground)
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .dayAxes()
        .chartXSelection(value: $hour)
        .frame(height: 190)
        .accessibilityLabel("Heart rate by hour today")
    }

    private var stepChart: some View {
        Chart(model.stepHours) { h in
            BarMark(x: .value("Hour", h.hour), y: .value("Steps", h.count), width: .fixed(9)).foregroundStyle(Theme.bodyBar).cornerRadius(4)
        }
        .dayAxes()
        .frame(height: 110)
        .accessibilityLabel("Steps by hour today")
    }
}

private extension View {
    /// Both charts share one day, so an hour sits at the same place in each.
    func dayAxes() -> some View {
        chartXScale(domain: -0.5...24, range: .plotDimension(startPadding: 12, endPadding: 14))
            .chartXAxis { AxisMarks(values: [0, 6, 12, 18, 24]) { v in AxisValueLabel(anchor: .top) { if let n = v.as(Int.self) { Text("\(n)h").fixedSize() } }.foregroundStyle(Theme.quiet) } }
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { v in
                    AxisGridLine().foregroundStyle(Theme.line)
                    AxisValueLabel { if let n = v.as(Double.self) { Text("\(Int(n))").frame(width: 34, alignment: .trailing) } }.foregroundStyle(Theme.quiet)
                }
            }
    }
}
