import SwiftUI

/// One place to record everything the bracelet cannot measure.
/// Adds coffees after the fact, each with the time it was drunk.
struct ForgotSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var preset = 0
    @State private var when = Date()
    @State private var added: [String] = []

    var body: some View {
        let presets = Array(CaffeinePreset.all.prefix(6))
        NavigationStack {
            Form {
                Section {
                    Picker("Drink", selection: $preset) {
                        ForEach(Array(presets.enumerated()), id: \.offset) { i, p in Text("\(p.name), \(p.mg) mg").tag(i) }
                    }
                    DatePicker("When", selection: $when, in: ...Date())
                    Button("Add this one") {
                        let p = presets[min(preset, presets.count - 1)]
                        store.addDrink(kind: p.kind, ml: p.ml, caffeineMg: p.mg, date: when)
                        added.append("\(p.name) at \(when.formatted(date: .abbreviated, time: .shortened))")
                    }
                } footer: {
                    Text("Pick the time you actually drank it, today or an earlier day. Add as many as you need, one after the other; sleep and stress analysis use these times.")
                }
                if !added.isEmpty {
                    Section {
                        ForEach(added, id: \.self) { Label($0, systemImage: "checkmark.circle.fill") }
                    } header: { Text("Added") }
                }
            }
            .navigationTitle("Coffee I forgot to log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

struct LogView: View {
    @EnvironmentObject var store: Store
    @State private var showForgot = false
    @State private var showWater = false

    private var water: some View {
        let now = Date()
        let drunk = store.hydrationMl(on: now), goal = max(1, store.goalMl(on: now))
        return Card(title: "Water", symbol: "drop.fill") {
            ProgressView(value: min(1, Double(drunk) / Double(goal))) {
                Text("\(drunk) of \(goal) ml today").font(.subheadline)
            }
            BottleCard()
            Button { showWater = true } label: {
                Label("Add water from earlier, with its time", systemImage: "clock.arrow.circlepath").font(.subheadline.bold())
            }
            NavigationLink { HydrationView() } label: {
                Label("Other drinks and history", systemImage: "chevron.right").font(.subheadline.bold())
            }
        }
    }

    private var caffeine: some View {
        let now = Date()
        let quick = Array(CaffeinePreset.all.prefix(4))
        return Card(title: "Coffee and caffeine", symbol: "cup.and.saucer.fill") {
            HStack {
                Text("\(store.caffeineMg(on: now)) mg today").font(.subheadline)
                Spacer()
                Text("\(Int(store.caffeineActive(at: now))) mg active").font(.subheadline).foregroundStyle(.secondary)
                EstimateBadge()
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(quick) { preset in
                    Button { store.addDrink(kind: preset.kind, ml: preset.ml, caffeineMg: preset.mg) } label: {
                        VStack(spacing: 2) {
                            Text(preset.name).font(.subheadline.bold())
                            Text("\(preset.mg) mg").font(.caption2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .panel(radius: 14)
                    }
                    .buttonStyle(.plain)
                }
            }
            BigButton(title: "Add a coffee from earlier", symbol: "clock.arrow.circlepath") { showForgot = true }
            NavigationLink { CaffeineView() } label: {
                Label("All drinks, curve and history", systemImage: "chevron.right").font(.subheadline.bold())
            }
        }
    }

    private var creatine: some View {
        let taken = store.creatineTaken(on: Date())
        return Card(title: "Creatine", symbol: "pills.fill") {
            Text("Streak: \(store.creatineStreak) days").font(.subheadline).foregroundStyle(.secondary)
            if taken {
                BigButton(title: "Taken today (tap to undo)", symbol: "checkmark.circle.fill", color: .green) { store.undoCreatine() }
            } else {
                BigButton(title: "Mark as taken", symbol: "pills.fill") { store.markCreatineTaken() }
            }
        }
    }

    private var training: some View {
        let next = store.workouts.filter { !$0.done && $0.end > Date() }.min { $0.start < $1.start }
        return Card(title: "Training", symbol: "figure.run") {
            if let w = next {
                Row("Next session", "\(w.sport.label), \(w.start.formatted(date: .abbreviated, time: .shortened))")
            } else {
                Text("No session planned.").font(.subheadline).foregroundStyle(.secondary)
            }
            NavigationLink { TrainingView() } label: {
                Label("Plan or log football, gym, padel, a run or a walk", systemImage: "chevron.right").font(.subheadline.bold())
            }
        }
    }

    var body: some View {
        Screen("Log") {
            water
            caffeine
            creatine
            training
            NapCard()
        }
        .sheet(isPresented: $showForgot) { ForgotSheet() }
        .sheet(isPresented: $showWater) { AddDrinkView(kind: .water) }
    }
}

/// Profile, plan, bracelet and settings.
struct MeView: View {
    @EnvironmentObject var ble: BLEManager
    @EnvironmentObject var band: BandData
    @State private var showSettings = false

    var body: some View {
        ProfileView(extra: AnyView(
            Section {
                NavigationLink { BraceletView() } label: {
                    LabeledContent("Bracelet", value: ble.isBand ? "connected" + (band.battery.map { ", \($0)%" } ?? "") : "not connected")
                }
                Button("Reminders and settings") { showSettings = true }
            } header: { Text("Device and app") }
        ))
        .sheet(isPresented: $showSettings) { SettingsView() }
    }
}
