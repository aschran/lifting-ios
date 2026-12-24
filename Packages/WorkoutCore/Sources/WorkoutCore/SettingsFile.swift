import Foundation

/// The private settings file, `app/settings.json` in the log. The format is described in FORMATS.md.
public struct SettingsFile: Sendable {
    public struct Mistake: Error, Equatable, CustomStringConvertible {
        public let description: String
    }

    private struct Contents: Codable {
        struct Gentle: Codable { var workouts: Int; var sets: Int; var repsLeft: Int }
        struct Restart: Codable { var restartAt: Double }
        enum Repeated: Codable {
            case drop, restart(Double)

            init(from decoder: any Decoder) throws {
                if let text = try? decoder.singleValueContainer().decode(String.self) {
                    guard text == "drop" else {
                        throw Mistake(description: "repeatedPain must be \"drop\" or {\"restartAt\": weight}.")
                    }
                    self = .drop
                } else {
                    self = .restart(try Restart(from: decoder).restartAt)
                }
            }

            func encode(to encoder: any Encoder) throws {
                switch self {
                case .drop:
                    var container = encoder.singleValueContainer()
                    try container.encode("drop")
                case .restart(let weight): try Restart(restartAt: weight).encode(to: encoder)
                }
            }
        }

        var format: Int
        var startingWeights: [String: Double]?
        var machineWeights: [String: [Double]]?
        var gentleStarts: [String: Gentle]?
        var repeatedPain: [String: Repeated]?
    }

    public static func read(_ data: Data) throws -> Settings {
        let file: Contents
        do {
            file = try JSONDecoder().decode(Contents.self, from: data)
        } catch let mistake as Mistake {
            throw mistake
        } catch {
            throw Mistake(description: "The file isn't written as expected.")
        }
        guard file.format == 1 else { throw Mistake(description: "Format \(file.format) needs a newer app.") }

        func slot(_ name: String) throws -> Slot {
            guard let slot = Slot(rawValue: name) else { throw Mistake(description: "There is no line called \(name).") }
            return slot
        }
        var settings = Settings()
        for (name, weight) in file.startingWeights ?? [:] {
            // "squat", or "squat.beltSquat" for a replacement.
            let parts = name.split(separator: ".").map(String.init)
            let slot = try slot(parts.first ?? "")
            let rules = Program.rules(for: slot)
            let exercise = parts.count == 1 ? rules.exercise : Exercise(id: parts[1])
            guard let exercise, exercise == rules.exercise || exercise == rules.replacement, parts.count < 3 else {
                throw Mistake(description: "\(name) isn't in the program.")
            }
            guard weight >= 0, weight < 2000 else { throw Mistake(description: "\(name) has an impossible weight.") }
            settings.startingWeights[.init(slot, exercise)] = weight
        }
        for (name, weights) in file.machineWeights ?? [:] {
            guard let exercise = Exercise(id: name) else { throw Mistake(description: "There is no exercise called \(name).") }
            settings.weights[exercise] = Weights(known: weights, for: exercise)
        }
        for (name, gentle) in file.gentleStarts ?? [:] {
            settings.gentleStarts[try slot(name)] = .init(workouts: gentle.workouts, sets: gentle.sets, repsLeft: gentle.repsLeft)
        }
        for (name, rule) in file.repeatedPain ?? [:] {
            settings.repeatedPain[try slot(name)] = switch rule {
            case .drop: .drop
            case .restart(let weight): .restart(at: weight)
            }
        }
        return settings
    }
}
