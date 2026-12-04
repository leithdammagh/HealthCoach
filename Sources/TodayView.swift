import SwiftUI
import Charts

struct Sample: Identifiable {
    let id = UUID()
    let time: Date
    let value: Int
}

struct Ring: View {
    let value: Double
    let text: String
    let label: String
    var size: CGFloat = 96
    var line: CGFloat = 10

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.08), lineWidth: line)
                Circle().trim(from: 0, to: min(1, max(0.001, value)))
                    .stroke(Theme.ring, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: Theme.accent.opacity(0.45), radius: 6)
                Text(text).font(.system(size: size * 0.2, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5).lineLimit(1).padding(.horizontal, line + 4)
            }
            .frame(width: size, height: size)
            if !label.isEmpty { Text(label).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity)
    }
}

struct Metric: View {
    let symbol: String
    let title: String
    let value: String
    let detail: String
    var color: Color = Theme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: symbol).foregroundStyle(color)
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
            }
            Text(value).font(.system(.title2, design: .rounded).bold()).foregroundStyle(.primary)
            Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
        .padding(14)
        .panel(radius: 18)
    }
}

struct CalculatedBadge: View {
    var body: some View {
        Text("CALCULATED")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.blue.opacity(0.2), in: Capsule())
            .foregroundStyle(.blue)
    }
}

/// CALCULATED balance score, as shown in the header and profile.
struct DayScore {
    var parts: [(String, Int)]
    var total: Int?

    init(store: Store, band: BandData, now: Date = Date()) {
        let balance = Balance(store: store, band: band, now: now)
        parts = balance.pillars.compactMap { p in p.score.map { (p.name, $0) } }
        total = balance.total
    }
}

struct ScaleRow: View {
    let title: String
    let symbol: String
    let low: String
    let high: String
    let value: Int
    let pick: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.subheadline.bold())
            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { n in
                    Button { pick(n) } label: {
                        Text("\(n)").font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(value == n ? Color.black : Color.primary)
                            .background(value == n ? Theme.accent : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack { Text(low); Spacer(); Text(high) }.font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct ProfileHeader: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var band: BandData

    private var initials: String {
        let words = store.settings.name.split(separator: " ")
        let letters = words.prefix(2).compactMap { $0.first }.map { String($0) }.joined().uppercased()
        return letters.isEmpty ? "LD" : (letters.count == 1 ? letters + "D" : letters)
    }

    var body: some View {
        let score = DayScore(store: store, band: band)
        let hour = Calendar.current.component(.hour, from: Date())
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(Theme.ring).frame(width: 62, height: 62)
                Circle().fill(Color(red: 0.05, green: 0.08, blue: 0.16)).frame(width: 54, height: 54)
                Text(initials).font(.system(size: 20, weight: .bold, design: .rounded))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening")
                    .font(.caption).foregroundStyle(.secondary)
                Text(store.settings.name).font(.title2.bold())
                Text(score.parts.map { "\($0.0) \($0.1)" }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer()
            Ring(value: Double(score.total ?? 0) / 100, text: score.total.map { "\($0)" } ?? "–", label: "", size: 64, line: 7)
                .frame(width: 70)
        }
        .padding()
        .panel()
    }
}

struct TodayView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var band: BandData
    @EnvironmentObject var ble: BLEManager
    @State private var showSettings = false

    private var rings: some View {
        let now = Date()
        let night = band.night(endingOn: now)
        let readiness = band.readiness(on: now)
        let steps = band.stepsTotal(on: now)
        return VStack(spacing: 10) {
            HStack {
                NavigationLink { HRVDetailView() } label: {
                    Ring(value: Double(readiness?.score ?? 0) / 100, text: readiness.map { "\($0.score)%" } ?? "–", label: "Readiness")
                }
                NavigationLink { SleepDetailView() } label: {
                    Ring(value: Double(night?.asleepMinutes ?? 0) / 480, text: night.map { hoursText($0.asleepMinutes) } ?? "–", label: "Sleep")
                }
                NavigationLink { ActivityDetailView() } label: {
                    Ring(value: Double(steps) / Double(max(1, store.settings.stepGoal)), text: "\(steps)", label: "Steps")
                }
            }
            .buttonStyle(.plain)
            if let r = readiness {
                HStack { CalculatedBadge(); Spacer() }
                ForEach(r.parts, id: \.self) { part in
                    Text("• \(part)").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text("Readiness needs last night's sleep plus 3 earlier days of heart-rate and HRV history. Days collected: \(band.baselineDays).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
        .panel()
    }

    private var tiles: some View {
        let now = Date()
        let hr = band.hrSeries(on: now)
        let stress = band.stressSeries(on: now)
        let night = band.night(endingOn: now)
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            NavigationLink { HeartDetailView() } label: {
                Metric(symbol: "heart.fill", title: "Heart rate", value: hr.last.map { "\($0.1) bpm" } ?? "–",
                       detail: band.restingHR(on: now).map { "resting \($0) bpm" } ?? "no reading today", color: .red)
            }
            NavigationLink { SleepDetailView() } label: {
                Metric(symbol: "moon.stars.fill", title: "Sleep", value: night.map { hoursText($0.asleepMinutes) } ?? "–",
                       detail: night.map { "deep \(hoursText($0.minutes(stage: 3))) · REM \(hoursText($0.minutes(stage: 4)))" } ?? "needs QWatch account", color: .indigo)
            }
            NavigationLink { StressDetailView() } label: {
                Metric(symbol: "brain.head.profile", title: "Stress", value: stress.last.map { "\($0.1)" } ?? "–",
                       detail: band.averageStress(on: now).map { "average \($0) today" } ?? "no reading today", color: .teal)
            }
            NavigationLink { HRVDetailView() } label: {
                Metric(symbol: "waveform.path.ecg", title: "HRV", value: band.averageHRV(on: now).map { "\($0) ms" } ?? "–",
                       detail: "today's average", color: .green)
            }
            NavigationLink { SpO2DetailView() } label: {
                Metric(symbol: "lungs.fill", title: "Blood oxygen", value: band.spo2Series(on: now).last.map { "\($0.1)%" } ?? "–",
                       detail: band.spo2.isEmpty ? "needs QWatch account" : "latest hourly maximum", color: .cyan)
            }
            NavigationLink { ActivityDetailView() } label: {
                Metric(symbol: "map.fill", title: "Distance", value: String(format: "%.2f km", Double(band.distanceM(on: now)) / 1000),
                       detail: "steps, hourly chart and route map", color: .orange)
            }
        }
        .buttonStyle(.plain)
    }

    private var balanceCard: some View {
        let balance = Balance(store: store, band: band)
        return NavigationLink { InsightsView() } label: {
            Card(title: "Balance", symbol: "circle.hexagongrid.fill") {
                HStack(spacing: 10) {
                    ForEach(balance.pillars) { p in
                        VStack(spacing: 6) {
                            Image(systemName: p.symbol).foregroundStyle(Theme.accent)
                            Text(p.score.map { "\($0)" } ?? "–").font(.system(.title3, design: .rounded).bold())
                            Text(p.name).font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                if let f = balance.focus {
                    Text("Focus today: \(f.name). \(f.focus)").font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                HStack {
                    Text("See what drives your sleep, stress and energy").font(.caption.bold()).foregroundStyle(Theme.accent)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.accent)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var checkInCard: some View {
        let c = store.checkIn()
        return Card(title: "How do you feel today?", symbol: "face.smiling") {
            ScaleRow(title: "Energy", symbol: "bolt.fill", low: "drained", high: "full of energy", value: c.energy) { store.setCheckIn(energy: $0) }
            ScaleRow(title: "Mood", symbol: "leaf.fill", low: "tense", high: "calm and clear", value: c.mood) { store.setCheckIn(mood: $0) }
        }
    }

    private var planCard: some View {
        let plan = Plan(store: store, band: band)
        let now = Date()
        return NavigationLink { PlanView() } label: {
            Card(title: "My plan today", symbol: "target") {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(plan.waterMl) ml").font(.headline)
                        Text("water, \(max(0, plan.waterMl - store.hydrationMl(on: now))) left").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plan.lastCoffee.map { $0.timeText } ?? "none left").font(.headline)
                        Text("last coffee").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(String(format: "%g", plan.creatineG)) g").font(.headline)
                        Text(store.creatineTaken(on: now) ? "creatine, taken" : "creatine, due").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text("Tap for how each figure is worked out.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private var quickLog: some View {
        let now = Date()
        let drunk = store.hydrationMl(on: now), goal = max(1, store.goalMl(on: now))
        return Card(title: "Quick log", symbol: "plus.circle.fill") {
            ProgressView(value: min(1, Double(drunk) / Double(goal))) {
                Text("\(drunk) / \(goal) ml water").font(.subheadline)
            }
            if store.settings.bottleMl > 0 {
                HStack {
                    Button("Quarter bottle") { store.drinkBottle(fraction: 0.25) }.buttonStyle(.borderedProminent)
                    Button("Half bottle") { store.drinkBottle(fraction: 0.5) }.buttonStyle(.borderedProminent)
                    Button("Whole") { store.drinkBottle(fraction: 1) }.buttonStyle(.bordered)
                }
            } else {
                HStack {
                    ForEach([250, 330, 500], id: \.self) { ml in
                        Button("+\(ml) ml") { store.addDrink(kind: .water, ml: ml) }.buttonStyle(.borderedProminent)
                    }
                }
                Text("Drinking from a bottle? Set its size once in the Hydration tab and log by how much is gone.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                VStack(alignment: .leading) {
                    HStack { Text("\(Int(store.caffeineActive(at: now))) mg").font(.subheadline.bold()); EstimateBadge() }
                    Text("caffeine active, \(store.caffeineMg(on: now)) mg logged today").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if store.creatineTaken(on: now) {
                    Button("Creatine ✓") { store.undoCreatine() }.buttonStyle(.bordered)
                } else {
                    Button("Creatine") { store.markCreatineTaken() }.buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private var coach: some View {
        let tips = band.tips(now: Date(), store: store) + store.tips(now: Date())
        return Card(title: "Coach", symbol: "sparkles") {
            if tips.isEmpty { Text("Nothing to flag right now.").foregroundStyle(.secondary) }
            ForEach(tips) { tip in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: tip.symbol).frame(width: 24).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack { Text(tip.title).font(.subheadline.bold()); if tip.isEstimate { EstimateBadge() } }
                        Text(tip.text).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    NavigationLink { MeView() } label: { ProfileHeader() }.buttonStyle(.plain)
                    ActionsCard()
                    balanceCard
                    if band.hasData {
                        rings
                        tiles
                    } else {
                        Card(title: "Bracelet", symbol: "dot.radiowaves.left.and.right") {
                            Text("No bracelet data yet. Open the Bracelet tab and connect your H59 to fill this dashboard.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    checkInCard
                    planCard
                    quickLog
                    if let last = band.lastSync {
                        Text("Bracelet synced \(last.formatted(date: .abbreviated, time: .shortened))" + (band.battery.map { " · battery \($0)%" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .background(Theme.backdrop.ignoresSafeArea())
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if ble.syncing { ProgressView() } else {
                        Button { ble.sync() } label: { Image(systemName: "arrow.triangle.2.circlepath") }.disabled(!ble.isBand)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        NavigationLink { BraceletView() } label: { Image(systemName: "dot.radiowaves.left.and.right") }
                        Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }
}

struct ProfileView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var band: BandData
    var extra: AnyView? = nil
    var backup = false

    var body: some View {
        let score = DayScore(store: store, band: band)
        let s = store.settings
        List {
            Section {
                HStack {
                    Spacer()
                    Ring(value: Double(score.total ?? 0) / 100, text: score.total.map { "\($0)" } ?? "–", label: "Balance", size: 130, line: 13)
                    Spacer()
                }
                ForEach(score.parts, id: \.0) { name, value in
                    ProgressView(value: Double(value) / 100) {
                        HStack { Text(name); Spacer(); Text("\(value)").foregroundStyle(.secondary) }.font(.subheadline)
                    }
                }
            } header: { HStack { Text("Today"); CalculatedBadge() } } footer: {
                Text("Balance is the average of four pillars: sleep, calm, energy and body. A pillar with no data is left out instead of guessed.")
            }

            Section {
                TextField("Name", text: $store.settings.name)
                HStack {
                    Text("Weight (kg)")
                    Spacer()
                    TextField("kg", value: $store.settings.weightKg, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                }
                HStack {
                    Text("Height (cm)")
                    Spacer()
                    TextField("cm", value: $store.settings.heightCm, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                }
                Stepper("Age: \(s.age == 0 ? "not set" : "\(s.age)")", value: $store.settings.age, in: 0...99)
                Stepper("Step goal: \(s.stepGoal)", value: $store.settings.stepGoal, in: 2000...30000, step: 500)
                if s.weightKg > 0, s.heightCm > 0 {
                    LabeledContent("BMI", value: String(format: "%.1f", s.weightKg / pow(s.heightCm / 100, 2)))
                }
            } header: { Text("Profile") } footer: {
                Text("Weight sets your water, caffeine and creatine targets. Age sets your heart-rate zones. Everything stays on this phone.")
            }

            Section {
                NavigationLink("My plan: water, coffee, creatine, sleep") { PlanView() }
            }

            if let extra { extra }
            if backup { BackupSection() }

            Section {
                LabeledContent("Resting heart rate", value: band.baseline(before: Date(), band.restingHR).map { "\(Int($0.value)) bpm" } ?? "needs 3 days")
                LabeledContent("HRV", value: band.baseline(before: Date(), band.averageHRV).map { "\(Int($0.value)) ms" } ?? "needs 3 days")
                LabeledContent("Stress", value: band.baseline(before: Date(), band.averageStress).map { "\(Int($0.value))" } ?? "needs 3 days")
                LabeledContent("Nights recorded", value: "\(band.nights.count)")
            } header: { Text("Your baselines") } footer: {
                Text("Averages over up to 14 earlier days stored in the app. Recommendations compare each day against these, not against other people.")
            }
        }
        .navigationTitle(s.name)
    }
}
