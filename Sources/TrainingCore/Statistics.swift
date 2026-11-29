import Foundation
import SwiftData

public enum StatsPeriod: String, CaseIterable, Sendable {
    case week
    case month
}

public struct TonnageRow: Equatable, Sendable {
    public var exerciseID: UUID
    public var exerciseName: String
    public var tonnage: Decimal
}

public struct TonnageSummary: Equatable, Sendable {
    public var start: Date
    public var period: StatsPeriod
    public var total: Decimal
    public var byExercise: [TonnageRow]
}

public struct MaxWeightRow: Equatable, Sendable {
    public var reps: Int
    public var weight: Decimal
}

public struct StatsService {
    public let context: ModelContext
    public var calendar: Calendar

    public init(context: ModelContext, calendar: Calendar = .current) {
        self.context = context
        self.calendar = calendar
        self.calendar.firstWeekday = 2
    }

    /// Только завершённые тренировки; архивные и открытые исключаются.
    func completedEntries(from: Date? = nil, to: Date? = nil) throws -> [WorkoutEntry] {
        let workouts = try context.fetch(FetchDescriptor<Workout>())
        return workouts
            .filter { $0.status == .completed }
            .filter { workout in
                (from.map { workout.date >= $0 } ?? true) && (to.map { workout.date <= $0 } ?? true)
            }
            .flatMap(\.entries)
    }

    /// Лучший вес, с которым сделано ровно N повторов (добавленный вес), по упражнению.
    public func maxWeightByReps(exerciseID: UUID, from: Date? = nil, to: Date? = nil) throws -> [MaxWeightRow] {
        var best: [Int: Decimal] = [:]
        for entry in try completedEntries(from: from, to: to) where entry.exerciseID == exerciseID {
            for set in entry.sets {
                guard let reps = set.reps, let weight = set.weight else { continue }
                best[reps] = max(best[reps] ?? weight, weight)
            }
        }
        return best.keys.sorted().map { MaxWeightRow(reps: $0, weight: best[$0]!) }
    }

    /// Общий тоннаж упражнения за всё время (только завершённые тренировки).
    public func totalTonnage(exerciseID: UUID) throws -> Decimal {
        try completedEntries()
            .filter { $0.exerciseID == exerciseID }
            .flatMap(\.sets)
            .reduce(Decimal(0)) { total, set in
                guard let weight = set.weight, let reps = set.reps else { return total }
                return total + weight * Decimal(reps)
            }
    }

    /// Тоннаж (вес × повторы, все подходы) за календарную неделю (пн–вс) или месяц, в которую попадает дата.
    public func tonnage(for period: StatsPeriod, containing date: Date) throws -> TonnageSummary {
        let interval = self.interval(for: period, containing: date)
        let entries = try completedEntries(from: interval.start, to: interval.end.addingTimeInterval(-1))
        return summary(of: entries, period: period, start: interval.start)
    }

    /// Все недели или месяцы, где есть тоннаж, в диапазоне.
    public func tonnageSeries(for period: StatsPeriod, from: Date, to: Date) throws -> [TonnageSummary] {
        let entries = try completedEntries(from: from, to: to)
        var grouped: [Date: [WorkoutEntry]] = [:]
        for entry in entries {
            guard let date = entry.workout?.date else { continue }
            grouped[interval(for: period, containing: date).start, default: []].append(entry)
        }
        return grouped.keys.sorted().map { start in
            summary(of: grouped[start] ?? [], period: period, start: start)
        }
    }

    func interval(for period: StatsPeriod, containing date: Date) -> DateInterval {
        let component: Calendar.Component = period == .week ? .weekOfYear : .month
        return calendar.dateInterval(of: component, for: date) ?? DateInterval(start: date, duration: 0)
    }

    func summary(of entries: [WorkoutEntry], period: StatsPeriod, start: Date) -> TonnageSummary {
        var perExercise: [UUID: (String, Decimal)] = [:]
        for entry in entries {
            let volume = entry.sets.reduce(Decimal(0)) { sum, set in
                sum + (set.weight ?? 0) * Decimal(set.reps ?? 0)
            }
            let current = perExercise[entry.exerciseID] ?? (entry.exerciseName, 0)
            perExercise[entry.exerciseID] = (current.0, current.1 + volume)
        }
        let rows = perExercise.map { TonnageRow(exerciseID: $0.key, exerciseName: $0.value.0, tonnage: $0.value.1) }
            .sorted { $0.exerciseName < $1.exerciseName }
        return TonnageSummary(start: start, period: period,
                              total: rows.reduce(Decimal(0)) { $0 + $1.tonnage }, byExercise: rows)
    }
}
