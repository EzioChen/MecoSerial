import Foundation

enum BaudRate {
    static let minimum = 1
    static let maximum = 2_000_000
    static let `default` = 115_200

    static let presets: [Int] = [
        300,
        1200,
        2400,
        4800,
        9600,
        19_200,
        38_400,
        57_600,
        115_200,
        230_400,
        460_800,
        921_600,
        1_000_000,
        1_500_000,
        2_000_000,
    ]

    static func clamp(_ value: Int) -> Int {
        min(max(value, minimum), maximum)
    }

    static func parse(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Int(trimmed) else {
            return nil
        }
        guard (minimum ... maximum).contains(value) else {
            return nil
        }
        return value
    }

    static func formatted(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
