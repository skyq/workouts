import Foundation
import SwiftData
import Testing
@testable import TrainingCore

struct HistoryResetTests {
    @Test("Новый подход: первый разминочный, далее копирует тип последнего подхода")
    func newSetCopiesPreviousKind() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        let workout = try env.service.startWorkout()
        let entry = workout.entries.first { $0.exerciseID == squat.id }!
        let first = env.service.addSet(to: entry)
        #expect(first.kind == .warmup)
        first.kind = .working
        #expect(env.service.addSet(to: entry).kind == .working)
    }

    @Test("Удаление истории сбрасывает тренировки, циклы и прогресс, группы и упражнения остаются")
    func deleteAllHistoryResets() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        try train(env, [(squat, [(.working, 8), (.working, 8)])])
        #expect(squat.closed)

        try env.service.deleteAllHistory()

        #expect(try env.context.fetch(FetchDescriptor<Workout>()).isEmpty)
        #expect(try env.context.fetch(FetchDescriptor<CycleRecord>()).isEmpty)
        #expect(!squat.closed)
        #expect(squat.period == 1)
        #expect(group.period == 1)
        #expect(try env.service.exercises().count == 2)
    }
}
