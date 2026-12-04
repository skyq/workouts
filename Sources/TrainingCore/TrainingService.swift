import Foundation
import SwiftData

public enum TrainingError: Error, Equatable {
    case workoutAlreadyOpen
    case workoutNotOpen
    case incompleteSets([UUID])
    case duplicateExerciseID
}

public struct TrainingService {
    public let context: ModelContext
    public var calendar: Calendar

    public init(context: ModelContext, calendar: Calendar = .current) {
        self.context = context
        self.calendar = calendar
    }

    // MARK: - Queries

    public func groups() throws -> [ExerciseGroup] {
        try context.fetch(FetchDescriptor<ExerciseGroup>()).sorted { $0.order < $1.order }
    }

    public func exercises() throws -> [Exercise] {
        try context.fetch(FetchDescriptor<Exercise>())
    }

    public func workouts() throws -> [Workout] {
        try context.fetch(FetchDescriptor<Workout>()).sorted { $0.date > $1.date }
    }

    public func openWorkout() throws -> Workout? {
        try workouts().first { $0.status == .open }
    }

    public func exercise(id: UUID) throws -> Exercise? {
        try exercises().first { $0.id == id }
    }

    /// Упражнение участвует в цикле группы: базовая группа, не на паузе, не архивное, не вне цикла.
    public func isInCycle(_ exercise: Exercise) -> Bool {
        guard let group = exercise.group, group.kind == .base, !group.archived else { return false }
        return !exercise.paused && !exercise.archived && !exercise.outOfCycle
    }

    public func activeCycleExercises(of group: ExerciseGroup) -> [Exercise] {
        group.exercises.filter { isInCycle($0) }.sorted { $0.order < $1.order }
    }

    /// Упражнения, которые предлагаются в начале тренировки: по одному на базовую группу.
    public func suggestedExercises() throws -> [Exercise] {
        try groups().filter { $0.kind == .base && !$0.archived }.compactMap { group in
            activeCycleExercises(of: group).first { !$0.closed && !$0.needsGoal }
        }
    }

    // MARK: - Groups and exercises

    @discardableResult
    public func createGroup(name: String, kind: GroupKind) throws -> ExerciseGroup {
        let order = try groups().count
        let group = ExerciseGroup(name: name, kind: kind, order: order)
        context.insert(group)
        return group
    }

    @discardableResult
    public func createExercise(name: String, in group: ExerciseGroup, goal: Decimal?,
                               stepUp: Decimal? = nil, steps: [Decimal] = PeriodRules.defaultSteps) throws -> Exercise {
        let exercise = Exercise(name: name, order: group.exercises.count, goal: goal ?? 0,
                                stepUp: stepUp, steps: steps, group: group)
        context.insert(exercise)
        exercise.cycleNumber = group.cycleNumber
        if group.kind == .base {
            let cycleStarted = group.period > 1 || group.exercises.contains { $0.closed || !$0.periodResults.isEmpty }
            exercise.outOfCycle = cycleStarted
            exercise.needsGoal = goal == nil
        } else {
            exercise.steps = []
            exercise.weights = []
            exercise.manual = []
        }
        return exercise
    }

    public func setGoal(_ exercise: Exercise, goal: Decimal) {
        exercise.goal = goal
        exercise.needsGoal = false
        recalculate(exercise, from: exercise.closed ? exercise.period + 1 : exercise.period)
    }

    public func setSteps(_ exercise: Exercise, steps: [Decimal], stepUp: Decimal?) {
        exercise.steps = steps
        exercise.stepUp = stepUp
        recalculate(exercise, from: exercise.closed ? exercise.period + 1 : exercise.period)
    }

    public func setWeight(_ exercise: Exercise, period: Int, weight: Decimal) {
        exercise.weights[period - 1] = weight
        exercise.manual[period - 1] = true
    }

    public func setPaused(_ exercise: Exercise, _ paused: Bool) throws {
        exercise.paused = paused
        if let group = exercise.group { advanceIfReady(group) }
    }

    public func archiveExercise(_ exercise: Exercise) throws {
        exercise.archived = true
        if let group = exercise.group { advanceIfReady(group) }
    }

    /// Перенос упражнения в любую группу. При смене типа группы поля периодов пересобираются как у нового упражнения.
    public func moveExercise(_ exercise: Exercise, to group: ExerciseGroup) throws {
        guard exercise.group?.id != group.id else { return }
        let old = exercise.group
        let newOrder = group.exercises.count
        let rest = (old?.exercises ?? []).filter { $0.id != exercise.id }.sorted { $0.order < $1.order }
        exercise.group = group
        exercise.order = newOrder
        for (index, item) in rest.enumerated() where item.order != index {
            item.order = index
        }
        guard old?.kind != group.kind else { return }
        exercise.period = 1
        exercise.closed = false
        exercise.periodResults = []
        exercise.cycleNumber = group.cycleNumber
        if group.kind == .base {
            let cycleStarted = group.period > 1 || group.exercises.contains { $0.id != exercise.id && ($0.closed || !$0.periodResults.isEmpty) }
            exercise.outOfCycle = cycleStarted
            exercise.needsGoal = exercise.goal <= 0
            exercise.manual = [false, false, false, false]
            if exercise.steps.count != 3 { exercise.steps = PeriodRules.defaultSteps }
            exercise.weights = exercise.needsGoal ? [] : PeriodRules.weights(goal: exercise.goal, steps: exercise.steps)
        } else {
            exercise.outOfCycle = false
            exercise.needsGoal = false
            exercise.steps = []
            exercise.weights = []
            exercise.manual = []
        }
    }

    public func setExerciseArchived(_ exercise: Exercise, _ archived: Bool) {
        exercise.archived = archived
    }

    /// Удаляет все данные приложения: группы, упражнения, тренировки и историю циклов.
    public func deleteEverything() throws {
        try context.fetch(FetchDescriptor<CycleRecord>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<Workout>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<Exercise>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<ExerciseGroup>()).forEach { context.delete($0) }
    }

    /// Удаляет всю историю тренировок и циклов и сбрасывает прогресс упражнений и групп на начало (цикл 1, период 1). Группы и упражнения сохраняются.
    public func deleteAllHistory() throws {
        try context.fetch(FetchDescriptor<Workout>()).forEach { context.delete($0) }
        try context.fetch(FetchDescriptor<CycleRecord>()).forEach { context.delete($0) }
        for group in try groups() {
            group.period = 1
            group.cycleNumber = 1
        }
        for exercise in try exercises() {
            exercise.period = 1
            exercise.cycleNumber = 1
            exercise.closed = false
            exercise.outOfCycle = false
            exercise.needsGoal = false
            exercise.periodResults = []
        }
    }

    /// Смена ИД упражнения (для совместимости с прошлыми записями). Ссылки в записях тренировок и циклах переносятся на новый ИД.
    public func setExerciseID(_ exercise: Exercise, to newID: UUID) throws {
        let oldID = exercise.id
        guard newID != oldID else { return }
        if try self.exercise(id: newID) != nil { throw TrainingError.duplicateExerciseID }
        exercise.id = newID
        for entry in try context.fetch(FetchDescriptor<WorkoutEntry>()) where entry.exerciseID == oldID {
            entry.exerciseID = newID
        }
        for record in try context.fetch(FetchDescriptor<CycleRecord>()) where record.exerciseID == oldID {
            record.exerciseID = newID
        }
    }

    public func archiveGroup(_ group: ExerciseGroup) {
        group.archived = true
        group.exercises.forEach { $0.archived = true }
    }

    public func setGroupArchived(_ group: ExerciseGroup, _ archived: Bool) {
        group.archived = archived
        group.exercises.forEach { $0.archived = archived }
    }

    /// Сброс группы на период 1. `newGoals` — упражнения, для которых введена новая цель; остальным цель сохраняется.
    public func resetGroup(_ group: ExerciseGroup, newGoals: [UUID: Decimal]) {
        for exercise in activeCycleExercises(of: group) {
            recordHistory(of: exercise)
            exercise.cycleNumber += 1
            exercise.period = 1
            exercise.closed = false
            if let goal = newGoals[exercise.id] {
                exercise.goal = goal
                exercise.needsGoal = false
                exercise.manual = [false, false, false, false]
                exercise.weights = PeriodRules.weights(goal: goal, steps: exercise.steps)
            }
        }
        group.period = 1
        group.cycleNumber += 1
    }

    // MARK: - Workouts

    @discardableResult
    public func startWorkout(now: Date = .now) throws -> Workout {
        guard try openWorkout() == nil else { throw TrainingError.workoutAlreadyOpen }
        let workout = Workout(date: calendar.startOfDay(for: now))
        context.insert(workout)
        for exercise in try suggestedExercises() {
            _ = try addExercise(exercise, to: workout)
        }
        return workout
    }

    @discardableResult
    public func addExercise(_ exercise: Exercise, to workout: Workout) throws -> WorkoutEntry? {
        guard !workout.entries.contains(where: { $0.exerciseID == exercise.id }) else { return nil }
        let entry = WorkoutEntry(exerciseID: exercise.id, exerciseName: exercise.name,
                                 groupName: exercise.group?.name ?? "", order: workout.entries.count)
        context.insert(entry)
        entry.workout = workout
        if isInCycle(exercise) && !exercise.closed && !exercise.needsGoal {
            entry.isPeriodic = true
            entry.periodSnapshot = exercise.period
            entry.weightSnapshot = exercise.weights[exercise.period - 1]
        } else if let last = try lastResult(of: exercise.id) {
            entry.lastWeight = last.weight
            entry.lastReps = last.reps
        }
        return entry
    }

    public func removeEntry(_ entry: WorkoutEntry) {
        guard let workout = entry.workout else { return }
        context.delete(entry)
        renumber(workout)
    }

    @discardableResult
    public func addSet(to entry: WorkoutEntry) -> SetEntry {
        let previous = entry.sets.max { $0.order < $1.order }
        let kind = previous?.kind ?? .warmup
        let weight = kind == .working ? previous?.weight : nil
        let set = SetEntry(order: entry.sets.count, kind: kind, weight: weight)
        context.insert(set)
        set.entry = entry
        return set
    }

    public func removeSet(_ set: SetEntry) {
        guard let entry = set.entry else { return }
        context.delete(set)
        entry.sets.sort { $0.order < $1.order }
        for (index, item) in entry.sets.enumerated() where item.order != index {
            item.order = index
        }
    }

    /// Сохранение: только тренировка остаётся открытой; данные записываются автоматически через ModelContext.
    public func save() throws {
        try context.save()
    }

    public func finish(_ workout: Workout) throws {
        guard workout.status == .open else { throw TrainingError.workoutNotOpen }
        let incomplete = workout.entries.flatMap(\.sets).filter { $0.weight == nil || $0.reps == nil }
        guard incomplete.isEmpty else { throw TrainingError.incompleteSets(incomplete.map(\.id)) }

        var touched: [ExerciseGroup] = []
        for entry in workout.entries.sorted(by: { $0.order < $1.order }) where entry.isPeriodic {
            guard let exercise = try self.exercise(id: entry.exerciseID), !exercise.closed,
                  let group = exercise.group else { continue }
            let period = exercise.period
            let working = entry.sets.sorted { $0.order < $1.order }
                .filter { $0.kind == .working }.compactMap(\.reps)
            entry.creditPeriod = period
            if PeriodRules.isCredited(workingReps: working, period: period) {
                entry.credit = .passed
                exercise.closed = true
                exercise.periodResults.append(PeriodResult(period: period, reps: working))
            } else {
                entry.credit = .failed
            }
            if !touched.contains(where: { $0.id == group.id }) {
                touched.append(group)
            }
        }
        workout.status = .completed
        touched.forEach { advanceIfReady($0) }
    }

    public func archiveWorkout(_ workout: Workout) throws {
        guard workout.status == .open else { throw TrainingError.workoutNotOpen }
        workout.status = .archived
    }

    // MARK: - Period progression

    /// Принудительное завершение периода группы: переход независимо от зачётов упражнений.
    public func finishPeriod(_ group: ExerciseGroup) {
        guard group.kind == .base, !group.archived else { return }
        let active = activeCycleExercises(of: group)
        guard !active.isEmpty else { return }
        moveToNextPeriod(group, active: active)
    }

    func advanceIfReady(_ group: ExerciseGroup) {
        guard group.kind == .base, !group.archived else { return }
        let active = activeCycleExercises(of: group)
        guard !active.isEmpty, active.allSatisfy(\.closed) else { return }
        moveToNextPeriod(group, active: active)
    }

    func moveToNextPeriod(_ group: ExerciseGroup, active: [Exercise]) {
        if group.period < PeriodRules.periods.upperBound {
            group.period += 1
            for exercise in active {
                exercise.period = group.period
                exercise.closed = false
            }
        } else {
            startNewCycle(group)
        }
    }

    func startNewCycle(_ group: ExerciseGroup) {
        let joining = group.exercises.filter { !$0.paused && !$0.archived && $0.group?.kind == .base }
        for exercise in joining where !exercise.outOfCycle {
            recordHistory(of: exercise)
        }
        for exercise in joining {
            exercise.outOfCycle = false
            exercise.cycleNumber = group.cycleNumber + 1
            exercise.period = 1
            exercise.closed = false
            exercise.periodResults = []
            exercise.manual = [false, false, false, false]
            if let step = exercise.stepUp {
                exercise.goal += step
                exercise.needsGoal = false
            } else {
                exercise.needsGoal = true
            }
            exercise.weights = PeriodRules.weights(goal: exercise.goal, steps: exercise.steps)
        }
        group.period = 1
        group.cycleNumber += 1
    }

    // MARK: - Helpers

    func recalculate(_ exercise: Exercise, from period: Int) {
        guard period <= PeriodRules.periods.upperBound else { return }
        if exercise.weights.count < 4 { exercise.weights += Array(repeating: 0, count: 4 - exercise.weights.count) }
        if exercise.manual.count < 4 { exercise.manual += Array(repeating: false, count: 4 - exercise.manual.count) }
        let fresh = PeriodRules.weights(goal: exercise.goal, steps: exercise.steps)
        for index in (period - 1)..<4 where !exercise.manual[index] {
            exercise.weights[index] = fresh[index]
        }
    }

    func recordHistory(of exercise: Exercise) {
        let record = CycleRecord(exerciseID: exercise.id, exerciseName: exercise.name,
                                 cycleNumber: exercise.cycleNumber, goal: exercise.goal,
                                 weights: exercise.weights, periodResults: exercise.periodResults)
        context.insert(record)
    }

    func renumber(_ workout: Workout) {
        for (index, entry) in workout.entries.sorted(by: { $0.order < $1.order }).enumerated() {
            entry.order = index
        }
    }

    /// Последний рабочий (иначе любой) подход с весом и повторами в последней завершённой тренировке с этим упражнением.
    func lastResult(of exerciseID: UUID) throws -> (weight: Decimal, reps: Int)? {
        let completed = try workouts().filter { $0.status == .completed }
        for workout in completed {
            guard let entry = workout.entries.first(where: { $0.exerciseID == exerciseID }) else { continue }
            let filled = entry.sets.sorted { $0.order < $1.order }.filter { $0.weight != nil && $0.reps != nil }
            let working = filled.filter { $0.kind == .working }
            let pool = working.isEmpty ? filled : working
            if let last = pool.last, let weight = last.weight, let reps = last.reps {
                return (weight, reps)
            }
        }
        return nil
    }
}
