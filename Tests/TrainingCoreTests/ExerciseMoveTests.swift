import Foundation
import SwiftData
import Testing
@testable import TrainingCore

struct ExerciseMoveTests {
    @Test("Упражнение переносится в другую группу того же типа")
    func moveToOtherGroup() throws {
        let env = try makeEnv()
        let legs = try makeBaseGroup(env)
        let press = try env.service.createGroup(name: "Жим", kind: .base)
        let squat = try env.service.createExercise(name: "Присед", in: legs, goal: 110)
        try env.service.createExercise(name: "Выпады", in: legs, goal: 50)
        let bench = try env.service.createExercise(name: "Жим лёжа", in: press, goal: 90)

        try env.service.moveExercise(squat, to: press)

        #expect(squat.group?.id == press.id)
        #expect(bench.order == 0)
        #expect(squat.order == 1)
        #expect(legs.exercises.count == 1)
    }

    @Test("Перенос во вспомогательную группу и обратно в базовую")
    func moveAcrossKinds() throws {
        let env = try makeEnv()
        let legs = try makeBaseGroup(env)
        let accessory = try env.service.createGroup(name: "Доп", kind: .auxiliary)
        let squat = try env.service.createExercise(name: "Присед", in: legs, goal: 110)

        try env.service.moveExercise(squat, to: accessory)
        #expect(squat.group?.id == accessory.id)
        #expect(squat.weights.isEmpty)

        try env.service.moveExercise(squat, to: legs)
        #expect(squat.group?.id == legs.id)
        #expect(squat.weights.count == 4)
        #expect(squat.needsGoal == false)
    }

    @Test("Новый рабочий подход копирует вес предыдущего, разминочный — нет")
    func addSetCopiesWeightOnlyForWorking() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        let workout = Workout(date: .now)
        env.context.insert(workout)
        let entry = try #require(try env.service.addExercise(squat, to: workout))
        let first = env.service.addSet(to: entry)
        first.kind = .working
        first.weight = 100
        first.reps = 8

        let second = env.service.addSet(to: entry)
        #expect(second.kind == .working)
        #expect(second.weight == 100)
        #expect(second.reps == nil)

        second.kind = .warmup
        second.weight = 60
        let third = env.service.addSet(to: entry)
        #expect(third.kind == .warmup)
        #expect(third.weight == nil)
    }
}
