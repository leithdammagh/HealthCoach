import SwiftUI
import Charts

struct CurvePoint: Identifiable {
    let id = UUID()
    let time: Date
    let mg: Double
}

struct CaffeineView: View {
    @EnvironmentObject var store: Store
    @State private var custom: CaffeinePreset?

    /// Estimated active caffeine from 06:00 today to 06:00 tomorrow.
    private var curve: [CurvePoint] {
        let start = Date().at(minutes: 6 * 60)
        return (0...48).map { i in
            let t = start.addingTimeInterval(Double(i) * 1800)
            return CurvePoint(time: t, mg: store.caffeineActive(at: t))
        }
    }

    private var week: [DayTotal] {
        (0..<7).reversed().map { offset in
            let day = Date().addingDays(-offset).dayStart
            return DayTotal(day: day, value: store.caffeineMg(on: day))
        }
    }

    var body: some View {
        let now = Date()
        let bed = store.bedtime(on: now)
        NavigationStack {
            List {
                Section {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("\(store.caffeineMg(on: now)) mg").font(.title.bold())
                            Text("today, limit \(store.settings.caffeineDailyLimitMg) mg").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text("\(Int(store.caffeineActive(at: bed))) mg").font(.title.bold())
                            Text("at bedtime (\(bed.timeText))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Chart {
                        ForEach(curve) { p in
                            AreaMark(x: .value("Time", p.time), y: .value("mg", p.mg)).opacity(0.25)
                            LineMark(x: .value("Time", p.time), y: .value("mg", p.mg))
                        }
                        RuleMark(x: .value("Bedtime", bed)).foregroundStyle(.purple)
                            .annotation(position: .top, alignment: .trailing) { Text("Bed").font(.caption2) }
                        RuleMark(x: .value("Now", now)).foregroundStyle(.gray)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3]))
                    }
                    .frame(height: 180)
                    HStack {
                        EstimateBadge()
                        Text("Curve assumes a \(String(format: "%g", store.settings.caffeineHalfLifeH)) h half-life (adjust in Settings). Real clearance varies between people.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } header: { Text("Active caffeine") }

                Section {
                    ForEach(CaffeinePreset.all) { preset in
                        Button {
                            store.addDrink(kind: preset.kind, ml: preset.ml, caffeineMg: preset.mg)
                        } label: {
                            HStack {
                                Image(systemName: preset.kind.symbol).frame(width: 28)
                                Text(preset.name)
                                Spacer()
                                Text("\(preset.mg) mg").foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions { Button("Edit") { custom = preset }.tint(.blue) }
                    }
                } header: { Text("Log (tap to add, swipe to edit first)") } footer: {
                    Text("Preset amounts are typical values; check the label for the exact figure.")
                }

                Section {
                    Chart(week) { item in
                        BarMark(x: .value("Day", item.day, unit: .day), y: .value("mg", item.value))
                    }
                    .frame(height: 140)
                } header: { Text("Last 7 days") }

                Section {
                    let entries = store.drinks(on: now).filter { $0.caffeineMg > 0 }.reversed()
                    if entries.isEmpty { Text("No caffeine logged today.").foregroundStyle(.secondary) }
                    ForEach(Array(entries)) { entry in
                        HStack {
                            Text(entry.date.timeText).foregroundStyle(.secondary)
                            Text(entry.kind.label)
                            Spacer()
                            Text("\(entry.caffeineMg) mg")
                        }
                        .swipeActions { Button("Delete", role: .destructive) { store.removeDrink(entry.id) } }
                    }
                } header: { Text("Today's log") }
            }
            .navigationTitle("Caffeine")
            .sheet(item: $custom) { preset in
                AddDrinkView(kind: preset.kind, ml: preset.ml, caffeineMg: preset.mg)
            }
        }
    }
}
