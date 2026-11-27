import Foundation
import SwiftData
import Testing
@testable import TrainingCore

@Suite("Зачёт и периоды (ТЗ раздел 15)")
struct PeriodLogicTests {

    @Test("1. Все рабочие подходы ровно на минимуме → зачтено; один повтор ниже → нет")
    func creditBoundary() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        try train(env, [(squat, [(.working, 8), (.working, 8)])])
        #expect(squat.closed)
        #expect(squat.period == 1)
        #expect(group.period == 1)

        let other = try makeEnv()
        let group2 = try makeBaseGroup(other)
        let squat2 = try other.service.createExercise(name: "Присед", in: group2, goal: 110)
        try other.service.createExercise(name: "Тяга", in: group2, goal: 150)
        try train(other, [(squat2, [(.working, 8), (.working, 7)])])
        #expect(!squat2.closed)
        #expect(squat2.period == 1)
        #expect(group2.period == 1)
        #expect(squat2.weights[0] == 100)
    }

    @Test("2. Один рабочий подход → не засчитано")
    func oneWorkingSet() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        try train(env, [(squat, [(.warmup, 10), (.working, 10)])])
        #expect(!squat.closed)
        #expect(squat.period == 1)
    }

    @Test("3. Только разминочные подходы или без подходов → не засчитано")
    func onlyWarmupOrEmpty() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        try train(env, [(squat, [(.warmup, 10), (.warmup, 10), (.warmup, 10)])])
        #expect(!squat.closed)
        try train(env, [(squat, [])])
        #expect(!squat.closed)
        #expect(squat.period == 1)
    }

    @Test("4. Закрытое упражнение, добавленное повторно, ведёт себя как вспомогательное")
    func closedExerciseRepeated() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        let deadlift = try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        try train(env, [(squat, [(.working, 8), (.working, 9)])])
        #expect(squat.closed)

        let workout = try env.service.startWorkout()
        #expect(workout.entries.contains { $0.exerciseID == deadlift.id })
        #expect(!workout.entries.contains { $0.exerciseID == squat.id })
        let again = try env.service.addExercise(squat, to: workout)
        #expect(again?.isPeriodic == false)
        #expect(again?.lastWeight == 100)
        #expect(Formatting.hint(for: again!) == "прошлый раз 100 кг × 9")
        let set = env.service.addSet(to: again!)
        set.kind = .working
        set.reps = 3
        set.weight = 50
        try env.service.finish(workout)
        #expect(again?.credit == nil)
        #expect(squat.periodResults.count == 1)
        #expect(squat.period == 1)
        #expect(squat.closed)
    }

    @Test("5. Группа: упражнение на паузе не блокирует переход периода")
    func pausedDoesNotBlock() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        let deadlift = try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        try env.service.setPaused(deadlift, true)
        try train(env, [(squat, [(.working, 8), (.working, 8)])])
        #expect(group.period == 2)
        #expect(squat.period == 2)
        #expect(deadlift.period == 1)
    }

    @Test("6. Группа: архивное упражнение не блокирует переход периода")
    func archivedDoesNotBlock() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        let deadlift = try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        try env.service.archiveExercise(deadlift)
        try train(env, [(squat, [(.working, 5), (.working, 5)])], weight: 100)
        #expect(!squat.closed)
        try train(env, [(squat, [(.working, 8), (.working, 8)])])
        #expect(group.period == 2)
        #expect(deadlift.archived)
    }

    @Test("7. Закрытие периода 4 → новый цикл с периода 1; цели по шагу и вручную")
    func newCycle() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110, stepUp: 2.5)
        let press = try env.service.createExercise(name: "Жим гантелей", in: group, goal: 40)
        for period in 1...4 {
            let reps = PeriodRules.minReps[period - 1]
            try train(env, [(squat, [(.working, reps), (.working, reps)]),
                            (press, [(.working, reps), (.working, reps)])])
        }
        #expect(group.period == 1)
        #expect(group.cycleNumber == 2)
        #expect(squat.goal == 112.5)
        #expect(squat.weights == [102.5, 107.5, 110, 112.5])
        #expect(!squat.needsGoal)
        #expect(squat.period == 1)
        #expect(squat.periodResults.isEmpty)
        #expect(press.needsGoal)
        #expect(try env.context.fetch(FetchDescriptor<CycleRecord>()).count == 2)

        try env.service.setGoal(press, goal: 42)
        #expect(!press.needsGoal)
        #expect(press.weights == [32, 37, 39.5, 42])
    }

    @Test("8. Смена цели: пересчитываются текущий (открытый) и будущие, ручные и закрытые — нет")
    func goalChange() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        try env.service.setWeight(squat, period: 2, weight: 999)
        try env.service.setGoal(squat, goal: 120)
        #expect(squat.weights == [110, 999, 117.5, 120])
        #expect(squat.manual == [false, true, false, false])
    }

    @Test("9. Новое упражнение посреди цикла не блокирует группу и входит с периода 1 в новом цикле")
    func addedMidCycle() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110, stepUp: 2.5)
        try train(env, [(squat, [(.working, 8), (.working, 8)])])
        #expect(group.period == 1 || group.period == 2)
        let lunge = try env.service.createExercise(name: "Выпады", in: group, goal: 40, stepUp: 2.5)
        #expect(lunge.outOfCycle)
        #expect(lunge.period == 1)
        #expect(!env.service.isInCycle(lunge))
        try train(env, [(squat, [(.working, 6), (.working, 6)])])
        #expect(group.period == 3)
        try train(env, [(squat, [(.working, 5), (.working, 5)])])
        try train(env, [(squat, [(.working, 4), (.working, 4)])])
        #expect(group.cycleNumber == 2)
        #expect(!lunge.outOfCycle)
        #expect(lunge.period == 1)
        #expect(lunge.goal == 42.5)
    }

    @Test("10. Сброс группы: цель сохраняется или заменяется")
    func resetGroup() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        let bench = try env.service.createExercise(name: "Жим", in: group, goal: 80)
        try train(env, [(squat, [(.working, 8), (.working, 8)]), (bench, [(.working, 8), (.working, 8)])])
        #expect(group.period == 2)
        try env.service.setWeight(bench, period: 1, weight: 77)

        env.service.resetGroup(group, newGoals: [bench.id: 90])
        #expect(group.period == 1)
        #expect(group.cycleNumber == 2)
        #expect(squat.goal == 110)
        #expect(squat.period == 1)
        #expect(!squat.closed)
        #expect(squat.weights == [100, 105, 107.5, 110])
        #expect(bench.goal == 90)
        #expect(bench.weights == [80, 85, 87.5, 90])
        #expect(try env.context.fetch(FetchDescriptor<CycleRecord>()).count == 2)
    }

    @Test("11. Завершить при незаполненном подходе блокируется, после исправления проходит")
    func incompleteBlocksFinish() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        let workout = try env.service.startWorkout()
        let entry = workout.entries.first { $0.exerciseID == squat.id }!
        let set = env.service.addSet(to: entry)
        set.reps = 8
        let other = env.service.addSet(to: entry)
        other.weight = 100
        other.reps = 8
        #expect(throws: TrainingError.self) {
            try env.service.finish(workout)
        }
        #expect(workout.status == .open)
        set.weight = 100
        try env.service.finish(workout)
        #expect(workout.status == .completed)
    }

    @Test("12. Архивирование открытой тренировки не трогает периоды; можно начать новую")
    func archiveOpenWorkout() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        let workout = try env.service.startWorkout()
        let entry = workout.entries.first { $0.exerciseID == squat.id }!
        let set = env.service.addSet(to: entry)
        set.kind = .working
        set.weight = 100
        set.reps = 8
        #expect(throws: TrainingError.workoutAlreadyOpen) { try env.service.startWorkout() }
        try env.service.archiveWorkout(workout)
        #expect(group.period == 1)
        #expect(!squat.closed)
        _ = try env.service.startWorkout()
    }

    @Test("13. Смена цели и пауза при открытой тренировке не меняют её подсказки")
    func hintsFrozen() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        let workout = try env.service.startWorkout()
        let entry = workout.entries.first { $0.exerciseID == squat.id }!
        let before = Formatting.hint(for: entry)
        #expect(before == "100 кг, 8–10 повторов")
        env.service.setGoal(squat, goal: 200)
        try env.service.setPaused(squat, true)
        #expect(Formatting.hint(for: entry) == before)
        #expect(entry.isPeriodic)
    }

    @Test("Подсказка: предложение по одному упражнению на базовую группу, в порядке списка")
    func suggestions() throws {
        let env = try makeEnv()
        let legs = try makeBaseGroup(env, name: "Ноги")
        let chest = try makeBaseGroup(env, name: "Грудь")
        let aux = try env.service.createGroup(name: "Плечи", kind: .auxiliary)
        let squat = try env.service.createExercise(name: "Присед", in: legs, goal: 110)
        try env.service.createExercise(name: "Жим", in: chest, goal: 80)
        try env.service.createExercise(name: "Махи", in: aux, goal: nil)
        let first = try env.service.suggestedExercises()
        #expect(first.map(\.name) == ["Присед", "Жим"])
        try env.service.setPaused(squat, true)
        #expect(try env.service.suggestedExercises().map(\.name) == ["Жим"])
    }

    @Test("Архивная группа скрыта из предложений и не блокирует")
    func archivedGroup() throws {
        let env = try makeEnv()
        let legs = try makeBaseGroup(env, name: "Ноги")
        let back = try makeBaseGroup(env, name: "Спина")
        try env.service.createExercise(name: "Присед", in: legs, goal: 110)
        try env.service.createExercise(name: "Тяга", in: back, goal: 150)
        env.service.archiveGroup(back)
        #expect(try env.service.suggestedExercises().map(\.name) == ["Присед"])
    }
}
