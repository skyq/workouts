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
