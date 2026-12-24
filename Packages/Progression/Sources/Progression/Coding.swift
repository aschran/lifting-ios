// How values are written in files. Exercises use their short code name, so that a display name can change
// without breaking old files. Days are written as "2030-01-07".

extension Exercise: Codable {
    /// "legCurl". Never changes, because files use it.
    public var id: String { String(describing: self) }

    public init?(id: String) {
        guard let found = Self.allCases.first(where: { $0.id == id }) else { return nil }
        self = found
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let id = try container.decode(String.self)
        guard let found = Self(id: id) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "No exercise called \(id)")
        }
        self = found
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }
}

extension CalendarDay {
    /// "2030-01-07"
    public init?(_ text: String) {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(parts[0], parts[1], parts[2])
        guard description == text else { return nil }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let day = Self(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a day: \(text)")
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// Written as runs of even steps, [first, step, count], because a machine's list is long but regular.
extension Weights: Codable {
    private enum Keys: String, CodingKey { case all, known }

    private static func runs(_ weights: [Double]) -> [[Double]] {
        var runs: [[Double]] = []
        for weight in weights {
            if let run = runs.last {
                let next = run[0] + run[1] * run[2]
                if run[2] == 1 {
                    runs[runs.count - 1] = [run[0], weight - run[0], 2]
                    continue
                } else if next == weight {
                    runs[runs.count - 1][2] += 1
                    continue
                }
            }
            runs.append([weight, 0, 1])
        }
        return runs
    }

    private static func list(_ runs: [[Double]]) -> [Double] {
        runs.filter { $0.count == 3 }.flatMap { run in (0..<max(0, Int(run[2]))).map { run[0] + run[1] * Double($0) } }
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        self.init(all: Self.list(try values.decode([[Double]].self, forKey: .all)),
                  known: Set(Self.list(try values.decode([[Double]].self, forKey: .known))))
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Keys.self)
        try values.encode(Self.runs(all), forKey: .all)
        try values.encode(Self.runs(known.sorted()), forKey: .known)
    }
}

// Lists by exercise or slot are written with names, in a fixed order, so that the same state always gives the
// same file.
private struct Name: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension Slot: CodingKeyRepresentable {}

extension Exercise: CodingKeyRepresentable {
    public var codingKey: any CodingKey { Name(stringValue: id) }
    public init?(codingKey: some CodingKey) { self.init(id: codingKey.stringValue) }
}

/// "squat.beltSquat"
extension Settings.Key: CodingKeyRepresentable {
    public var codingKey: any CodingKey { Name(stringValue: "\(slot.rawValue).\(exercise.id)") }

    public init?(codingKey: some CodingKey) {
        let parts = codingKey.stringValue.split(separator: ".").map(String.init)
        guard parts.count == 2, let slot = Slot(rawValue: parts[0]), let exercise = Exercise(id: parts[1]) else { return nil }
        self.init(slot, exercise)
    }
}
