import SwiftUI
import MapKit

struct Chips: View {
    let options: [String]
    @Binding var selected: [String]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
            ForEach(options, id: \.self) { option in
                let on = selected.contains(option)
                Button {
                    if on { selected.removeAll { $0 == option } } else { selected.append(option) }
                } label: {
                    Text(option).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(on ? Color.black : Color.primary)
                        .background(on ? Theme.accent : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct TrainingView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var ble: BLEManager
    @ObservedObject var tracker = LocationTracker.shared
    @State private var showAdd = false

    private func begin(_ sport: Sport, _ kind: String?) {
        store.startLive(sport, kind: kind)
        if sport == .running || sport == .walking { tracker.start() }
    }

    private func tile(_ sport: Sport) -> some View {
        VStack(spacing: 6) {
            Image(systemName: sport.symbol).font(.title2).foregroundStyle(Theme.accent)
            Text(sport.label).font(.caption.bold())
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .panel(radius: 16)
    }

    private var starter: some View {
        Card(title: "Start a session now", symbol: "play.fill") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(Sport.allCases) { sport in
                    if sport == .padel || sport == .football {
                        Menu {
                            Button("Training") { begin(sport, "Training") }
                            Button("Match") { begin(sport, "Match") }
                            Button("Friendly game") { begin(sport, "Friendly game") }
                        } label: { tile(sport) }
                        .buttonStyle(.plain)
                    } else {
                        Button { begin(sport, nil) } label: { tile(sport) }.buttonStyle(.plain)
                    }
                }
            }
            Footnote("Runs and walks record your route by GPS automatically. Every session gets a report from the bracelet's heart rate and steps after it ends.")
        }
    }

    private func live(_ w: Workout) -> some View {
        Card(title: "\(w.sport.label) in progress", symbol: w.sport.symbol) {
            TimelineView(.periodic(from: Date(), by: 1)) { context in
                let secs = max(0, Int(context.date.timeIntervalSince(w.start)))
                Text(String(format: "%02d:%02d:%02d", secs / 3600, secs / 60 % 60, secs % 60))
                    .font(.system(size: 52, weight: .bold, design: .rounded)).monospacedDigit()
                    .frame(maxWidth: .infinity)
            }
            if tracker.tracking {
                Row("GPS distance", String(format: "%.2f km", tracker.distanceM(on: Date()) / 1000))
            }
            if let kind = w.kind { Row("Type", kind) }
            BigButton(title: "End session", symbol: "stop.fill", color: .red) {
                if tracker.tracking { tracker.stop() }
                _ = store.endLive()
                ble.sync()
            }
            NavigationLink { WorkoutDetail(id: w.id) } label: {
                Label(w.sport == .padel ? "Open today's drills and details" : "Open session details", systemImage: "chevron.right").font(.subheadline.bold())
            }
            Footnote("Ending syncs the bracelet so the report can use the heart rate recorded during the session.")
        }
    }

    var body: some View {
        Group {
            Screen("Training") {
                if let w = store.liveWorkout {
                    live(w)
                    if w.sport == .gym { GymLog(id: w.id) }
                } else {
                    starter
                }

                NavigationLink { PadelSettingsView() } label: {
                    HStack {
                        Label("Padel level \(String(format: "%g", store.settings.padelLevel)), \(Padel.levelName(store.settings.padelLevel))", systemImage: "tennis.racket")
                            .font(.subheadline.bold())
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                    .padding().panel(radius: 16)
                }
                .buttonStyle(.plain)

                BigButton(title: "Plan a session for later", symbol: "calendar.badge.plus") { showAdd = true }

                Card(title: "Sessions", symbol: "list.bullet") {
                    if store.workouts.isEmpty {
                        Text("No sessions yet.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(store.workouts.filter { $0.live != true }) { w in
                        NavigationLink { WorkoutDetail(id: w.id) } label: {
                            HStack {
                                Image(systemName: w.sport.symbol).frame(width: 32).foregroundStyle(Theme.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(w.sport.label + (w.kind.map { " · \($0)" } ?? "")).font(.subheadline.bold())
                                    Text("\(w.start.formatted(date: .abbreviated, time: .shortened)) · \(w.durationMin) min")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(w.done ? "Report" : "Planned").font(.caption.bold())
                                    .foregroundStyle(w.done ? Theme.accent : Color.secondary)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .sheet(isPresented: $showAdd) { AddWorkoutView() }
    }
}

struct AddWorkoutView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var sport: Sport = .football
    @State private var kind = "Training"
    @State private var start = Date().addingTimeInterval(3 * 3600)
    @State private var duration = 90

    var body: some View {
        NavigationStack {
            Form {
                Picker("Sport", selection: $sport) {
                    ForEach(Sport.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
                if sport == .padel || sport == .football {
                    Picker("Type", selection: $kind) {
                        ForEach(["Training", "Match", "Friendly game"], id: \.self) { Text($0).tag($0) }
                    }
                }
                DatePicker("Start", selection: $start)
                Stepper("Duration: \(duration) min", value: $duration, in: 10...300, step: 5)
            }
            .navigationTitle("Plan a session")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var w = Workout(sport: sport, start: start, durationMin: duration, done: start < Date())
                        if sport == .padel || sport == .football { w.kind = kind }
                        store.addWorkout(w)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct PadelSettingsView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let level = store.settings.padelLevel
        Screen("Padel") {
            Hero(symbol: "tennis.racket", color: Theme.accent, value: String(format: "%g", level), unit: "level", caption: Padel.levelName(level))
            Card(title: "Your level", symbol: "slider.horizontal.3") {
                Stepper("Level \(String(format: "%g", level)) on the 1 to 7 scale", value: $store.settings.padelLevel, in: 1...7, step: 0.5)
                Picker("Side", selection: $store.settings.padelSide) {
                    Text("Right").tag("Right")
                    Text("Left").tag("Left")
                }
                .pickerStyle(.segmented)
                Footnote("Use the level your club or booking app gives you. Drills and success targets adapt to it.")
            }
            Card(title: "What you want to improve", symbol: "scope") {
                Chips(options: Padel.areas, selected: $store.settings.padelFocus)
            }
            ForEach(store.settings.padelFocus, id: \.self) { area in
                let d = Padel.drill(area, level: level)
                Card(title: area, symbol: "figure.tennis") {
                    Text(d.work).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    Label(d.success, systemImage: "checkmark.seal.fill").font(.subheadline.bold())
                        .foregroundStyle(Theme.accent).fixedSize(horizontal: false, vertical: true)
                }
            }
            Footnote("General coaching guidance for your level. The app cannot see your strokes; a coach watching you play will always judge technique better.")
        }
    }
}

struct WorkoutDetail: View {
    let id: UUID
    @EnvironmentObject var store: Store
    @EnvironmentObject var band: BandData
    @EnvironmentObject var ble: BLEManager
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var tracker = LocationTracker.shared
    private var workout: Binding<Workout> {
        Binding(
            get: { store.workouts.first { $0.id == id } ?? Workout(sport: .gym, start: Date(), durationMin: 0) },
            set: { new in if let i = store.workouts.firstIndex(where: { $0.id == id }) { store.workouts[i] = new } }
        )
    }

    private func reportCard(_ w: Workout) -> some View {
        let r = SessionReport(w, store: store, band: band, tracker: tracker)
        return VStack(spacing: 16) {
            HStack(spacing: 18) {
                Ring(value: Double(r.score ?? 0) / 100, text: r.score.map { "\($0)" } ?? "–", label: "Session score", size: 112, line: 11).frame(width: 124)
                VStack(alignment: .leading, spacing: 6) {
                    Text(r.loadLabel.isEmpty ? "No heart rate yet" : r.loadLabel).font(.title2.bold())
                    Text(r.load.map { "load \($0)" } ?? "sync the bracelet").foregroundStyle(.secondary)
                    if let t = r.typical { Text(t).font(.caption).foregroundStyle(.secondary) }
                    CalculatedBadge()
                }
                Spacer()
            }
            .padding().panel()

            StatGrid(stats: [
                Stat("Average heart rate", r.avgHR.map { "\($0) bpm" } ?? "–"),
                Stat("Highest heart rate", r.maxHR.map { "\($0) bpm" } ?? "–"),
                Stat("Steps", "\(r.steps)"),
                Stat("Distance", r.gpsKm > 0.05 ? String(format: "%.2f km GPS", r.gpsKm) : String(format: "%.2f km", r.bandKm)),
                Stat("Pace", r.paceMinPerKm.map { String(format: "%d:%02d /km", Int($0), Int(($0 - Double(Int($0))) * 60)) } ?? "–"),
                Stat("Duration", "\(w.durationMin) min"),
            ])

            if r.readings == 0 {
                BigButton(title: ble.syncing ? "Syncing…" : "Sync bracelet for heart rate", symbol: "arrow.triangle.2.circlepath", disabled: !ble.isBand || ble.syncing) { ble.sync() }
            } else {
                Footnote("Heart rate comes from the bracelet's 5-minute recordings (\(r.readings) readings in this session), so short bursts are smoothed out. Load weights each minute by its heart-rate zone.")
            }

            if !r.factors.isEmpty {
                Card(title: "What shaped your energy", symbol: "bolt.fill") {
                    ForEach(r.factors, id: \.self) { line in
                        Text("• " + line).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                    Footnote("From your sleep, water, caffeine and recovery before the session. Likely influences, not proof.")
                }
            }
            AdviceCard(title: "To improve next time", items: r.improve)
        }
    }

    private func feedback(_ w: Workout) -> some View {
        Card(title: "How did it go?", symbol: "hand.thumbsup.fill") {
            ScaleRow(title: "Energy during it", symbol: "bolt.fill", low: "empty", high: "strong", value: w.energy ?? 0) { workout.wrappedValue.energy = $0 }
            Stepper("Effort: \(w.effort ?? 5) out of 10", value: Binding(get: { w.effort ?? 5 }, set: { workout.wrappedValue.effort = $0 }), in: 1...10)
            if w.kind == "Match" || w.kind == "Friendly game" {
                TextField("Score, for example 6-4 6-3", text: Binding(get: { w.result ?? "" }, set: { workout.wrappedValue.result = $0 }))
                    .textFieldStyle(.roundedBorder)
                Picker("Result", selection: Binding(get: { w.won.map { $0 ? 1 : 2 } ?? 0 }, set: { workout.wrappedValue.won = $0 == 0 ? nil : $0 == 1 })) {
                    Text("Not set").tag(0)
                    Text("Won").tag(1)
                    Text("Lost").tag(2)
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private func padel(_ w: Workout) -> some View {
        let level = store.settings.padelLevel
        return Card(title: "Work on today", symbol: "figure.tennis") {
            ForEach(store.settings.padelFocus, id: \.self) { area in
                let d = Padel.drill(area, level: level)
                VStack(alignment: .leading, spacing: 4) {
                    Text(area).font(.subheadline.bold())
                    Text(d.work).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Label("Successful if: " + d.success, systemImage: "checkmark.seal.fill").font(.caption.bold())
                        .foregroundStyle(Theme.accent).fixedSize(horizontal: false, vertical: true)
                }
            }
            Footnote("For level \(String(format: "%g", level)) (\(Padel.levelName(level))). Change level and focus under Training, Padel level.")
        }
    }

    private func route(_ w: Workout) -> some View {
        let pts = tracker.points.filter { $0.t >= w.start.timeIntervalSince1970 && $0.t <= w.end.timeIntervalSince1970 }
        let coords = pts.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        return Card(title: "Route", symbol: "map.fill") {
            if coords.count > 1 {
                Map(initialPosition: .automatic) {
                    MapPolyline(coordinates: coords).stroke(.teal, lineWidth: 5)
                    if let first = coords.first { Marker("Start", coordinate: first).tint(.green) }
                    if let last = coords.last { Marker("Finish", coordinate: last).tint(.red) }
                }
                .frame(height: 320)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            } else {
                Text("No route was recorded. Start runs and walks with the Start button so GPS records them.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func details(_ w: Workout) -> some View {
        Card(title: "Details", symbol: "slider.horizontal.3") {
            DatePicker("Start", selection: workout.start)
            Stepper("Duration: \(w.durationMin) min", value: workout.durationMin, in: 0...400, step: 5)
            Toggle("Completed", isOn: workout.done)
            HStack {
                Text("Weight before (kg)")
                Spacer()
                TextField("kg", value: workout.preKg, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 80)
            }
            HStack {
                Text("Weight after (kg)")
                Spacer()
                TextField("kg", value: workout.postKg, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 80)
            }
            Stepper("Drunk during: \(w.fluidMl) ml", value: workout.fluidMl, in: 0...5000, step: 50)
            if let loss = w.fluidLossL {
                HStack { Text(String(format: "Fluid lost %.2f L, replace %.1f to %.1f L", loss, loss * 1.25, loss * 1.5)).font(.caption); EstimateBadge() }
            }
            Button("Delete session", role: .destructive) {
                store.removeWorkout(id)
                dismiss()
            }
        }
    }

    var body: some View {
        let w = workout.wrappedValue
        Screen(w.sport.label + (w.kind.map { " · \($0)" } ?? "")) {
            if w.done {
                reportCard(w)
                feedback(w)
            }
            if w.sport == .gym { GymLog(id: id) }
            if w.sport == .padel, w.kind == "Training" || !w.done { padel(w) }
            if w.sport == .running || w.sport == .walking { route(w) }
            details(w)
        }
    }
}


/// Gym session log: what you trained, every exercise, and what to beat next time.
struct GymLog: View {
    let id: UUID
    @EnvironmentObject var store: Store
    @State private var name = ""
    @State private var kg = 20.0
    @State private var reps = 8
    @State private var sets = 3

    private var workout: Workout { store.workouts.first { $0.id == id } ?? Workout(sport: .gym, start: Date(), durationMin: 0) }

    private func update(_ change: (inout Workout) -> Void) {
        guard let i = store.workouts.firstIndex(where: { $0.id == id }) else { return }
        var w = store.workouts[i]
        change(&w)
        store.workouts[i] = w
    }

    private func volume(_ lifts: [Lift]) -> Int { Int(lifts.reduce(0.0) { $0 + $1.kg * Double($1.reps * $1.sets) }) }

    /// The most recent earlier gym session that shares a muscle group with this one.
    private var previous: Workout? {
        let groups = Set(workout.focus ?? [])
        guard !groups.isEmpty else { return nil }
        return store.workouts
            .filter { $0.sport == .gym && $0.id != id && $0.start < workout.start && !($0.lifts ?? []).isEmpty }
            .filter { !groups.isDisjoint(with: Set($0.focus ?? [])) }
            .max { $0.start < $1.start }
    }

    private func history(_ exercise: String) -> [(Date, Lift)] {
        var out: [(Date, Lift)] = []
        for w in store.workouts where w.sport == .gym && w.id != id {
            for lift in w.lifts ?? [] where lift.name.caseInsensitiveCompare(exercise) == .orderedSame {
                out.append((w.start, lift))
            }
        }
        return Array(out.sorted { $0.0 > $1.0 }.prefix(4))
    }

    private var groupsCard: some View {
        Card(title: "What are you training today?", symbol: "dumbbell.fill") {
            Chips(options: Gym.groups, selected: Binding(get: { workout.focus ?? [] }, set: { new in update { $0.focus = new } }))
            if (workout.focus ?? []).isEmpty {
                Footnote("Tap one or more, for example Chest and Biceps. Exercise suggestions and your last session for them appear below.")
            }
        }
    }

    private func previousCard(_ last: Workout) -> some View {
        Card(title: "Last time: \(last.start.formatted(date: .abbreviated, time: .omitted))", symbol: "clock.arrow.circlepath") {
            ForEach(last.lifts ?? []) { lift in
                Button {
                    name = lift.name; kg = lift.kg; reps = lift.reps; sets = lift.sets
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lift.name).font(.subheadline.bold())
                            Text(String(format: "%g kg × %d × %d sets", lift.kg, lift.reps, lift.sets)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("Use").font(.caption.bold()).foregroundStyle(Theme.accent)
                    }
                }
                .buttonStyle(.plain)
            }
            Footnote("Tap an exercise to load it below, then beat it. Total volume that day: \(volume(last.lifts ?? [])) kg.")
        }
    }

    private var todayCard: some View {
        let lifts = workout.lifts ?? []
        return Card(title: "Today's exercises", symbol: "list.number") {
            if lifts.isEmpty { Text("Nothing logged yet.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(lifts) { lift in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lift.name).font(.subheadline.bold())
                        Text(String(format: "%g kg × %d reps × %d sets · est. max %.0f kg", lift.kg, lift.reps, lift.sets, lift.oneRepMax))
                            .font(.caption).foregroundStyle(.secondary)
                        if let best = store.bestLift(lift.name, before: workout.start) {
                            if lift.oneRepMax > best.oneRepMax {
                                Label("New personal best", systemImage: "trophy.fill").font(.caption.bold()).foregroundStyle(Theme.accent)
                            }
                        } else {
                            Text("First time logged").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button { update { $0.lifts?.removeAll { $0.id == lift.id } } } label: { Image(systemName: "trash").frame(width: 40, height: 40) }
                        .tint(Color.red)
                }
            }
            if !lifts.isEmpty {
                Divider()
                Row("Total volume", "\(volume(lifts)) kg")
                if let last = previous {
                    let before = volume(last.lifts ?? [])
                    Row("Against last time", before > 0 ? "\(volume(lifts) >= before ? "+" : "")\((volume(lifts) - before) * 100 / before)%" : "–")
                }
            }
        }
    }

    private var addCard: some View {
        let suggestions = (workout.focus ?? []).flatMap { Gym.exercises[$0] ?? [] }
        let past = name.isEmpty ? [] : history(name)
        return Card(title: "Add an exercise", symbol: "plus.circle.fill") {
            if !suggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions, id: \.self) { option in
                            Button { name = option } label: {
                                Text(option).font(.caption.bold())
                                    .padding(.horizontal, 12).frame(minHeight: 36)
                                    .foregroundStyle(name == option ? Color.black : Color.primary)
                                    .background(name == option ? Theme.accent : Color.white.opacity(0.08), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            TextField("Exercise name", text: $name).textFieldStyle(.roundedBorder)
            if let best = store.bestLift(name, before: workout.start), !name.isEmpty {
                Label(Gym.suggestion(from: best), systemImage: "arrow.up.right.circle.fill")
                    .font(.caption.bold()).foregroundStyle(Theme.accent).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(past.enumerated()), id: \.offset) { _, item in
                Text("\(item.0.formatted(date: .abbreviated, time: .omitted)): " + String(format: "%g kg × %d × %d", item.1.kg, item.1.reps, item.1.sets))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Stepper("Weight: \(String(format: "%g", kg)) kg", value: $kg, in: 0...400, step: 2.5)
            Stepper("Reps: \(reps)", value: $reps, in: 1...50)
            Stepper("Sets: \(sets)", value: $sets, in: 1...12)
            BigButton(title: "Add to today", symbol: "plus", disabled: name.trimmingCharacters(in: .whitespaces).isEmpty) {
                let lift = Lift(name: name.trimmingCharacters(in: .whitespaces), kg: kg, reps: reps, sets: sets)
                update { $0.lifts = ($0.lifts ?? []) + [lift] }
                name = ""
            }
            Footnote("Enter your best set for each exercise (use 0 kg for bodyweight). Next time the app shows it and what to aim for: one more rep until 12, then 2.5 kg more. Estimated max uses the Epley formula.")
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            groupsCard
            if let last = previous { previousCard(last) }
            todayCard
            addCard
        }
    }
}
