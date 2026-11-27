import Foundation
import SwiftData

public enum GroupKind: String, Codable, CaseIterable, Sendable {
    case base
    case auxiliary
}

public enum SetKind: String, Codable, CaseIterable, Sendable {
    case warmup
    case working
}

public enum Credit: String, Codable, Sendable {
    case passed
    case failed
}

public enum WorkoutStatus: String, Codable, Sendable {
    case open
    case completed
    case archived
}

public struct PeriodResult: Codable, Equatable, Sendable {
    public var period: Int
    public var reps: [Int]

    public init(period: Int, reps: [Int]) {
        self.period = period
        self.reps = reps
    }
}

@Model
public final class ExerciseGroup {
    @Attribute(.unique) public var id: UUID
    public var name: String
    public var kindRaw: String
    public var order: Int
    public var period: Int
    public var cycleNumber: Int
    public var archived: Bool

    @Relationship(deleteRule: .cascade, inverse: \Exercise.group)
    public var exercises: [Exercise] = []

    public var kind: GroupKind {
        get { GroupKind(rawValue: kindRaw) ?? .auxiliary }
        set { kindRaw = newValue.rawValue }
    }

    public init(name: String, kind: GroupKind, order: Int) {
        self.id = UUID()
        self.name = name
        self.kindRaw = kind.rawValue
        self.order = order
        self.period = 1
        self.cycleNumber = 1
        self.archived = false
    }
}

@Model
public final class Exercise {
    @Attribute(.unique) public var id: UUID
    public var name: String
    public var order: Int
    public var group: ExerciseGroup?
    public var stepUp: Decimal?
    public var goal: Decimal
    /// Смещения периодов 1–3 относительно цели (отрицательные), 3 значения.
    public var steps: [Decimal]
    /// Веса периодов 1–4, 4 значения.
    public var weights: [Decimal]
    /// Вес периода отредактирован вручную, 4 значения.
    public var manual: [Bool]
    public var period: Int
    public var closed: Bool
    public var paused: Bool
    public var archived: Bool
    public var outOfCycle: Bool
    /// Цикл закончился, цель нужно ввести вручную (нет шага прибавки).
    public var needsGoal: Bool
    public var cycleNumber: Int
    /// Зачтённые результаты текущего цикла.
    public var periodResults: [PeriodResult]

    public init(name: String, order: Int, goal: Decimal, stepUp: Decimal? = nil,
                steps: [Decimal] = PeriodRules.defaultSteps, group: ExerciseGroup? = nil) {
        self.id = UUID()
        self.name = name
        self.order = order
        self.group = group
        self.stepUp = stepUp
        self.goal = goal
        self.steps = steps
        self.weights = PeriodRules.weights(goal: goal, steps: steps)
        self.manual = [false, false, false, false]
        self.period = 1
        self.closed = false
        self.paused = false
        self.archived = false
        self.outOfCycle = false
        self.needsGoal = false
        self.cycleNumber = 1
        self.periodResults = []
    }
}

@Model
public final class CycleRecord {
    @Attribute(.unique) public var id: UUID
    public var exerciseID: UUID
    public var exerciseName: String
    public var cycleNumber: Int
    public var goal: Decimal
    public var weights: [Decimal]
    public var periodResults: [PeriodResult]

    public init(exerciseID: UUID, exerciseName: String, cycleNumber: Int, goal: Decimal,
                weights: [Decimal], periodResults: [PeriodResult]) {
        self.id = UUID()
        self.exerciseID = exerciseID
        self.exerciseName = exerciseName
        self.cycleNumber = cycleNumber
        self.goal = goal
        self.weights = weights
        self.periodResults = periodResults
    }
}

@Model
public final class Workout {
    @Attribute(.unique) public var id: UUID
    public var date: Date
    public var comment: String
    public var statusRaw: String

    @Relationship(deleteRule: .cascade, inverse: \WorkoutEntry.workout)
    public var entries: [WorkoutEntry] = []

    public var status: WorkoutStatus {
        get { WorkoutStatus(rawValue: statusRaw) ?? .open }
        set { statusRaw = newValue.rawValue }
    }

    public init(date: Date) {
        self.id = UUID()
        self.date = date
        self.comment = ""
        self.statusRaw = WorkoutStatus.open.rawValue
    }
}

@Model
public final class WorkoutEntry {
    @Attribute(.unique) public var id: UUID
    public var workout: Workout?
    public var exerciseID: UUID
    public var exerciseName: String
    public var groupName: String
    public var order: Int
    /// Упражнение было в цикле с подсказкой периода на момент создания тренировки.
    public var isPeriodic: Bool
    public var periodSnapshot: Int?
    public var weightSnapshot: Decimal?
    public var lastWeight: Decimal?
    public var lastReps: Int?
    public var creditRaw: String?
    public var creditPeriod: Int?

    @Relationship(deleteRule: .cascade, inverse: \SetEntry.entry)
    public var sets: [SetEntry] = []

    public var credit: Credit? {
        get { creditRaw.flatMap(Credit.init(rawValue:)) }
        set { creditRaw = newValue?.rawValue }
    }

    public init(exerciseID: UUID, exerciseName: String, groupName: String, order: Int) {
        self.id = UUID()
        self.exerciseID = exerciseID
        self.exerciseName = exerciseName
        self.groupName = groupName
        self.order = order
        self.isPeriodic = false
    }
}

@Model
public final class SetEntry {
    @Attribute(.unique) public var id: UUID
    public var entry: WorkoutEntry?
    public var order: Int
    public var weight: Decimal?
    public var reps: Int?
    public var kindRaw: String

    public var kind: SetKind {
        get { SetKind(rawValue: kindRaw) ?? .warmup }
        set { kindRaw = newValue.rawValue }
    }

    public init(order: Int, kind: SetKind, weight: Decimal? = nil, reps: Int? = nil) {
        self.id = UUID()
        self.order = order
        self.kindRaw = kind.rawValue
        self.weight = weight
        self.reps = reps
    }
}
