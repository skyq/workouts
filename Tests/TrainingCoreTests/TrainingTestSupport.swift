import Foundation
import SwiftData
import Testing
@testable import TrainingCore

struct Env {
    let context: ModelContext
    let service: TrainingService
    let stats: StatsService
}

func makeEnv() throws -> Env {
    let schema = Schema([ExerciseGroup.self, Exercise.self, CycleRecord.self,
                         Workout.self, WorkoutEntry.self, SetEntry.self])
    let container = try ModelContainer(for: schema,
                                       configurations: ModelConfiguration(UUID().uuidString, isStoredInMemoryOnly: true))
    let context = ModelContext(container)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return Env(context: context,
               service: TrainingService(context: context, calendar: calendar),
               stats: StatsService(context: context, calendar: calendar))
}

func date(_ iso: String) -> Date {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: iso + "T12:00:00Z")!
}

/// Тренировка: только указанные упражнения, каждый с подходами (вид, повторы). Вес — текущий вес подсказки либо 100.
@discardableResult
func train(_ env: Env, _ items: [(Exercise, [(SetKind, Int)])], weight: Decimal? = nil,
           now: Date = .now, finish: Bool = true) throws -> Workout {
    let s = env.service
    let workout = try s.startWorkout(now: now)
    for entry in workout.entries where !items.contains(where: { $0.0.id == entry.exerciseID }) {
        s.removeEntry(entry)
    }
    for (exercise, sets) in items {
        let existing = workout.entries.first { $0.exerciseID == exercise.id }
        let entry = try existing ?? s.addExercise(exercise, to: workout)!
        for (kind, reps) in sets {
            let set = s.addSet(to: entry)
            set.kind = kind
            set.reps = reps
            set.weight = weight ?? entry.weightSnapshot ?? 100
        }
    }
    if finish { try s.finish(workout) }
    return workout
}

func makeBaseGroup(_ env: Env, name: String = "Ноги") throws -> ExerciseGroup {
    try env.service.createGroup(name: name, kind: .base)
}

func entryCount(_ workout: Workout) -> Int { workout.entries.count }
