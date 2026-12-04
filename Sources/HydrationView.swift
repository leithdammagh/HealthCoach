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
                    BottleCard()
                } header: { Text("My bottle") } footer: {
                    Text("No need to know millilitres: tap how full the bottle is now and the app works out what you drank. Refill sets it back to full without logging anything.")
                }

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


/// Logs water by bottle level instead of millilitres.
struct BottleCard: View {
    @EnvironmentObject var store: Store

    private let levels: [(String, Double)] = [("Full", 1), ("¾", 0.75), ("½", 0.5), ("¼", 0.25), ("Empty", 0)]

    var body: some View {
        if store.settings.bottleMl == 0 {
            VStack(alignment: .leading, spacing: 10) {
                Text("What size is your bottle?").font(.headline)
                Text("It is printed on the label. Pick it once.").font(.caption).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach([330, 500, 600, 750, 1000, 1500], id: \.self) { ml in
                        Button(ml >= 1000 ? String(format: "%g L", Double(ml) / 1000) : "\(ml) ml") {
                            store.settings.bottleLevel = 1
                            store.settings.bottleMl = ml
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.vertical, 6)
        } else {
            let level = store.settings.bottleLevel
            VStack(spacing: 14) {
                HStack(spacing: 18) {
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.3), lineWidth: 2)
                        RoundedRectangle(cornerRadius: 12).fill(Color.blue.gradient)
                            .frame(height: max(2, 116 * level)).padding(3)
                    }
                    .frame(width: 58, height: 124)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Int((level * Double(store.settings.bottleMl)).rounded())) ml left").font(.title3.bold())
                        Text("of your \(store.settings.bottleMl) ml bottle").font(.caption).foregroundStyle(.secondary)
                        Text("Tap how full it is now").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                HStack(spacing: 8) {
                    ForEach(levels, id: \.0) { name, value in
                        Button { store.setBottle(level: value) } label: {
                            Text(name).font(.subheadline.bold())
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(abs(level - value) < 0.01 ? Color.black : Color.primary)
                                .background(abs(level - value) < 0.01 ? Theme.accent : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack {
                    Button("Refill") { store.setBottle(level: 1) }.buttonStyle(.bordered)
                    Spacer()
                    Button("Change bottle size") { store.settings.bottleMl = 0 }.font(.caption)
                }
            }
            .padding(.vertical, 6)
        }
    }
}
