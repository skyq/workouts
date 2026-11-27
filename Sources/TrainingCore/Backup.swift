import Foundation
import SwiftData

public enum BackupError: Error, Equatable {
    case unsupportedSchemaVersion(Int)
}

/// Полная резервная копия (ТЗ 8.2). Импорт — полная замена данных.
public struct BackupDocument: Codable {
    public static let currentSchemaVersion = 1

    public struct Group: Codable {
        public var id: UUID; public var name: String; public var kind: GroupKind; public var order: Int
        public var period: Int; public var cycleNumber: Int; public var archived: Bool
    }
    public struct Exercise: Codable {
        public var id: UUID; public var groupID: UUID?; public var name: String; public var order: Int
        public var stepUp: Decimal?; public var goal: Decimal; public var steps: [Decimal]
        public var weights: [Decimal]; public var manual: [Bool]; public var period: Int
        public var closed: Bool; public var paused: Bool; public var archived: Bool
        public var outOfCycle: Bool; public var needsGoal: Bool; public var cycleNumber: Int
        public var periodResults: [PeriodResult]
    }
    public struct Cycle: Codable {
        public var id: UUID; public var exerciseID: UUID; public var exerciseName: String
        public var cycleNumber: Int; public var goal: Decimal; public var weights: [Decimal]
        public var periodResults: [PeriodResult]
    }
    public struct Set: Codable {
        public var id: UUID; public var order: Int; public var weight: Decimal?; public var reps: Int?; public var kind: SetKind
    }
    public struct Entry: Codable {
        public var id: UUID; public var exerciseID: UUID; public var exerciseName: String; public var groupName: String
        public var order: Int; public var isPeriodic: Bool; public var periodSnapshot: Int?
        public var weightSnapshot: Decimal?; public var lastWeight: Decimal?; public var lastReps: Int?
        public var credit: Credit?; public var creditPeriod: Int?; public var sets: [Set]
    }
    public struct Workout: Codable {
        public var id: UUID; public var date: Date; public var comment: String
        public var status: WorkoutStatus; public var entries: [Entry]
    }

    public var schemaVersion: Int
    public var exportedAt: Date
    public var groups: [Group]
    public var exercises: [Exercise]
    public var cycles: [Cycle]
    public var workouts: [Workout]
}

public struct BackupService {
    public let context: ModelContext

    public init(context: ModelContext) {
        self.context = context
    }

    public func export(now: Date = .now) throws -> Data {
        let groups = try context.fetch(FetchDescriptor<ExerciseGroup>())
        let exercises = try context.fetch(FetchDescriptor<Exercise>())
        let cycles = try context.fetch(FetchDescriptor<CycleRecord>())
        let workouts = try context.fetch(FetchDescriptor<Workout>())

        let document = BackupDocument(
            schemaVersion: BackupDocument.currentSchemaVersion,
            exportedAt: now,
            groups: groups.map {
                .init(id: $0.id, name: $0.name, kind: $0.kind, order: $0.order, period: $0.period,
                      cycleNumber: $0.cycleNumber, archived: $0.archived)
            },
            exercises: exercises.map {
                .init(id: $0.id, groupID: $0.group?.id, name: $0.name, order: $0.order, stepUp: $0.stepUp,
                      goal: $0.goal, steps: $0.steps, weights: $0.weights, manual: $0.manual, period: $0.period,
                      closed: $0.closed, paused: $0.paused, archived: $0.archived, outOfCycle: $0.outOfCycle,
                      needsGoal: $0.needsGoal, cycleNumber: $0.cycleNumber, periodResults: $0.periodResults)
            },
            cycles: cycles.map {
                .init(id: $0.id, exerciseID: $0.exerciseID, exerciseName: $0.exerciseName,
                      cycleNumber: $0.cycleNumber, goal: $0.goal, weights: $0.weights, periodResults: $0.periodResults)
            },
            workouts: workouts.map { workout in
                .init(id: workout.id, date: workout.date, comment: workout.comment, status: workout.status,
                      entries: workout.entries.map { entry in
                          .init(id: entry.id, exerciseID: entry.exerciseID, exerciseName: entry.exerciseName,
                                groupName: entry.groupName, order: entry.order, isPeriodic: entry.isPeriodic,
                                periodSnapshot: entry.periodSnapshot, weightSnapshot: entry.weightSnapshot,
                                lastWeight: entry.lastWeight, lastReps: entry.lastReps, credit: entry.credit,
                                creditPeriod: entry.creditPeriod,
                                sets: entry.sets.map { .init(id: $0.id, order: $0.order, weight: $0.weight,
                                                             reps: $0.reps, kind: $0.kind) })
                      })
            }
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(document)
    }

    /// Полная замена всех данных приложения содержимым архива.
    public func replaceAll(with data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let document = try decoder.decode(BackupDocument.self, from: data)
        guard document.schemaVersion == BackupDocument.currentSchemaVersion else {
            throw BackupError.unsupportedSchemaVersion(document.schemaVersion)
        }

        try context.fetch(FetchDescriptor<CycleRecord>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<Workout>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<Exercise>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<ExerciseGroup>()).forEach { context.delete($0) }
        try context.save()

        var groupsByID: [UUID: ExerciseGroup] = [:]
        for item in document.groups {
            let group = ExerciseGroup(name: item.name, kind: item.kind, order: item.order)
            group.id = item.id
            group.period = item.period
            group.cycleNumber = item.cycleNumber
            group.archived = item.archived
            context.insert(group)
            groupsByID[item.id] = group
        }
        for item in document.exercises {
            let exercise = Exercise(name: item.name, order: item.order, goal: item.goal, stepUp: item.stepUp,
                                    steps: item.steps, group: item.groupID.flatMap { groupsByID[$0] })
            exercise.id = item.id
            exercise.weights = item.weights
            exercise.manual = item.manual
            exercise.period = item.period
            exercise.closed = item.closed
            exercise.paused = item.paused
            exercise.archived = item.archived
            exercise.outOfCycle = item.outOfCycle
            exercise.needsGoal = item.needsGoal
            exercise.cycleNumber = item.cycleNumber
            exercise.periodResults = item.periodResults
            context.insert(exercise)
        }
        for item in document.cycles {
            context.insert(CycleRecord(exerciseID: item.exerciseID, exerciseName: item.exerciseName,
                                       cycleNumber: item.cycleNumber, goal: item.goal,
                                       weights: item.weights, periodResults: item.periodResults))
        }
        for item in document.workouts {
            let workout = Workout(date: item.date)
            workout.id = item.id
            workout.comment = item.comment
            workout.status = item.status
            context.insert(workout)
            for entryItem in item.entries {
                let entry = WorkoutEntry(exerciseID: entryItem.exerciseID, exerciseName: entryItem.exerciseName,
                                         groupName: entryItem.groupName, order: entryItem.order)
                entry.id = entryItem.id
                entry.isPeriodic = entryItem.isPeriodic
                entry.periodSnapshot = entryItem.periodSnapshot
                entry.weightSnapshot = entryItem.weightSnapshot
                entry.lastWeight = entryItem.lastWeight
                entry.lastReps = entryItem.lastReps
                entry.credit = entryItem.credit
                entry.creditPeriod = entryItem.creditPeriod
                entry.workout = workout
                context.insert(entry)
                for setItem in entryItem.sets {
                    let set = SetEntry(order: setItem.order, kind: setItem.kind, weight: setItem.weight, reps: setItem.reps)
                    set.id = setItem.id
                    set.entry = entry
                    context.insert(set)
                }
            }
        }
        try context.save()
    }
}
