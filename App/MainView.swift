import SwiftData
import SwiftUI
import TrainingCore

struct MainView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Workout> { $0.statusRaw == "open" }) private var openWorkouts: [Workout]
    @State private var activeWorkout: Workout?
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                Button {
                    startOrContinue()
                } label: {
                    tileLabel(openWorkouts.isEmpty ? "Начать тренировку" : "Продолжить тренировку",
                              "figure.strengthtraining.traditional")
                }
                .buttonStyle(.plain)
                .background(openWorkouts.isEmpty ? Color.accentColor : Color.red, in: RoundedRectangle(cornerRadius: 18))
                .foregroundStyle(.white)
                .gridCellColumns(2)

                tile("История", "clock") { HistoryView() }
                tile("Группы", "list.bullet.rectangle") { GroupsView() }
                tile("Упражнения", "dumbbell") { ExercisesListView() }
                tile("Статистика", "chart.bar.doc.horizontal") { StatsView() }
                tile("Экспорт и импорт", "square.and.arrow.up.on.square") { DataView() }
            }
            .padding()

            if let expires = provisioningExpirationDate() {
                Text("Сборка действительна до \(expires.formatted(.dateTime.day().month(.wide).year().hour().minute().locale(Locale(identifier: "ru_RU")))). После этого переустановите приложение из Xcode.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
        }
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

    private func tile<Destination: View>(_ title: String, _ icon: String, @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            tileLabel(title, icon)
        }
        .buttonStyle(.plain)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func tileLabel(_ title: String, _ icon: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30))
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 110)
        .padding(12)
        .contentShape(RoundedRectangle(cornerRadius: 18))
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
