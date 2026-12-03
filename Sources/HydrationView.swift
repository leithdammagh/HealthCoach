import SwiftUI
import Charts

struct DayTotal: Identifiable {
    let id = UUID()
    let day: Date
    let value: Int
}

struct HydrationView: View {
    @EnvironmentObject var store: Store
    @State private var range = 7
    @State private var showCustom = false

    private var history: [DayTotal] {
        (0..<range).reversed().map { offset in
            let day = Date().addingDays(-offset).dayStart
            return DayTotal(day: day, value: store.hydrationMl(on: day))
        }
    }

    var body: some View {
        let today = Date()
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(store.hydrationMl(on: today)) / \(store.goalMl(on: today)) ml").font(.title.bold())
                        ProgressView(value: min(1, Double(store.hydrationMl(on: today)) / Double(max(1, store.goalMl(on: today)))))
                        Text("Water \(store.waterMl(on: today)) ml · Other drinks \(store.otherMl(on: today)) ml")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach([150, 250, 330, 500, 750], id: \.self) { ml in
                                Button("\(ml) ml") { store.addDrink(kind: .water, ml: ml) }.buttonStyle(.bordered)
                            }
                            Button("Other drink…") { showCustom = true }.buttonStyle(.borderedProminent)
                        }
                    }
                } header: { Text("Today") }

                Section {
                    Picker("Range", selection: $range) {
                        Text("Week").tag(7)
                        Text("Month").tag(30)
                    }
                    .pickerStyle(.segmented)
                    Chart {
                        ForEach(history) { item in
                            BarMark(x: .value("Day", item.day, unit: .day), y: .value("ml", item.value))
                        }
                        RuleMark(y: .value("Goal", store.settings.waterGoalMl))
                            .foregroundStyle(.orange)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                    }
                    .frame(height: 180)
                    let logged = history.filter { $0.value > 0 }
                    if !logged.isEmpty {
                        Text("Average on logged days: \(logged.reduce(0) { $0 + $1.value } / logged.count) ml")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } header: { Text("History") }

                Section {
                    let entries = store.drinks(on: today).reversed()
                    if entries.isEmpty { Text("Nothing logged yet.").foregroundStyle(.secondary) }
                    ForEach(Array(entries)) { entry in
                        HStack {
                            Image(systemName: entry.kind.symbol).frame(width: 28)
                            VStack(alignment: .leading) {
                                Text(entry.kind.label)
                                Text(entry.date.timeText).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(entry.ml) ml")
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { store.removeDrink(entry.id) }
                        }
                    }
                } header: { Text("Today's log") }
            }
            .navigationTitle("Hydration")
            .sheet(isPresented: $showCustom) { AddDrinkView() }
        }
    }
}

struct AddDrinkView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var kind: DrinkKind = .juice
    @State var ml = 250
    @State var caffeineMg = 0
    @State var date = Date()

    var body: some View {
        NavigationStack {
            Form {
                Picker("Drink", selection: $kind) {
                    ForEach(DrinkKind.allCases) { Text($0.label).tag($0) }
                }
                Stepper("Volume: \(ml) ml", value: $ml, in: 10...2000, step: 10)
                Stepper("Caffeine: \(caffeineMg) mg", value: $caffeineMg, in: 0...600, step: 5)
                DatePicker("Time", selection: $date)
                if kind == .alcohol {
                    Text("Alcohol is logged but never counted toward your hydration goal.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Log a drink")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.addDrink(kind: kind, ml: ml, caffeineMg: caffeineMg, date: date)
                        dismiss()
                    }
                }
            }
        }
    }
}
