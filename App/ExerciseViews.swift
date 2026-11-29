import SwiftData
import SwiftUI
import TrainingCore

enum ExerciseSort: String, CaseIterable, Identifiable {
    case group = "По группе"
    case name = "По наименованию"

    var id: String { rawValue }
}

struct ExercisesListView: View {
    @Query private var exercises: [Exercise]
    @State private var sort: ExerciseSort = .group
    @State private var query = ""

    private var active: [Exercise] {
        let visible = exercises.filter {
            !$0.archived && $0.group?.archived != true
                && (query.isEmpty || $0.name.localizedStandardContains(query))
        }
        switch sort {
        case .group:
            return visible.sorted {
                switch ($0.group, $1.group) {
                case (nil, nil): return $0.name.localizedStandardCompare($1.name) == .orderedAscending
                case (nil, _): return false
                case (_, nil): return true
                case let (a?, b?): return (a.order, $0.order) < (b.order, $1.order)
                }
            }
        case .name:
            return visible.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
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
        .searchable(text: $query, prompt: "Поиск упражнения")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Сортировка", selection: $sort) {
                        ForEach(ExerciseSort.allCases) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Label("Сортировка", systemImage: "arrow.up.arrow.down")
                }
            }
        }
    }
}

struct ExerciseDetailView: View {
    @Environment(\.modelContext) private var context
    @Bindable var exercise: Exercise
    @State private var confirmArchive = false
    @State private var goalText = ""
    @State private var applied = false
    @State private var maxRows: [MaxWeightRow] = []
    @State private var totalTonnage: Decimal = 0
    @State private var stepUpText = ""
    @State private var stepTexts = ["", "", ""]
    @Query(filter: #Predicate<ExerciseGroup> { !$0.archived }, sort: \ExerciseGroup.order) private var groups: [ExerciseGroup]

    private var service: TrainingService { TrainingService(context: context) }
    private var isBase: Bool { exercise.group?.kind == .base }

    var body: some View {
        List {
            Section("Упражнение") {
                TextField("Название", text: $exercise.name)
                if !groups.isEmpty {
                    Picker("Группа", selection: Binding(
                        get: { exercise.group?.id ?? UUID() },
                        set: { id in
                            if let target = groups.first(where: { $0.id == id }) {
                                try? service.moveExercise(exercise, to: target)
                            }
                        })) {
                        ForEach(groups) { group in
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
                    Button("Применить цель и шаги") {
                        applyGoalAndSteps()
                        applied = true
                    }
                    if applied {
                        Label("Цель и шаги применены", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .transition(.opacity)
                    }
                    NavigationLink("Периоды и история") {
                        PeriodsView(exercise: exercise)
                    }
                }
            }

            Section("Статистика") {
                LabeledContent("Тоннаж за всё время", value: "\(decimalText(totalTonnage)) кг")
                if maxRows.isEmpty {
                    Text("Завершённых подходов с весом и повторами пока нет").foregroundStyle(.secondary)
                } else {
                    ForEach(maxRows, id: \.reps) { row in
                        LabeledContent("\(row.reps) повт.", value: "\(decimalText(row.weight)) кг")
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
        .onAppear {
            loadFields()
            loadStats()
        }
        .task(id: applied) {
            guard applied else { return }
            try? await Task.sleep(for: .seconds(2))
            applied = false
        }
        .alert("Архивировать упражнение?", isPresented: $confirmArchive) {
            Button("Архивировать", role: .destructive) { try? service.archiveExercise(exercise) }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("История и статистика сохранятся.")
        }
    }

    private func loadStats() {
        let stats = StatsService(context: context)
        maxRows = (try? stats.maxWeightByReps(exerciseID: exercise.id)) ?? []
        totalTonnage = (try? stats.totalTonnage(exerciseID: exercise.id)) ?? 0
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
    @State private var history: [CycleRecord] = []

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
        .onAppear { loadHistory() }
    }

    private func loadHistory() {
        let exerciseID = exercise.id
        let descriptor = FetchDescriptor<CycleRecord>(
            predicate: #Predicate { $0.exerciseID == exerciseID },
            sortBy: [SortDescriptor(\.cycleNumber, order: .reverse)]
        )
        history = (try? context.fetch(descriptor)) ?? []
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
                Text(text.isEmpty ? "—" : text + " кг")
            }
            if exercise.manual.indices.contains(period - 1), exercise.manual[period - 1] {
                Text("вручную")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .onAppear { text = exercise.weights.indices.contains(period - 1) ? decimalText(exercise.weights[period - 1]) : "" }
        .listRowBackground(period == exercise.period ? Color.accentColor.opacity(0.2) : nil)
    }
}
