import SwiftData
import SwiftUI
import TrainingCore

@main
struct WorkoutsIOSApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                MainView()
            }
            .environment(\.locale, Locale(identifier: "ru_RU"))
        }
        .modelContainer(for: [ExerciseGroup.self, Exercise.self, CycleRecord.self,
                              Workout.self, WorkoutEntry.self, SetEntry.self])
    }
}
