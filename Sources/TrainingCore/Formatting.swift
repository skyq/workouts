import Foundation

public enum Formatting {
    /// «107,5», «110», «0». Десятичный разделитель — запятая.
    public static func weight(_ value: Decimal) -> String {
        var number = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &number, 2, .plain)
        let text = NSDecimalNumber(decimal: rounded).stringValue
        return text.replacingOccurrences(of: ".", with: ",")
    }

    /// «В прошлый раз: 100 кг × 9» или «В прошлый раз: —».
    public static func lastResultText(for entry: WorkoutEntry) -> String {
        guard let value = entry.lastWeight, let reps = entry.lastReps else { return "В прошлый раз: —" }
        return "В прошлый раз: \(weight(value)) кг × \(reps)"
    }

    /// «Период 2: 90 кг, 8–10 повторов» или «Период: —».
    public static func planText(for entry: WorkoutEntry) -> String {
        guard entry.isPeriodic, let period = entry.periodSnapshot, let value = entry.weightSnapshot else { return "Период: —" }
        let range = PeriodRules.repsRange(period: period)
        return "Период \(period): \(weight(value)) кг, \(range.lowerBound)–\(range.upperBound) повторов"
    }

    /// Подсказка в скобках под названием упражнения в тренировке.
    public static func hint(for entry: WorkoutEntry) -> String? {
        if entry.isPeriodic, let period = entry.periodSnapshot, let value = entry.weightSnapshot {
            let range = PeriodRules.repsRange(period: period)
            return "\(weight(value)) кг, \(range.lowerBound)–\(range.upperBound) повторов"
        }
        if let value = entry.lastWeight, let reps = entry.lastReps {
            return "прошлый раз \(weight(value)) кг × \(reps)"
        }
        return nil
    }
}
