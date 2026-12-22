import Charts
import SwiftUI

struct HealthView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Screen(title: "Health") {
            Card {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Heart rate").font(.headline)
                    if let h = model.heart {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(Int(h.bpm.rounded()))").font(.reading).contentTransition(.numericText(value: h.bpm))
                            Text("bpm, \(h.date.ago)").foregroundStyle(Theme.quiet)
                        }
                    } else { Text("No reading yet").note() }
                    if model.hourly.count > 1 { chart.padding(.top, 12) }
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Steps today").font(.headline)
                    Text(model.steps.formatted()).font(.reading).contentTransition(.numericText(value: Double(model.steps)))
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Apple Health").font(.headline)
                    switch model.health.status {
                    case .on: Text("Heart rate and steps are saved to Apple Health.").note()
                    case .notAsked: Text("Save heart rate and steps next to the rest of your health data.").note()
                        Button("Save to Apple Health") { Task { await model.health.askAccess() } }.buttonStyle(WideButton())
                    case .off: Text("Turned off. To change it: Health app, your picture, Apps, Onyx.").note()
                    case .unavailable: Text("Apple Health is not available on this device.").note()
                    }
                    if let p = model.health.problem { Text(p).font(.subheadline).foregroundStyle(Theme.bad) }
                }
            }
            Text("Sleep, ECG and blood pressure stay in Samsung's own apps. They are not available to Onyx.").note().padding(.horizontal, 4)
        }
        .animation(Theme.spring, value: model.steps)
        .animation(Theme.spring, value: model.heart)
    }

    private var chart: some View {
        Chart(model.hourly) { h in
            BarMark(x: .value("Hour", h.hour), yStart: .value("Lowest", h.low), yEnd: .value("Highest", h.high), width: .fixed(7))
                .foregroundStyle(Theme.accent.opacity(0.45)).cornerRadius(3.5)
            PointMark(x: .value("Hour", h.hour), y: .value("Average", h.average)).symbolSize(26).foregroundStyle(.white)
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis { AxisMarks(values: [0, 6, 12, 18, 24]) { v in AxisValueLabel { if let n = v.as(Int.self) { Text("\(n)h") } }.foregroundStyle(Theme.quiet) } }
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisGridLine().foregroundStyle(Theme.line); AxisValueLabel().foregroundStyle(Theme.quiet) } }
        .frame(height: 150)
        .accessibilityLabel("Heart rate by hour today")
    }
}
