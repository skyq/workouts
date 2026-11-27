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

    @Test("Перенос между группами разных типов запрещён")
    func moveAcrossKindsRejected() throws {
        let env = try makeEnv()
        let legs = try makeBaseGroup(env)
        let accessory = try env.service.createGroup(name: "Доп", kind: .auxiliary)
        let squat = try env.service.createExercise(name: "Присед", in: legs, goal: 110)

        #expect(throws: TrainingError.groupKindMismatch) {
            try env.service.moveExercise(squat, to: accessory)
        }
        #expect(squat.group?.id == legs.id)
    }

    @Test("Новый подход копирует вес предыдущего")
    func addSetCopiesWeight() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        let workout = Workout(date: .now)
        env.context.insert(workout)
        let entry = try #require(try env.service.addExercise(squat, to: workout))
        let first = env.service.addSet(to: entry)
        first.weight = 100
        first.reps = 8

        let second = env.service.addSet(to: entry)

        #expect(second.weight == 100)
        #expect(second.reps == nil)
    }
}
