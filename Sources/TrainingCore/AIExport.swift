import Foundation
import SwiftData

/// JSON за диапазон дат для нейросети (ТЗ 8.1, 14). Только завершённые тренировки.
public struct AIExportDocument: Codable, Equatable {
    public struct Period: Codable, Equatable { public var from: String; public var to: String }
    public struct SetItem: Codable, Equatable { public var weight: Decimal; public var reps: Int; public var type: String }
    public struct ExerciseItem: Codable, Equatable {
        public var name: String
        public var group: String
        public var cyclePeriod: Int?
        public var periodWeight: Decimal?
        public var credit: String?
        public var sets: [SetItem]
    }
    public struct WorkoutItem: Codable, Equatable {
        public var date: String
        public var comment: String
        public var exercises: [ExerciseItem]
    }
    public struct ExerciseState: Codable, Equatable {
        public var name: String
        public var group: String
        public var archived: Bool
        public var goal: Decimal
        public var paused: Bool
        public var periodWeights: [Decimal]
    }
    public struct TonnageItem: Codable, Equatable { public var start: String; public var total: Decimal; public var byExercise: [TonnageExercise] }
    public struct TonnageExercise: Codable, Equatable { public var name: String; public var tonnage: Decimal }
    public struct MaxItem: Codable, Equatable { public var exercise: String; public var maxWeightByReps: [MaxByReps] }
    public struct MaxByReps: Codable, Equatable { public var reps: Int; public var weight: Decimal }
    public struct Stats: Codable, Equatable {
        public var tonnage: Tonnage
        public var maxWeightByReps: [MaxItem]
    }
    public struct Tonnage: Codable, Equatable { public var byWeek: [TonnageItem]; public var byMonth: [TonnageItem] }

    public var period: Period
    public var workouts: [WorkoutItem]
    public var exercises: [ExerciseState]
    public var stats: Stats
}

public struct AIExportService {
    public let context: ModelContext
    public var calendar: Calendar

    public init(context: ModelContext, calendar: Calendar = .current) {
        self.context = context
        self.calendar = calendar
        self.calendar.firstWeekday = 2
    }

    public func export(from: Date, to: Date) throws -> AIExportDocument {
        let training = TrainingService(context: context, calendar: calendar)
        let stats = StatsService(context: context, calendar: calendar)
        let completed = try training.workouts()
            .filter { $0.status == .completed && $0.date >= from && $0.date <= to }
            .sorted { $0.date < $1.date }

        let workouts = completed.map { workout in
            AIExportDocument.WorkoutItem(
                date: format(workout.date),
                comment: workout.comment,
                exercises: workout.entries.sorted { $0.order < $1.order }.map { entry in
                    AIExportDocument.ExerciseItem(
                        name: entry.exerciseName,
                        group: entry.groupName,
                        cyclePeriod: entry.isPeriodic ? entry.creditPeriod : nil,
                        periodWeight: entry.isPeriodic ? entry.weightSnapshot : nil,
                        credit: entry.credit.map { $0 == .passed ? "засчитано" : "не засчитано" },
                        sets: entry.sets.sorted { $0.order < $1.order }.map { set in
                            AIExportDocument.SetItem(weight: set.weight ?? 0, reps: set.reps ?? 0,
                                                     type: set.kind == .warmup ? "разминочный" : "рабочий")
                        }
                    )
                }
            )
        }

        let exercises = try training.exercises()
            .sorted { ($0.group?.order ?? 0, $0.order) < ($1.group?.order ?? 0, $1.order) }
            .map { exercise in
                AIExportDocument.ExerciseState(
                    name: exercise.name,
                    group: exercise.group?.name ?? "",
                    archived: exercise.archived,
                    goal: exercise.goal,
                    paused: exercise.paused,
                    periodWeights: exercise.weights
                )
            }

        let weekly = try stats.tonnageSeries(for: .week, from: from, to: to).map(tonnageItem)
        let monthly = try stats.tonnageSeries(for: .month, from: from, to: to).map(tonnageItem)
        let maxima = try training.exercises().compactMap { exercise -> AIExportDocument.MaxItem? in
            let rows = try stats.maxWeightByReps(exerciseID: exercise.id, from: from, to: to)
            guard !rows.isEmpty else { return nil }
            return AIExportDocument.MaxItem(
                exercise: exercise.name,
                maxWeightByReps: rows.map { .init(reps: $0.reps, weight: $0.weight) }
            )
        }

        return AIExportDocument(
            period: .init(from: format(from), to: format(to)),
            workouts: workouts,
            exercises: exercises,
            stats: .init(tonnage: .init(byWeek: weekly, byMonth: monthly), maxWeightByReps: maxima)
        )
    }

    func tonnageItem(_ summary: TonnageSummary) -> AIExportDocument.TonnageItem {
        .init(start: format(summary.start), total: summary.total,
              byExercise: summary.byExercise.map { .init(name: $0.exerciseName, tonnage: $0.tonnage) })
    }

    func format(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
