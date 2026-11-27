import Foundation
import SwiftData
import Testing
@testable import TrainingCore

@Suite("Статистика, экспорт и архив")
struct StatsExportBackupTests {

    @Test("Максимум: ровно N повторов, по каждому упражнению отдельно")
    func maxWeightByReps() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        let bench = try env.service.createExercise(name: "Жим", in: group, goal: 80)
        try train(env, [(squat, [(.working, 6)]), (bench, [(.working, 6)])], weight: 100, now: date("2026-11-23"))
        try train(env, [(squat, [(.working, 6), (.warmup, 5)])], weight: 110, now: date("2026-11-25"))
        try train(env, [(squat, [(.working, 5)])], weight: 105, now: date("2026-11-27"))
        let rows = try env.stats.maxWeightByReps(exerciseID: squat.id)
        #expect(rows == [MaxWeightRow(reps: 5, weight: 110), MaxWeightRow(reps: 6, weight: 110)])
        let benchRows = try env.stats.maxWeightByReps(exerciseID: bench.id)
        #expect(benchRows == [MaxWeightRow(reps: 6, weight: 100)])
    }

    @Test("Тоннаж: календарная неделя пн–вс и месяц; архивные и открытые не считаются")
    func tonnage() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        let bench = try env.service.createExercise(name: "Жим", in: group, goal: 80)
        try train(env, [(squat, [(.warmup, 10), (.working, 5)])], weight: 100, now: date("2026-11-23"))
        try train(env, [(squat, [(.working, 5)]), (bench, [(.working, 10)])], weight: 100, now: date("2026-11-29"))
        try train(env, [(squat, [(.working, 5)])], weight: 100, now: date("2026-11-30"))
        _ = try env.service.startWorkout(now: date("2026-11-28"))
        let week = try env.stats.tonnage(for: .week, containing: date("2026-11-25"))
        #expect(week.total == 3000)
        #expect(week.byExercise.first { $0.exerciseID == squat.id }?.tonnage == 2000)
        #expect(week.byExercise.first { $0.exerciseID == bench.id }?.tonnage == 1000)
        let month = try env.stats.tonnage(for: .month, containing: date("2026-11-25"))
        #expect(month.total == 3500)
    }

    @Test("JSON за период содержит только завершённые тренировки и ожидаемые поля")
    func aiExport() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110)
        try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        try train(env, [(squat, [(.warmup, 10), (.working, 8), (.working, 8)])], weight: 100, now: date("2026-11-23"))
        _ = try env.service.startWorkout(now: date("2026-11-24"))
        let exporter = AIExportService(context: env.context, calendar: env.service.calendar)
        let document = try exporter.export(from: date("2026-11-01"), to: date("2026-11-30"))
        #expect(document.workouts.count == 1)
        let item = document.workouts[0].exercises[0]
        #expect(item.name == "Присед")
        #expect(item.credit == "засчитано")
        #expect(item.periodWeight == 100)
        #expect(item.cyclePeriod == 1)
        #expect(item.sets.map(\.type) == ["разминочный", "рабочий", "рабочий"])
        #expect(document.period.from == "2026-11-01")
        #expect(document.exercises.count == 2)
        #expect(document.stats.tonnage.byWeek.count == 1)
        #expect(document.stats.maxWeightByReps.first?.maxWeightByReps.count == 2)
    }

    @Test("Архив: экспорт и импорт как полная замена, открытая и архивные тренировки сохраняются")
    func backupReplaceAll() throws {
        let env = try makeEnv()
        let group = try makeBaseGroup(env)
        let squat = try env.service.createExercise(name: "Присед", in: group, goal: 110, stepUp: 2.5)
        try env.service.createExercise(name: "Тяга", in: group, goal: 150)
        try train(env, [(squat, [(.working, 8), (.working, 8)])], weight: 100, now: date("2026-11-23"))
        let old = try env.service.startWorkout(now: date("2026-11-20"))
        try env.service.archiveWorkout(old)
        let open = try env.service.startWorkout(now: date("2026-11-27"))
        open.comment = "открытая"
        let data = try BackupService(context: env.context).export(now: date("2026-11-27"))

        let fresh = try makeEnv()
        _ = try makeBaseGroup(fresh, name: "Лишняя")
        try BackupService(context: fresh.context).replaceAll(with: data)
        let groups = try fresh.service.groups()
        #expect(groups.map(\.name) == ["Ноги"])
        let exercises = try fresh.service.exercises()
        #expect(exercises.count == 2)
        let restoredSquat = exercises.first { $0.name == "Присед" }!
        #expect(restoredSquat.period == 1)
        #expect(restoredSquat.closed)
        #expect(restoredSquat.stepUp == 2.5)
        #expect(restoredSquat.weights == squat.weights)
        let workouts = try fresh.service.workouts()
        #expect(workouts.count == 3)
        #expect(workouts.contains { $0.status == .open && $0.comment == "открытая" })
        #expect(workouts.contains { $0.status == .completed })
        #expect(workouts.contains { $0.status == .archived })
        #expect(try fresh.service.openWorkout() != nil)
    }

    @Test("Архив с неизвестной версией схемы не импортируется")
    func backupSchemaGuard() throws {
        let env = try makeEnv()
        let json = #"{"schemaVersion":99,"exportedAt":"2026-11-27T10:00:00Z","groups":[],"exercises":[],"cycles":[],"workouts":[]}"#
        #expect(throws: BackupError.unsupportedSchemaVersion(99)) {
            try BackupService(context: env.context).replaceAll(with: Data(json.utf8))
        }
    }
}
