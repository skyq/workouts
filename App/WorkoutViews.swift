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
    @State private var replacingEntry: WorkoutEntry?
    @State private var removingEntry: WorkoutEntry?
    @State private var removingSet: SetEntry?
    @State private var collapsedEntryIDs: Set<UUID> = []
    @State private var showCalendar = false
    @State private var confirmArchive = false
    @State private var confirmFinish = false
    @State private var errorMessage: String?

    private var service: TrainingService { TrainingService(context: context) }

    var body: some View {
        List {
            Section {
                Button {
                    showCalendar.toggle()
                } label: {
                    LabeledContent("Дата") {
                        Text(workoutDateText(workout.date))
                    }
                }
                if showCalendar {
                    DatePicker("Дата", selection: Binding(
                        get: { workout.date },
                        set: {
                            workout.date = Calendar.current.startOfDay(for: $0)
                            showCalendar = false
                        }),
                        displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .environment(\.locale, Locale(identifier: "ru_RU"))
                        .labelsHidden()
                }
            }

            ForEach(workout.sortedEntries) { entry in
                Section {
                    if !collapsedEntryIDs.contains(entry.id) {
                        ForEach(entry.sortedSets) { set in
                            SetRow(set: set, planWeight: entry.isPeriodic ? entry.weightSnapshot : nil,
                                   highlight: showErrors && incompleteIDs.contains(set.id))
                                .swipeActions {
                                Button(role: .destructive) {
                                    requestRemoveSet(set)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .accessibilityLabel("Удалить")
                            }
                        }
                        Button {
                            service.addSet(to: entry)
                        } label: {
                            Label("Добавить подход", systemImage: "plus")
                        }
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
        .keyboardDismissible()
        .onAppear {
            collapsedEntryIDs = Set(workout.sortedEntries.map(\.id))
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Сохранить") {
                    save()
                    if errorMessage == nil { dismiss() }
                }
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Архивировать", role: .destructive) { confirmArchive = true }
                Spacer()
                Button("Завершить") { confirmFinish = true }
                    .buttonStyle(.borderedProminent)
            }
        }
        .sheet(isPresented: $showAddExercise) {
            AddExerciseToWorkoutSheet(workout: workout)
        }
        .sheet(item: $replacingEntry) { entry in
            ReplaceExerciseSheet(workout: workout, entry: entry)
        }
        .alert("Удалить упражнение?", isPresented: Binding(get: { removingEntry != nil }, set: { if !$0 { removingEntry = nil } })) {
            Button("Да", role: .destructive) {
                if let entry = removingEntry { service.removeEntry(entry) }
                removingEntry = nil
            }
            Button("Нет", role: .cancel) { removingEntry = nil }
        } message: {
            Text("В упражнении есть подходы. Они будут удалены вместе с ним.")
        }
        .alert("Удалить подход?", isPresented: Binding(get: { removingSet != nil }, set: { if !$0 { removingSet = nil } })) {
            Button("Да", role: .destructive) {
                if let set = removingSet { service.removeSet(set) }
                removingSet = nil
            }
            Button("Нет", role: .cancel) { removingSet = nil }
        } message: {
            Text("В подходе есть вес или повторы. Они будут удалены.")
        }
        .alert("Завершить тренировку?", isPresented: $confirmFinish) {
            Button("Завершить") { finish() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Тренировка сохранится в историю и попадёт в статистику и периоды.")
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
        HStack(alignment: .top) {
            Button {
                if collapsedEntryIDs.contains(entry.id) {
                    collapsedEntryIDs.remove(entry.id)
                } else {
                    collapsedEntryIDs.insert(entry.id)
                }
            } label: {
                Image(systemName: collapsedEntryIDs.contains(entry.id) ? "chevron.right" : "chevron.down")
            }
            .textCase(nil)
            .accessibilityLabel(collapsedEntryIDs.contains(entry.id) ? "Развернуть подходы" : "Свернуть подходы")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.exerciseName)
                        .font(.headline)
                    if entry.sets.filter({ $0.kind == .working && $0.weight != nil && $0.reps != nil }).count >= 2 {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .accessibilityLabel("Выполнено")
                    }
                }
                .textCase(nil)
                if !entry.isPeriodic {
                    Text(Formatting.lastResultText(for: entry))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                }
                if entry.isPeriodic {
                    Text(Formatting.planText(for: entry))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                }
            }
            Spacer()
            Button {
                replacingEntry = entry
            } label: {
                Text("✏️")
            }
            .textCase(nil)
            .font(.title3)
            .accessibilityLabel("Заменить упражнение")
            Button {
                requestRemove(entry)
            } label: {
                Text("✕")
            }
            .textCase(nil)
            .font(.title3)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Убрать упражнение из тренировки")
        }
        .contextMenu {
            Button {
                replacingEntry = entry
            } label: {
                Label("Заменить упражнение", systemImage: "arrow.triangle.2.circlepath")
            }
            Button(role: .destructive) {
                requestRemove(entry)
            } label: {
                Label("Убрать из тренировки", systemImage: "minus.circle")
            }
        }
    }

    private func requestRemoveSet(_ set: SetEntry) {
        if set.weight == nil && set.reps == nil {
            service.removeSet(set)
        } else {
            removingSet = set
        }
    }

    private func requestRemove(_ entry: WorkoutEntry) {
        if entry.sets.isEmpty {
            service.removeEntry(entry)
        } else {
            removingEntry = entry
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
    let planWeight: Decimal?
    let highlight: Bool

    var body: some View {
        HStack(spacing: 10) {
            Toggle(isOn: Binding(get: { set.kind == .working }, set: { isWorking in
                set.kind = isWorking ? .working : .warmup
                if isWorking, let planWeight { set.weight = planWeight }
            })) {
                Text("⚡️")
            }
            .toggleStyle(.switch)
            .fixedSize()
            .accessibilityLabel(set.kind.title)
            DecimalField(title: "вес, кг", value: $set.weight)
                .font(.title3)
            TextField("повт.", value: $set.reps, format: .number)
                .font(.title3)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
        }
        .padding(.vertical, 4)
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
            .sorted { ($0.group?.order ?? 0, $0.order) < ($1.group?.order ?? 0, $1.order) }
    }

    private func isAdded(_ exercise: Exercise) -> Bool {
        workout.entries.contains { $0.exerciseID == exercise.id }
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
                            Text(isAdded(exercise) ? "уже в тренировке" : (exercise.group?.name ?? ""))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(isAdded(exercise))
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

struct ReplaceExerciseSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var workout: Workout
    let entry: WorkoutEntry
    @Query private var exercises: [Exercise]

    private var available: [Exercise] {
        exercises
            .filter { !$0.archived && $0.group?.archived != true && $0.group?.name == entry.groupName }
            .filter { exercise in !workout.entries.contains { $0.exerciseID == exercise.id } }
            .sorted { $0.order < $1.order }
    }

    var body: some View {
        NavigationStack {
            List {
                if available.isEmpty {
                    Text("В группе «\(entry.groupName)» нет других упражнений")
                        .foregroundStyle(.secondary)
                }
                ForEach(available) { exercise in
                    Button(exercise.name) {
                        let service = TrainingService(context: context)
                        service.removeEntry(entry)
                        try? service.addExercise(exercise, to: workout)
                        dismiss()
                    }
                }
            }
            .navigationTitle("Заменить на")
            .navigationBarTitleDisplayMode(.inline)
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
