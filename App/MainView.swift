import SwiftData
import SwiftUI
import TrainingCore

struct MainView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Workout> { $0.statusRaw == "open" }) private var openWorkouts: [Workout]
    @State private var activeWorkout: Workout?
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 14) {
            Button {
                startOrContinue()
            } label: {
                Label(openWorkouts.isEmpty ? "Начать тренировку" : "Продолжить тренировку",
                      systemImage: "figure.strengthtraining.traditional")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(openWorkouts.isEmpty ? .accentColor : .red)

            NavigationLink {
                HistoryView()
            } label: {
                menuLabel("История", "clock")
            }
            NavigationLink {
                GroupsView()
            } label: {
                menuLabel("Группы", "list.bullet.rectangle")
            }
            NavigationLink {
                ExercisesListView()
            } label: {
                menuLabel("Упражнения", "dumbbell")
            }
            NavigationLink {
                StatsView()
            } label: {
                menuLabel("Статистика", "chart.bar.doc.horizontal")
            }
            NavigationLink {
                DataView()
            } label: {
                menuLabel("Экспорт и импорт", "square.and.arrow.up.on.square")
            }
            Spacer()
        }
        .padding()
        .navigationTitle("Тренировки")
        .navigationDestination(item: $activeWorkout) { workout in
            WorkoutScreen(workout: workout)
        }
        .alert("Ошибка", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("ОК", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func menuLabel(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .font(.headline)
    }

    private func startOrContinue() {
        let service = TrainingService(context: context)
        do {
            if let open = openWorkouts.first {
                activeWorkout = open
            } else {
                activeWorkout = try service.startWorkout()
            }
        } catch {
            errorMessage = "Не удалось начать тренировку: \(error)"
        }
    }
}
