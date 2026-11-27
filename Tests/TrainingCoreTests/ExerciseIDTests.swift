import Foundation
import SwiftData
import Testing
@testable import TrainingCore

struct ExerciseIDTests {
    @Test("Смена ИД упражнения переносит ссылки в записях тренировок и циклах")
    func changeIDUpdatesReferences() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        try train(env, [(squat, [(.working, 8), (.working, 8)])])
        let oldID = squat.id
        let newID = UUID()

        try env.service.setExerciseID(squat, to: newID)

        #expect(squat.id == newID)
        let entries = try env.context.fetch(FetchDescriptor<WorkoutEntry>())
        #expect(entries.contains { $0.exerciseID == newID })
        #expect(!entries.contains { $0.exerciseID == oldID })
        let records = try env.context.fetch(FetchDescriptor<CycleRecord>())
        #expect(records.allSatisfy { $0.exerciseID != oldID })
        #expect(try env.stats.maxWeightByReps(exerciseID: newID).isEmpty == false)
    }

    @Test("Дублирующийся ИД запрещён")
    func duplicateIDRejected() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        let deadlift = try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        #expect(throws: TrainingError.duplicateExerciseID) {
            try env.service.setExerciseID(squat, to: deadlift.id)
        }
        #expect(squat.id != deadlift.id)
    }
}
