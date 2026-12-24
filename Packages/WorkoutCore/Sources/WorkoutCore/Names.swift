import Foundation

extension Exercise {
    /// On the phone.
    public var title: String {
        switch self {
        case .squat: "Squat"
        case .legCurl: "Leg curl"
        case .facePull: "Face pull"
        case .bench: "Bench"
        case .row: "Row"
        case .triceps: "Triceps"
        case .curl: "Curl"
        case .legExtension: "Leg extension"
        case .hipExtension: "Hip extension"
        case .crunch: "Crunch"
        case .calfRaise: "Calf raise"
        case .chinUp: "Chin-ups"
        case .lateralRaise: "Lateral raise"
        case .beltSquat: "Belt squat"
        case .lyingLegCurl: "Lying leg curl"
        case .rearDelt: "Rear delt machine"
        case .chestPress: "Chest press machine"
        case .otherRow: "Another chest-pad row"
        case .pushdown: "Rope pushdown"
        case .hipThrust: "Hip thrust"
        case .pulldown: "Lat pulldown"
        case .dumbbellRaise: "Dumbbell raises"
        }
    }

    /// On the Watch and in the pop-up, where space is short.
    public var shortTitle: String {
        switch self {
        case .legExtension: "Leg ext"
        case .hipExtension: "Hip ext"
        case .lateralRaise: "Lat raise"
        case .chestPress: "Chest press"
        case .otherRow: "Other row"
        case .pushdown: "Pushdown"
        case .pulldown: "Pulldown"
        case .lyingLegCurl: "Lying curl"
        case .rearDelt: "Rear delt"
        case .dumbbellRaise: "DB raises"
        default: title
        }
    }

    /// In the middle of a sentence.
    public var inSentence: String { title.prefix(1).lowercased() + title.dropFirst() }
    public var isPlural: Bool { self == .chinUp || self == .dumbbellRaise }
    public var isBarbell: Bool { self == .squat || self == .bench }

    /// "185 lb", "+15 lb" or "Bodyweight".
    public func label(_ weight: Double) -> String {
        if isBodyweight && weight == 0 { return "Bodyweight" }
        return shortLabel(weight) + " lb"
    }

    /// "185", "+15" or "BW".
    public func shortLabel(_ weight: Double) -> String {
        if isBodyweight { return weight == 0 ? "BW" : "+" + Self.number(weight) }
        return Self.number(weight)
    }

    /// What someone typed, with a comma or a point. `nil` if it can't be a weight.
    public static func typedWeight(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
            .flatMap { (0..<2000).contains($0) ? $0 : nil }
    }

    public static func number(_ weight: Double) -> String {
        weight == weight.rounded() ? "\(Int(weight))" : "\(weight)"
    }
}

extension Letter {
    public var title: String {
        switch self {
        case .a, .c: "\(rawValue): lower"
        case .b, .d: "\(rawValue): upper"
        }
    }
}

public func repsLeftLabel(_ left: Int) -> String { left >= 4 ? "4+" : "\(left)" }

extension Prescription {
    /// "8 reps · 2 RIR". Only the top of the range.
    public var targetLabel: String { "\(reps.upperBound) reps · \(repsLeft) RIR" }
    /// VoiceOver.
    public var spokenTarget: String { "Target: \(reps.upperBound) reps with \(repsLeft) in reserve" }
}

extension Performance {
    public var label: String { "\(reps) reps" + (repsLeft.map { " · \(repsLeftLabel($0)) RIR" } ?? "") }
}

extension SetRecord {
    public var label: String {
        if let skipped { return "Skipped: \(skipped.label.lowercased())" }
        return "\(reps ?? 0) reps" + (repsLeft.map { " · \(repsLeftLabel($0)) RIR" } ?? "")
    }
}

/// "2 sets", "1 set"
public func count(_ n: Int, _ noun: String = "set") -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }
