import SwiftUI

struct TodayView: View {
    @EnvironmentObject var store: Store
    @State private var showSettings = false

    var body: some View {
        let now = Date()
        let drunk = store.hydrationMl(on: now)
        let goal = max(1, store.goalMl(on: now))

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Card(title: "Hydration", symbol: "drop.fill") {
                        HStack(spacing: 20) {
                            ZStack {
                                Circle().stroke(.blue.opacity(0.15), lineWidth: 12)
                                Circle().trim(from: 0, to: min(1, Double(drunk) / Double(goal)))
                                    .stroke(.blue, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                Text("\(Int(Double(drunk) / Double(goal) * 100))%").font(.title3.bold())
                            }
                            .frame(width: 96, height: 96)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(drunk) ml").font(.title.bold())
                                Text("of \(goal) ml goal").foregroundStyle(.secondary)
                                Text("Logged by you, not measured by the bracelet")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        HStack {
                            ForEach([250, 330, 500], id: \.self) { ml in
                                Button("+\(ml) ml") { store.addDrink(kind: .water, ml: ml) }
                                    .buttonStyle(.borderedProminent)
                            }
                        }
                    }

                    Card(title: "Caffeine", symbol: "cup.and.saucer.fill") {
                        HStack {
                            VStack(alignment: .leading) {
                                Text("\(store.caffeineMg(on: now)) mg").font(.title2.bold())
                                Text("logged today").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing) {
                                HStack { Text("\(Int(store.caffeineActive(at: now))) mg").font(.title2.bold()); EstimateBadge() }
                                Text("still active now").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }

                    Card(title: "Creatine", symbol: "pills.fill") {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(store.creatineTaken(on: now) ? "Taken today" : "Not taken yet").font(.title3.bold())
                                Text("Streak: \(store.creatineStreak) days").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.creatineTaken(on: now) {
                                Button("Undo") { store.undoCreatine() }.buttonStyle(.bordered)
                            } else {
                                Button("Mark taken") { store.markCreatineTaken() }.buttonStyle(.borderedProminent)
                            }
                        }
                    }

                    Card(title: "Coach", symbol: "sparkles") {
                        let tips = store.tips(now: now)
                        if tips.isEmpty {
                            Text("Nothing to flag right now.").foregroundStyle(.secondary)
                        }
                        ForEach(tips) { tip in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: tip.symbol).frame(width: 24).foregroundStyle(.tint)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack { Text(tip.title).font(.subheadline.bold()); if tip.isEstimate { EstimateBadge() } }
                                    Text(tip.text).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Text("Based on what you logged. Sleep, stress and recovery advice is added once the bracelet's data is verified.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .navigationTitle("Today")
            .toolbar {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }
}
