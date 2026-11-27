import SwiftData
import SwiftUI
import TrainingCore

struct WorkoutScreen: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var workout: Workout
    @State private var showErrors = false
    @State private var incompleteIDs: Set<UUID> = []
    @State private var showAddExercise = false
    @State private var confirmArchive = false
    @State private var errorMessage: String?

    private var service: TrainingService { TrainingService(context: context) }

    var body: some View {
        List {
            Section {
                Text(workoutDateText(workout.date))
                    .foregroundStyle(.secondary)
            }

            ForEach(workout.sortedEntries) { entry in
                Section {
                    ForEach(entry.sortedSets) { set in
                        SetRow(set: set, highlight: showErrors && incompleteIDs.contains(set.id))
                            .swipeActions {
                                Button(role: .destructive) {
                                    service.removeSet(set)
                                } label: {
                                    Label("Удалить", systemImage: "trash")
                                }
                            }
                    }
                    Button {
                        service.addSet(to: entry)
                    } label: {
                        Label("Добавить подход", systemImage: "plus")
                    }
                } header: {
                    entryHeader(entry)
                }
            }

            Section {
                Button {
                    showAddExercise = true
                } label: {
                    Label("Добавить упражнение", systemImage: "plus.circle")
                }
            }

            Section("Комментарий") {
                TextField("Как прошло, что болело…", text: $workout.comment, axis: .vertical)
                    .lineLimit(2...6)
            }
        }
        .navigationTitle("Тренировка")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Архивировать", role: .destructive) { confirmArchive = true }
                Spacer()
                Button("Сохранить") { save() }
                Button("Завершить") { finish() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .sheet(isPresented: $showAddExercise) {
            AddExerciseToWorkoutSheet(workout: workout)
        }
        .alert("Архивировать тренировку?", isPresented: $confirmArchive) {
            Button("Архивировать", role: .destructive) { archive() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Тренировка не войдёт в статистику и периоды. Вернуть в работу нельзя.")
        }
        .alert("Ошибка", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("ОК", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    @ViewBuilder
    private func entryHeader(_ entry: WorkoutEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.exerciseName)
                .font(.headline)
                .textCase(nil)
            if let hint = Formatting.hint(for: entry) {
                Text("(\(hint))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textCase(nil)
            }
        }
        .contextMenu {
            Button(role: .destructive) {
                service.removeEntry(entry)
            } label: {
                Label("Убрать из тренировки", systemImage: "minus.circle")
            }
        }
    }

    private func save() {
        do {
            try service.save()
        } catch {
            errorMessage = "Не удалось сохранить: \(error)"
        }
    }

    private func finish() {
        do {
            try service.finish(workout)
            try service.save()
            dismiss()
        } catch TrainingError.incompleteSets(let ids) {
            incompleteIDs = Set(ids)
            showErrors = true
            errorMessage = "Заполните вес и повторы во всех подходах. Незаполненные подходы подсвечены."
        } catch {
            errorMessage = "Не удалось завершить: \(error)"
        }
    }

    private func archive() {
        do {
            try service.archiveWorkout(workout)
            try service.save()
            dismiss()
        } catch {
            errorMessage = "Не удалось архивировать: \(error)"
        }
    }
}

struct SetRow: View {
    @Bindable var set: SetEntry
    let highlight: Bool

    var body: some View {
        HStack {
            Menu {
                Picker("Тип", selection: Binding(get: { set.kind }, set: { set.kind = $0 })) {
                    Text("разминочный").tag(SetKind.warmup)
                    Text("рабочий").tag(SetKind.working)
                }
            } label: {
                Text(set.kind == .warmup ? "разм." : "раб.")
                    .font(.subheadline.bold())
                    .frame(width: 56, alignment: .leading)
            }
            DecimalField(title: "вес, кг", value: $set.weight)
            Text("×")
                .foregroundStyle(.secondary)
            TextField("повт.", value: $set.reps, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 70)
        }
        .listRowBackground(highlight ? Color.red.opacity(0.25) : nil)
    }
}

struct AddExerciseToWorkoutSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var workout: Workout
    @Query private var exercises: [Exercise]

    private var available: [Exercise] {
        exercises
            .filter { !$0.archived && $0.group?.archived != true }
            .filter { exercise in !workout.entries.contains { $0.exerciseID == exercise.id } }
            .sorted { ($0.group?.order ?? 0, $0.order) < ($1.group?.order ?? 0, $1.order) }
    }

    var body: some View {
        NavigationStack {
            List {
                if available.isEmpty {
                    Text("Нет доступных упражнений")
                        .foregroundStyle(.secondary)
                }
                ForEach(available) { exercise in
                    Button {
                        try? TrainingService(context: context).addExercise(exercise, to: workout)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading) {
                            Text(exercise.name)
                            Text(exercise.group?.name ?? "")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Упражнение")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
            }
        }
    }
}

struct WorkoutDetailView: View {
    let workout: Workout

    var body: some View {
        List {
            Section {
                Text(workoutDateText(workout.date))
                    .foregroundStyle(.secondary)
                if workout.status == .archived {
                    Label("Архив", systemImage: "archivebox")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(workout.sortedEntries) { entry in
                Section {
                    ForEach(entry.sortedSets) { set in
                        HStack {
                            Text(set.kind.title)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(width: 110, alignment: .leading)
                            Text("\(decimalText(set.weight)) кг × \(set.reps ?? 0)")
                            Spacer()
                        }
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.exerciseName).font(.headline).textCase(nil)
                        if let credit = entry.credit {
                            Text(credit == .passed ? "засчитано" : "не засчитано")
                                .font(.caption)
                                .textCase(nil)
                        }
                    }
                }
            }
            if !workout.comment.isEmpty {
                Section("Комментарий") {
                    Text(workout.comment)
                }
            }
        }
        .navigationTitle("Тренировка")
        .navigationBarTitleDisplayMode(.inline)
    }
}
