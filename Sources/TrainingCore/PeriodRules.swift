import Foundation

public enum PeriodRules {
    public static let periods = 1...4
    public static let minReps = [8, 6, 5, 4]
    public static let maxReps = [10, 7, 6, 5]
    public static let defaultSteps: [Decimal] = [-10, -5, Decimal(string: "-2.5")!]
    public static let minWorkingSets = 2

    public static func weights(goal: Decimal, steps: [Decimal]) -> [Decimal] {
        [goal + steps[0], goal + steps[1], goal + steps[2], goal]
    }

    public static func repsRange(period: Int) -> ClosedRange<Int> {
        minReps[period - 1]...maxReps[period - 1]
    }

    /// Зачёт: не менее двух рабочих подходов, все с повторами не ниже минимума периода.
    public static func isCredited(workingReps: [Int], period: Int) -> Bool {
        workingReps.count >= minWorkingSets && workingReps.allSatisfy { $0 >= minReps[period - 1] }
    }
}
