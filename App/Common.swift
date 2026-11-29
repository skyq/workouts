import Foundation
import SwiftData
import SwiftUI
import TrainingCore
import UIKit

/// «107,5» или «107.5» → Decimal; пустая строка → nil.
func parseDecimal(_ text: String) -> Decimal? {
    let normalized = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
    guard !normalized.isEmpty else { return nil }
    return Decimal(string: normalized)
}

func decimalText(_ value: Decimal?) -> String {
    value.map { Formatting.weight($0) } ?? ""
}

/// Дата окончания действия сборки из встроенного профиля подписи (бесплатный аккаунт — 7 дней).
func provisioningExpirationDate() -> Date? {
    let candidates = [("embedded", "mobileprovision"), ("embedded", "provisionprofile")]
    for (name, ext) in candidates {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext),
              let data = try? Data(contentsOf: url) else { continue }
        let text = String(decoding: data, as: UTF8.self)
        guard let start = text.range(of: "<?xml"), let end = text.range(of: "</plist>") else { continue }
        guard let xml = String(text[start.lowerBound..<end.upperBound]).data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any],
              let expires = plist["ExpirationDate"] as? Date else { continue }
        return expires
    }
    return nil
}

func workoutDateText(_ date: Date) -> String {
    date.formatted(.dateTime.day().month(.wide).year().weekday(.wide).locale(Locale(identifier: "ru_RU")))
}

extension View {
    /// Кнопка «Готово» над клавиатурой, скрывает клавиатуру; списки закрывают её при прокрутке.
    func keyboardDismissible() -> some View {
        scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
    }
}

extension Workout {
    var sortedEntries: [WorkoutEntry] {
        entries.sorted { $0.order < $1.order }
    }
}

extension ExerciseGroup {
    var sortedExercises: [Exercise] {
        exercises.sorted { $0.order < $1.order }
    }
}

extension WorkoutEntry {
    var sortedSets: [SetEntry] {
        sets.sorted { $0.order < $1.order }
    }
}

extension SetKind {
    var title: String {
        self == .warmup ? "разминочный" : "рабочий"
    }
}

extension Exercise {
    var periodStatusText: String {
        if archived { return "в архиве" }
        if paused { return "на паузе" }
        if outOfCycle { return "вне цикла, добавьте в новый цикл" }
        if needsGoal { return "нужна новая цель" }
        if group?.kind == .auxiliary { return "вспомогательное" }
        return closed ? "период \(period): засчитано, ждёт группу" : "период \(period): не засчитано"
    }
}

struct DecimalField: View {
    let title: String
    @Binding var value: Decimal?
    @State private var text = ""

    var body: some View {
        TextField(title, text: $text)
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .onAppear { text = decimalText(value) }
            .onChange(of: text) { _, newValue in
                value = parseDecimal(newValue)
            }
            .onChange(of: value) { _, newValue in
                if parseDecimal(text) != newValue { text = decimalText(newValue) }
            }
    }
}
