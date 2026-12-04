import SwiftUI
import Charts
import UniformTypeIdentifiers

enum Journal {
    static let habits = ["Alcohol", "Late heavy meal", "Screens in bed", "Late training", "Morning sunlight", "Meditation or breathing", "Stretching"]
}

/// Daily habit journal. Answers feed the comparisons on the Coach tab.
struct JournalCard: View {
    @EnvironmentObject var store: Store
    @State private var yesterday = false

    var body: some View {
        let day = yesterday ? Date().addingDays(-1) : Date()
        Card(title: "Journal", symbol: "book.fill") {
            Picker("Day", selection: $yesterday) {
                Text("Today").tag(false)
                Text("Yesterday").tag(true)
            }
            .pickerStyle(.segmented)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8) {
                ForEach(Journal.habits, id: \.self) { habit in
                    let on = store.hasHabit(habit, on: day)
                    Button { store.toggleHabit(habit, on: day) } label: {
                        Text(habit).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .foregroundStyle(on ? Color.black : Color.primary)
                            .background(on ? Theme.accent : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            if store.journalAnswered(day) {
                Label("Saved for this day", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(Theme.accent)
            } else {
                Button("None of these") { store.habits[dayKey(day)] = [] }.font(.subheadline.bold())
            }
            Footnote("Tap what applied, or None. After a habit has at least 3 days with and 3 without, the Coach tab shows how it goes with your deep sleep, stress and energy.")
        }
    }
}

struct WeightCard: View {
    @EnvironmentObject var store: Store
    @State private var value = 0.0

    private var series: [Sample] {
        (0..<60).reversed().compactMap { offset in
            let day = Date().addingDays(-offset)
            return store.weights[dayKey(day)].map { Sample(time: day.dayStart, value: Int(($0 * 10).rounded())) }
        }
    }

    var body: some View {
        Card(title: "Body weight", symbol: "scalemass.fill") {
            HStack {
                TextField("kg", value: $value, format: .number).keyboardType(.decimalPad)
                    .textFieldStyle(.roundedBorder).frame(width: 110)
                Text("kg").foregroundStyle(.secondary)
                Spacer()
                Button("Save today") { if value > 20 { store.setWeight(value) } }.buttonStyle(.borderedProminent)
            }
            if series.count > 1 {
                Chart(series) { s in
                    LineMark(x: .value("Day", s.time), y: .value("kg", Double(s.value) / 10)).foregroundStyle(Theme.accent)
                    PointMark(x: .value("Day", s.time), y: .value("kg", Double(s.value) / 10)).foregroundStyle(Theme.accent)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 130)
            }
            Footnote("Weigh yourself at the same time of day. Saving also updates the weight used for your water, caffeine and creatine targets.")
        }
        .onAppear { value = store.weights[dayKey(Date())] ?? store.settings.weightKg }
    }
}

/// Guided slow breathing: 4 seconds in, 6 seconds out.
struct BreathingView: View {
    @State private var start: Date?
    private let total = 300.0

    var body: some View {
        Screen("Breathing") {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                let elapsed = start.map { context.date.timeIntervalSince($0) } ?? 0
                let running = start != nil && elapsed < total
                let phase = elapsed.truncatingRemainder(dividingBy: 10)
                let inhale = phase < 4
                let progress = inhale ? phase / 4 : 1 - (phase - 4) / 6
                VStack(spacing: 22) {
                    ZStack {
                        Circle().fill(Theme.accent.opacity(0.12)).frame(width: 280, height: 280)
                        Circle().fill(Theme.ring).frame(width: 110 + 150 * (running ? progress : 0.2), height: 110 + 150 * (running ? progress : 0.2))
                            .opacity(0.85)
                        Text(running ? (inhale ? "Breathe in" : "Breathe out") : (start == nil ? "Ready" : "Done")).font(.title2.bold()).foregroundStyle(.black)
                    }
                    .frame(height: 300)
                    Text(running ? String(format: "%d:%02d left", Int(total - elapsed) / 60, Int(total - elapsed) % 60) : "5 minutes, in for 4 seconds and out for 6")
                        .font(.headline).monospacedDigit().foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical)
            }
            BigButton(title: start == nil ? "Start" : "Stop", symbol: start == nil ? "play.fill" : "stop.fill") {
                start = start == nil ? Date() : nil
            }
            Footnote("Breathing out longer than you breathe in slows the heart and usually lowers the bracelet's stress reading within the hour. Sit comfortably and breathe through your nose.")
        }
    }
}

/// First-launch setup: everything the formulas need, in one go.
struct OnboardingView: View {
    @EnvironmentObject var store: Store
    let done: () -> Void

    private func time(_ keyPath: WritableKeyPath<AppSettings, Int>) -> Binding<Date> {
        Binding(
            get: { Date().at(minutes: store.settings[keyPath: keyPath]) },
            set: { new in
                let c = Calendar.current.dateComponents([.hour, .minute], from: new)
                store.settings[keyPath: keyPath] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $store.settings.name)
                    HStack { Text("Weight (kg)"); Spacer(); TextField("kg", value: $store.settings.weightKg, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90) }
                    HStack { Text("Height (cm)"); Spacer(); TextField("cm", value: $store.settings.heightCm, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90) }
                    Stepper("Age: \(store.settings.age == 0 ? "not set" : "\(store.settings.age)")", value: $store.settings.age, in: 0...99)
                } header: { Text("About you") } footer: { Text("Weight sets your water, caffeine and creatine targets. Age sets your heart-rate zones.") }

                Section {
                    DatePicker("I usually wake up at", selection: time(\.wakeMin), displayedComponents: .hourAndMinute)
                    DatePicker("I usually go to bed at", selection: time(\.bedMin), displayedComponents: .hourAndMinute)
                } header: { Text("Your day") }

                Section {
                    Picker("My water bottle", selection: $store.settings.bottleMl) {
                        Text("I use glasses").tag(0)
                        ForEach([330, 500, 600, 750, 1000, 1500], id: \.self) { Text("\($0) ml").tag($0) }
                    }
                    Stepper("Padel level: \(String(format: "%g", store.settings.padelLevel))", value: $store.settings.padelLevel, in: 1...7, step: 0.5)
                    Stepper("Step goal: \(store.settings.stepGoal)", value: $store.settings.stepGoal, in: 2000...30000, step: 500)
                } header: { Text("Habits and sport") }

                Section {
                    Button("Start using Leith Bracelet") { done() }.font(.headline)
                } footer: { Text("Everything can be changed later under your name on Today. All of it stays on this phone.") }
            }
            .navigationTitle("Welcome")
        }
    }
}

/// One-file backup of everything the app stores, and a spreadsheet export.
struct BackupFile: Codable {
    var store: Data?
    var band: Data?
    var routes: Data?
}

enum Backup {
    private static var docs: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    static func makeFile() -> URL? {
        let file = BackupFile(store: try? Data(contentsOf: docs.appendingPathComponent("healthcoach.json")),
                              band: try? Data(contentsOf: docs.appendingPathComponent("band.json")),
                              routes: try? Data(contentsOf: docs.appendingPathComponent("routes.json")))
        guard let data = try? JSONEncoder().encode(file) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("LeithBracelet-backup-\(dayKey(Date())).json")
        try? data.write(to: url, options: .atomic)
        return url
    }

    static func restore(from url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(BackupFile.self, from: data),
              file.store != nil || file.band != nil else { return false }
        if let d = file.store { try? d.write(to: docs.appendingPathComponent("healthcoach.json"), options: .atomic) }
        if let d = file.band { try? d.write(to: docs.appendingPathComponent("band.json"), options: .atomic) }
        if let d = file.routes { try? d.write(to: docs.appendingPathComponent("routes.json"), options: .atomic) }
        Store.shared.load()
        BandData.shared.load()
        return true
    }

    /// One row per day for the last 90 days.
    static func makeCSV() -> URL? {
        let store = Store.shared, band = BandData.shared
        var rows = ["date,asleep_min,deep_min,rem_min,light_min,awake_min,resting_hr,avg_hrv,avg_stress,steps,distance_m,water_ml,caffeine_mg,creatine,training_min,energy,mood,weight_kg"]
        for offset in (0..<90).reversed() {
            let day = Date().addingDays(-offset)
            let n = band.night(endingOn: day)
            func s(_ v: Int?) -> String { v.map { String($0) } ?? "" }
            let c = store.checkIn(on: day)
            let training = store.workouts(on: day).filter { $0.done }.reduce(0) { $0 + $1.durationMin }
            var cols: [String] = [dayKey(day), s(n?.asleepMinutes), s(n.map { $0.minutes(stage: 3) }), s(n.map { $0.minutes(stage: 4) })]
            cols += [s(n.map { $0.minutes(stage: 2) }), s(n.map { $0.minutes(stage: 5) }), s(band.restingHR(on: day)), s(band.averageHRV(on: day))]
            cols += [s(band.averageStress(on: day)), String(band.stepsTotal(on: day)), String(band.distanceM(on: day))]
            cols += [String(store.hydrationMl(on: day)), String(store.caffeineMg(on: day)), store.creatineTaken(on: day) ? "1" : "0", String(training)]
            cols += [c.energy > 0 ? String(c.energy) : "", c.mood > 0 ? String(c.mood) : "", store.weights[dayKey(day)].map { String($0) } ?? ""]
            rows.append(cols.joined(separator: ","))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("LeithBracelet-days.csv")
        try? rows.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

struct BackupSection: View {
    @State private var backupURL: URL?
    @State private var csvURL: URL?
    @State private var importing = false
    @State private var message = ""

    var body: some View {
        Section {
            if let url = backupURL {
                ShareLink("Save the backup file", item: url)
            } else {
                Button("Create a backup file") { backupURL = Backup.makeFile() }
            }
            Button("Restore from a backup file") { importing = true }
            if let url = csvURL {
                ShareLink("Save the spreadsheet", item: url)
            } else {
                Button("Export days as a spreadsheet (CSV)") { csvURL = Backup.makeCSV() }
            }
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(Theme.accent) }
        } header: { Text("Backup and export") } footer: {
            Text("The backup holds everything: bracelet history, logs, sessions and routes. Save it to iCloud Drive or Files now and then; on a new phone, install the app and restore from it. Restoring replaces what is in the app.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result {
                message = Backup.restore(from: url) ? "Backup restored." : "That file is not a Leith Bracelet backup."
            }
        }
    }
}
