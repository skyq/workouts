import SwiftData
import SwiftUI
import TrainingCore
import UniformTypeIdentifiers

struct HistoryView: View {
    @Query(sort: \Workout.date, order: .reverse) private var workouts: [Workout]

    var body: some View {
        List {
            if workouts.isEmpty {
                Text("Тренировок пока нет").foregroundStyle(.secondary)
            }
            ForEach(workouts) { workout in
                NavigationLink {
                    if workout.status == .open {
                        WorkoutScreen(workout: workout)
                    } else {
                        WorkoutDetailView(workout: workout)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(workoutDateText(workout.date))
                            .font(.headline)
                        Text(workout.sortedEntries.map(\.exerciseName).joined(separator: ", "))
                            .font(.caption)
                            .lineLimit(2)
                    }
                    .foregroundStyle(color(for: workout.status))
                }
            }
        }
        .navigationTitle("История")
    }

    private func color(for status: WorkoutStatus) -> Color {
        switch status {
        case .open: .red
        case .archived: .gray
        case .completed: .primary
        }
    }
}

struct StatsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Exercise.order) private var exercises: [Exercise]
    @State private var period: StatsPeriod = .week
    @State private var anchor = Date()
    @State private var showCalendar = false
    @State private var selectedExerciseID: UUID?

    private var stats: StatsService { StatsService(context: context) }

    var body: some View {
        let summary = (try? stats.tonnage(for: period, containing: anchor))
        let maxima = selectedExerciseID.flatMap { id in
            try? stats.maxWeightByReps(exerciseID: id)
        } ?? []

        List {
            Section("Тоннаж") {
                Picker("Период", selection: $period) {
                    Text("Неделя").tag(StatsPeriod.week)
                    Text("Месяц").tag(StatsPeriod.month)
                }
                .pickerStyle(.segmented)
                Button {
                    showCalendar.toggle()
                } label: {
                    LabeledContent("Дата внутри периода") {
                        Text(workoutDateText(anchor))
                    }
                }
                if showCalendar {
                    DatePicker("Дата внутри периода", selection: Binding(
                        get: { anchor },
                        set: {
                            anchor = Calendar.current.startOfDay(for: $0)
                            showCalendar = false
                        }),
                        displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .environment(\.locale, Locale(identifier: "ru_RU"))
                        .labelsHidden()
                }
                if let summary {
                    LabeledContent("Итого", value: "\(Formatting.weight(summary.total)) кг")
                    ForEach(summary.byExercise, id: \.exerciseID) { row in
                        LabeledContent(row.exerciseName, value: "\(Formatting.weight(row.tonnage)) кг")
                    }
                    if summary.byExercise.isEmpty {
                        Text("Нет завершённых тренировок").foregroundStyle(.secondary)
                    }
                }
            }

            Section("Максимум на N повторов") {
                Picker("Упражнение", selection: $selectedExerciseID) {
                    Text("Не выбрано").tag(UUID?.none)
                    ForEach(exercises) { exercise in
                        Text(exercise.name).tag(UUID?.some(exercise.id))
                    }
                }
                if selectedExerciseID != nil {
                    if maxima.isEmpty {
                        Text("Нет данных").foregroundStyle(.secondary)
                    }
                    ForEach(maxima, id: \.reps) { row in
                        LabeledContent("\(row.reps) повт.", value: "\(Formatting.weight(row.weight)) кг")
                    }
                }
            }
        }
        .navigationTitle("Статистика")
    }
}

struct DataView: View {
    @Environment(\.modelContext) private var context
    @State private var from = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: .now)) ?? .now
    @State private var to = Date()
    @State private var aiURL: URL?
    @State private var backupURL: URL?
    @State private var showImporter = false
    @State private var confirmClear = false
    @State private var confirmDeleteAll = false
    @State private var pendingImport: Data?
    @State private var message: String?

    var body: some View {
        List {
            Section("JSON для нейросети") {
                DatePicker("С", selection: $from, displayedComponents: .date)
                DatePicker("По", selection: $to, displayedComponents: .date)
                Button("Сформировать файл") { makeAIFile() }
                if let aiURL {
                    ShareLink(item: aiURL) {
                        Label(aiURL.lastPathComponent, systemImage: "square.and.arrow.up")
                    }
                }
            }

            Section("Резервная копия (архив)") {
                Text("Все данные за всё время. Регулярно сохраняйте копию — это единственная защита от потери данных.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Сформировать архив") { makeBackupFile() }
                if let backupURL {
                    ShareLink(item: backupURL) {
                        Label(backupURL.lastPathComponent, systemImage: "square.and.arrow.up")
                    }
                }
            }

            Section("Импорт архива") {
                Text("Импорт полностью заменит все текущие данные.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Импортировать из файла…", role: .destructive) { showImporter = true }
            }

            Section("Очистка (для теста)") {
                Text("Удаляет всю историю тренировок и статистику, периоды сбрасываются. Группы и упражнения сохраняются.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Удалить всю историю и статистику", role: .destructive) { confirmClear = true }
            }

            Section("Удаление всех данных") {
                Text("Удаляет все группы, упражнения, тренировки и историю. Восстановить можно только из архива.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Удалить все данные", role: .destructive) { confirmDeleteAll = true }
            }

            if let message {
                Section {
                    Text(message)
                }
            }
        }
        .navigationTitle("Экспорт и импорт")
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                pendingImport = try? Data(contentsOf: url)
                if pendingImport == nil { message = "Не удалось прочитать файл" }
            case .failure(let error):
                message = "Ошибка выбора файла: \(error.localizedDescription)"
            }
        }
        .alert("Заменить все данные?", isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } })) {
            Button("Заменить", role: .destructive) { performImport() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Все текущие данные приложения будут удалены и заменены архивом. Это нельзя отменить.")
        }
        .alert("Удалить всю историю и статистику?", isPresented: $confirmClear) {
            Button("Удалить", role: .destructive) { clearHistory() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Все тренировки и циклы будут удалены без возможности восстановления.")
        }
        .alert("Удалить все данные?", isPresented: $confirmDeleteAll) {
            Button("Удалить", role: .destructive) { deleteEverything() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Все группы, упражнения, тренировки и история будут удалены без возможности восстановления.")
        }
    }

    private func deleteEverything() {
        do {
            try TrainingService(context: context).deleteEverything()
            try context.save()
            aiURL = nil
            backupURL = nil
            message = "Все данные удалены"
        } catch {
            message = "Ошибка удаления: \(error)"
        }
    }

    private func clearHistory() {
        do {
            try TrainingService(context: context).deleteAllHistory()
            try context.save()
            message = "История и статистика удалены"
        } catch {
            message = "Ошибка очистки: \(error)"
        }
    }

    private func makeAIFile() {
        do {
            let document = try AIExportService(context: context).export(from: from, to: to)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let name = "training-\(fileDate(from))-\(fileDate(to)).json"
            aiURL = try write(try encoder.encode(document), name: name)
            message = "Файл готов к отправке"
        } catch {
            message = "Ошибка экспорта: \(error)"
        }
    }

    private func makeBackupFile() {
        do {
            let data = try BackupService(context: context).export()
            backupURL = try write(data, name: "training-backup-\(fileDate(.now)).json")
            message = "Архив готов к сохранению"
        } catch {
            message = "Ошибка архива: \(error)"
        }
    }

    private func performImport() {
        guard let data = pendingImport else { return }
        pendingImport = nil
        do {
            try BackupService(context: context).replaceAll(with: data)
            message = "Данные заменены архивом"
        } catch {
            message = "Ошибка импорта: \(error)"
        }
    }

    private func write(_ data: Data, name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    private func fileDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
