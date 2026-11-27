import SwiftData
import SwiftUI
import TrainingCore

struct GroupsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \ExerciseGroup.order) private var groups: [ExerciseGroup]
    @State private var showAddGroup = false

    private var active: [ExerciseGroup] { groups.filter { !$0.archived } }

    var body: some View {
        List {
            ForEach(active) { group in
                NavigationLink {
                    GroupDetailView(group: group)
                } label: {
                    VStack(alignment: .leading) {
                        Text(group.name)
                        Text(group.kind == .base ? "базовая, цикл \(group.cycleNumber), период \(group.period)" : "вспомогательная")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onMove { indices, destination in
                var reordered = active
                reordered.move(fromOffsets: indices, toOffset: destination)
                for (index, group) in reordered.enumerated() {
                    group.order = index
                }
            }

            Section {
                NavigationLink {
                    ArchivedListView()
                } label: {
                    Label("Архив", systemImage: "archivebox")
                }
            }
        }
        .navigationTitle("Группы")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                EditButton()
                Button {
                    showAddGroup = true
                } label: {
                    Label("Добавить группу", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showAddGroup) {
            AddGroupSheet()
        }
    }
}

struct AddGroupSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind: GroupKind = .base

    var body: some View {
        NavigationStack {
            Form {
                TextField("Название (ноги, грудь…)", text: $name)
                Picker("Тип", selection: $kind) {
                    Text("Базовая (с периодами)").tag(GroupKind.base)
                    Text("Вспомогательная").tag(GroupKind.auxiliary)
                }
            }
            .navigationTitle("Новая группа")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить") {
                        try? TrainingService(context: context).createGroup(name: name.trimmingCharacters(in: .whitespaces), kind: kind)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct GroupDetailView: View {
    @Environment(\.modelContext) private var context
    @Bindable var group: ExerciseGroup
    @Query(sort: \Exercise.order) private var allExercises: [Exercise]
    @State private var showAddExercise = false
    @State private var showReset = false
    @State private var confirmArchive = false
    @State private var confirmFinishPeriod = false

    private var service: TrainingService { TrainingService(context: context) }
    private var activeExercises: [Exercise] {
        allExercises.filter { $0.group?.id == group.id && !$0.archived }
    }
    private var cycleExercises: [Exercise] {
        service.activeCycleExercises(of: group)
    }

    var body: some View {
        List {
            Section("Группа") {
                TextField("Название", text: $group.name)
                Picker("Тип", selection: Binding(get: { group.kind }, set: { group.kind = $0 })) {
                    Text("Базовая").tag(GroupKind.base)
                    Text("Вспомогательная").tag(GroupKind.auxiliary)
                }
                if group.kind == .base {
                    LabeledContent("Цикл", value: "\(group.cycleNumber)")
                    LabeledContent("Период", value: "\(group.period)")
                }
            }

            if group.kind == .base {
                Section("Период \(group.period): закрыто \(cycleExercises.filter(\.closed).count) из \(cycleExercises.count)") {
                    ForEach(cycleExercises) { exercise in
                        HStack {
                            Text(exercise.name)
                            Spacer()
                            Image(systemName: exercise.closed ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(exercise.closed ? .green : .secondary)
                        }
                    }
                    if cycleExercises.isEmpty {
                        Text("Нет упражнений в цикле").foregroundStyle(.secondary)
                    }
                    Button("Завершить период") { confirmFinishPeriod = true }
                        .disabled(cycleExercises.isEmpty)
                }
            }

            Section("Упражнения") {
                ForEach(activeExercises) { exercise in
                    NavigationLink {
                        ExerciseDetailView(exercise: exercise)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(exercise.name)
                            if group.kind == .base {
                                Text(exercise.periodStatusText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onMove { indices, destination in
                    var reordered = activeExercises
                    reordered.move(fromOffsets: indices, toOffset: destination)
                    for (index, exercise) in reordered.enumerated() {
                        exercise.order = index
                    }
                }
                Button {
                    showAddExercise = true
                } label: {
                    Label("Добавить упражнение", systemImage: "plus")
                }
            }

            Section {
                if group.kind == .base {
                    Button("Сбросить группу на период 1") { showReset = true }
                }
                Button("Архивировать группу", role: .destructive) { confirmArchive = true }
            }
        }
        .navigationTitle(group.name)
        .keyboardDismissible()
        .toolbar {
            EditButton()
        }
        .alert("Завершить период?", isPresented: $confirmFinishPeriod) {
            Button("Завершить") { service.finishPeriod(group) }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Группа перейдёт к периоду \(group.period + 1) (или к новому циклу после периода 3), даже если не все упражнения засчитаны.")
        }
        .sheet(isPresented: $showAddExercise) {
            AddExerciseSheet(group: group)
        }
        .sheet(isPresented: $showReset) {
            ResetGroupSheet(group: group)
        }
        .alert("Архивировать группу?", isPresented: $confirmArchive) {
            Button("Архивировать", role: .destructive) {
                service.archiveGroup(group)
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Вместе с группой будут архивированы все её упражнения. История сохранится.")
        }
    }
}

struct AddExerciseSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let group: ExerciseGroup
    @State private var name = ""
    @State private var goal: Decimal?
    @State private var stepUp: Decimal?
    @State private var goalText = ""
    @State private var stepText = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Название", text: $name)
                if group.kind == .base {
                    TextField("Цель, кг (вес периода 4)", text: $goalText)
                        .keyboardType(.decimalPad)
                        .onChange(of: goalText) { _, value in goal = parseDecimal(value) }
                    TextField("Шаг прибавки, кг (необязательно)", text: $stepText)
                        .keyboardType(.decimalPad)
                        .onChange(of: stepText) { _, value in stepUp = parseDecimal(value) }
                }
            }
            .navigationTitle("Упражнение")
            .keyboardDismissible()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить") {
                        try? TrainingService(context: context).createExercise(
                            name: name.trimmingCharacters(in: .whitespaces), in: group,
                            goal: goal, stepUp: stepUp)
                        try? context.save()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct ResetGroupSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let group: ExerciseGroup
    @State private var keepGoal: [UUID: Bool] = [:]
    @State private var newGoalText: [UUID: String] = [:]

    private var exercises: [Exercise] {
        TrainingService(context: context).activeCycleExercises(of: group)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Для каждого упражнения") {
                    ForEach(exercises) { exercise in
                        VStack(alignment: .leading) {
                            Text(exercise.name)
                            Picker("Цель", selection: Binding(
                                get: { keepGoal[exercise.id] ?? true },
                                set: { keepGoal[exercise.id] = $0 })) {
                                Text("Оставить \(decimalText(exercise.goal)) кг").tag(true)
                                Text("Ввести новую").tag(false)
                            }
                            .pickerStyle(.segmented)
                            if keepGoal[exercise.id] == false {
                                TextField("Новая цель, кг", text: Binding(
                                    get: { newGoalText[exercise.id] ?? "" },
                                    set: { newGoalText[exercise.id] = $0 }))
                                    .keyboardType(.decimalPad)
                            }
                        }
                    }
                }
                Section {
                    Text("Предыдущий цикл уходит в историю. Веса периодов пересчитываются только для упражнений с новой целью.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Сброс группы")
            .keyboardDismissible()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сбросить") {
                        var goals: [UUID: Decimal] = [:]
                        for exercise in exercises where keepGoal[exercise.id] == false {
                            if let value = parseDecimal(newGoalText[exercise.id] ?? "") {
                                goals[exercise.id] = value
                            }
                        }
                        TrainingService(context: context).resetGroup(group, newGoals: goals)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct ArchivedListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \ExerciseGroup.order) private var groups: [ExerciseGroup]

    var body: some View {
        let archivedGroups = groups.filter(\.archived)
        let archivedExercises = groups.flatMap(\.exercises).filter { $0.archived && $0.group?.archived != true }
        List {
            Section("Группы") {
                if archivedGroups.isEmpty { Text("Пусто").foregroundStyle(.secondary) }
                ForEach(archivedGroups) { group in
                    HStack {
                        Text(group.name)
                        Spacer()
                        Button("Вернуть") { TrainingService(context: context).setGroupArchived(group, false) }
                    }
                }
            }
            Section("Упражнения") {
                if archivedExercises.isEmpty { Text("Пусто").foregroundStyle(.secondary) }
                ForEach(archivedExercises) { exercise in
                    HStack {
                        Text(exercise.name)
                        Spacer()
                        Button("Вернуть") { TrainingService(context: context).setExerciseArchived(exercise, false) }
                    }
                }
            }
        }
        .navigationTitle("Архив")
    }
}
