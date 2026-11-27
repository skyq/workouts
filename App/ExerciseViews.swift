import SwiftData
import SwiftUI
import TrainingCore

struct ExerciseDetailView: View {
    @Environment(\.modelContext) private var context
    @Bindable var exercise: Exercise
    @State private var confirmArchive = false
    @State private var goalText = ""
    @State private var stepUpText = ""
    @State private var stepTexts = ["", "", ""]
    @State private var idText = ""
    @State private var idError: String?

    private var service: TrainingService { TrainingService(context: context) }
    private var isBase: Bool { exercise.group?.kind == .base }

    var body: some View {
        List {
            Section("Упражнение") {
                TextField("Название", text: $exercise.name)
                Toggle("На паузе (травма)", isOn: Binding(
                    get: { exercise.paused },
                    set: { try? service.setPaused(exercise, $0) }))
            }

            Section("Идентификатор") {
                LabeledContent("ИД", value: exercise.id.uuidString)
                    .font(.caption)
                TextField("Новый ИД (UUID)", text: $idText, axis: .vertical)
                    .font(.caption.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Сменить ИД") { applyID() }
                    .disabled(UUID(uuidString: idText.trimmingCharacters(in: .whitespaces)) == nil)
                if let idError {
                    Text(idError).foregroundStyle(.red).font(.caption)
                }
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
                        LabeledContent("Период \(index + 1) относительно цели") {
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

    private func applyID() {
        guard let newID = UUID(uuidString: idText.trimmingCharacters(in: .whitespaces)) else { return }
        do {
            try service.setExerciseID(exercise, to: newID)
            idError = nil
            idText = ""
        } catch TrainingError.duplicateExerciseID {
            idError = "Такой ИД уже есть у другого упражнения"
        } catch {
            idError = "Не удалось сменить ИД"
        }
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
