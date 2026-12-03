import SwiftUI

struct TrainingView: View {
    @EnvironmentObject var store: Store
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            List {
                if store.workouts.isEmpty {
                    Text("Plan a session to get hydration, fuelling and creatine reminders around it.")
                        .foregroundStyle(.secondary)
                }
                ForEach($store.workouts) { $w in
                    NavigationLink {
                        WorkoutDetail(workout: $w)
                    } label: {
                        HStack {
                            Image(systemName: w.sport.symbol).frame(width: 30)
                            VStack(alignment: .leading) {
                                Text(w.sport.label).font(.headline)
                                Text("\(w.start.formatted(date: .abbreviated, time: .shortened)) · \(w.durationMin) min")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if w.done { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                        }
                    }
                    .swipeActions { Button("Delete", role: .destructive) { store.removeWorkout(w.id) } }
                }
            }
            .navigationTitle("Training")
            .toolbar { Button { showAdd = true } label: { Image(systemName: "plus") } }
            .sheet(isPresented: $showAdd) { AddWorkoutView() }
        }
    }
}

struct AddWorkoutView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var sport: Sport = .football
    @State private var start = Date().addingTimeInterval(3 * 3600)
    @State private var duration = 90

    var body: some View {
        NavigationStack {
            Form {
                Picker("Sport", selection: $sport) {
                    ForEach(Sport.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
                DatePicker("Start", selection: $start)
                Stepper("Duration: \(duration) min", value: $duration, in: 10...300, step: 5)
            }
            .navigationTitle("New session")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.addWorkout(Workout(sport: sport, start: start, durationMin: duration, done: start < Date()))
                        dismiss()
                    }
                }
            }
        }
    }
}

struct WorkoutDetail: View {
    @Binding var workout: Workout

    var body: some View {
        Form {
            Section {
                Picker("Sport", selection: $workout.sport) {
                    ForEach(Sport.allCases) { Text($0.label).tag($0) }
                }
                DatePicker("Start", selection: $workout.start)
                Stepper("Duration: \(workout.durationMin) min", value: $workout.durationMin, in: 10...300, step: 5)
                Toggle("Completed", isOn: $workout.done)
            }
            Section {
                HStack {
                    Text("Weight before (kg)")
                    Spacer()
                    TextField("kg", value: $workout.preKg, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                }
                HStack {
                    Text("Weight after (kg)")
                    Spacer()
                    TextField("kg", value: $workout.postKg, format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                }
                Stepper("Drunk during: \(workout.fluidMl) ml", value: $workout.fluidMl, in: 0...5000, step: 50)
            } header: { Text("Fluid loss") } footer: {
                Text("Weigh yourself with the same clothing, towelled dry, right before and right after.")
            }
            if let loss = workout.fluidLossL, let rate = workout.sweatRateLPerH {
                Section {
                    LabeledContent("Fluid lost", value: String(format: "%.2f L", loss))
                    LabeledContent("Sweat rate", value: String(format: "%.2f L/h", rate))
                    LabeledContent("To replace", value: String(format: "%.1f to %.1f L", loss * 1.25, loss * 1.5))
                } header: { HStack { Text("Result"); EstimateBadge() } } footer: {
                    Text("Calculated as weight lost plus fluid drunk. It ignores urine, food and sweat trapped in clothing, so it is a rough figure, not a measurement.")
                }
            }
        }
        .navigationTitle(workout.sport.label)
    }
}
