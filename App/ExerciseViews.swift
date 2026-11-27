import SwiftData
import SwiftUI
import TrainingCore

struct ExercisesListView: View {
    @Query private var exercises: [Exercise]

    private var active: [Exercise] {
        exercises
            .filter { !$0.archived && $0.group?.archived != true }
            .sorted { ($0.group?.order ?? 0, $0.order) < ($1.group?.order ?? 0, $1.order) }
    }

    var body: some View {
        List {
            if active.isEmpty {
                Text("Упражнений пока нет").foregroundStyle(.secondary)
            }
            ForEach(active) { exercise in
                NavigationLink {
                    ExerciseDetailView(exercise: exercise)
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
        .navigationTitle("Упражнения")
    }
}

struct ExerciseDetailView: View {
    @Environment(\.modelContext) private var context
    @Bindable var exercise: Exercise
    @State private var confirmArchive = false
    @State private var goalText = ""
    @State private var stepUpText = ""
    @State private var stepTexts = ["", "", ""]
    @Query(filter: #Predicate<ExerciseGroup> { !$0.archived }, sort: \ExerciseGroup.order) private var groups: [ExerciseGroup]

    private var service: TrainingService { TrainingService(context: context) }
    private var isBase: Bool { exercise.group?.kind == .base }
    private var sameKindGroups: [ExerciseGroup] { groups.filter { $0.kind == exercise.group?.kind } }

    var body: some View {
        List {
            Section("Упражнение") {
                TextField("Название", text: $exercise.name)
                if sameKindGroups.count > 1 {
                    Picker("Группа", selection: Binding(
                        get: { exercise.group?.id ?? UUID() },
                        set: { id in
                            if let target = sameKindGroups.first(where: { $0.id == id }) {
                                try? service.moveExercise(exercise, to: target)
                            }
                        })) {
                        ForEach(sameKindGroups) { group in
                            Text(group.name).tag(group.id)
                        }
                    }
                }
                Toggle("На паузе (травма)", isOn: Binding(
                    get: { exercise.paused },
                    set: { try? service.setPaused(exercise, $0) }))
            }

            if isBase {
                Section("Цель и шаги") {
                    LabeledContent("Цель") {
                        TextField("кг", text: $goalText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .onSubmit { if let value = parseDecimal(goalText) { service.setGoal(exercise, goal: value) } }
                    }
                    LabeledContent("Шаг прибавки") {
                        TextField("кг", text: $stepUpText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    ForEach(0..<3, id: \.self) { index in
                        LabeledContent("Период \(index + 1) (\(periodWeightText(index)) кг)") {
                            TextField("кг", text: $stepTexts[index])
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    Button("Применить цель и шаги") { applyGoalAndSteps() }
                    NavigationLink("Периоды и история") {
                        PeriodsView(exercise: exercise)
                    }
                }
            }

            Section {
                if exercise.archived {
                    Button("Вернуть из архива") { service.setExerciseArchived(exercise, false) }
                } else {
                    Button("Архивировать", role: .destructive) { confirmArchive = true }
                }
            }
        }
        .navigationTitle(exercise.name)
        .keyboardDismissible()
        .onAppear(perform: loadFields)
        .alert("Архивировать упражнение?", isPresented: $confirmArchive) {
            Button("Архивировать", role: .destructive) { try? service.archiveExercise(exercise) }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("История и статистика сохранятся.")
        }
    }

    private func loadFields() {
        goalText = decimalText(exercise.goal)
        stepUpText = decimalText(exercise.stepUp)
        for index in 0..<3 where index < exercise.steps.count {
            stepTexts[index] = decimalText(exercise.steps[index])
        }
    }

    /// Вес периода = цель + смещение (смещение отрицательное, например −10).
    private func periodWeightText(_ index: Int) -> String {
        let goal = parseDecimal(goalText) ?? exercise.goal
        let fallback = exercise.steps.indices.contains(index) ? exercise.steps[index] : 0
        let step = parseDecimal(stepTexts[index]) ?? fallback
        return decimalText(goal + step)
    }

    private func applyGoalAndSteps() {
        let steps = stepTexts.compactMap(parseDecimal)
        guard steps.count == 3 else { return }
        service.setSteps(exercise, steps: steps, stepUp: parseDecimal(stepUpText))
        if let goal = parseDecimal(goalText) {
            service.setGoal(exercise, goal: goal)
        }
    }
}

struct PeriodsView: View {
    @Environment(\.modelContext) private var context
    @Bindable var exercise: Exercise
    @Query private var records: [CycleRecord]

    private var history: [CycleRecord] {
        records.filter { $0.exerciseID == exercise.id }.sorted { $0.cycleNumber > $1.cycleNumber }
    }

    var body: some View {
        List {
            Section("Текущий период") {
                LabeledContent("Цикл", value: "\(exercise.cycleNumber)")
                LabeledContent("Период", value: "\(exercise.period)")
                LabeledContent("Цель", value: "\(decimalText(exercise.goal)) кг")
                Text(exercise.periodStatusText)
                    .foregroundStyle(.secondary)
            }

            Section("Веса периодов") {
                ForEach(PeriodRules.periods, id: \.self) { period in
                    WeightRow(exercise: exercise, period: period)
                }
            }

            Section("История циклов") {
                if history.isEmpty {
                    Text("Пока нет завершённых циклов").foregroundStyle(.secondary)
                }
                ForEach(history) { record in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Цикл \(record.cycleNumber): цель \(decimalText(record.goal)) кг")
                            .font(.headline)
                        Text("Веса: " + record.weights.map { decimalText($0) }.joined(separator: " / "))
                            .font(.caption)
                        ForEach(record.periodResults, id: \.period) { result in
                            Text("Период \(result.period): повторы \(result.reps.map(String.init).joined(separator: ", "))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Периоды")
    }
}

struct WeightRow: View {
    @Environment(\.modelContext) private var context
    @Bindable var exercise: Exercise
    let period: Int
    @State private var text = ""

    var body: some View {
        let range = PeriodRules.repsRange(period: period)
        VStack(alignment: .leading) {
            HStack {
                Text("Период \(period)")
                Text("\(range.lowerBound)–\(range.upperBound) повт.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                TextField("кг", text: $text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 100)
                    .onSubmit {
                        if let value = parseDecimal(text) {
                            TrainingService(context: context).setWeight(exercise, period: period, weight: value)
                        }
                    }
            }
            if exercise.manual[period - 1] {
                Text("вручную")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .onAppear { text = decimalText(exercise.weights[period - 1]) }
    }
}
