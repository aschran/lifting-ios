import Testing
@testable import Progression

/// Judges many made-up histories and compares the results with those of the same `logicVersion`.
@Suite struct LogicVersion {
    /// If the test fails because the rules were changed on purpose, raise `Program.logicVersion` and put the
    /// new numbers here. Without that, everyone's old workouts would be judged again.
    static let expected = (version: 1, fingerprint: 16_652_907_362_098_899_313 as UInt64)

    @Test func raisedWheneverResultsChange() {
        var state: UInt64 = 42
        func random(_ range: ClosedRange<Int>) -> Int {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return range.lowerBound + Int(state % UInt64(range.count))
        }
        var fingerprint: UInt64 = 0xcbf2_9ce4_8422_2325
        func add(_ text: String) { for byte in text.utf8 { fingerprint = (fingerprint ^ UInt64(byte)) &* 0x100_0000_01b3 } }

        for _ in 0..<36 {
            var settings = Settings(repeatedPain: [.crunch: .drop, .facePull: .restart(at: 35)])
            for rules in Program.slots {
                settings.startingWeights[.init(rules.slot, rules.exercise)] = rules.exercise.isBodyweight ? 0 : Double(random(12...40) * 5)
                if let other = rules.replacement { settings.startingWeights[.init(rules.slot, other)] = Double(random(8...30) * 5) }
            }
            var log: [LogEntry] = [], day = start
            for _ in 0..<40 {
                day = day + (random(1...12) == 1 ? [random(18...24), random(52...58)][random(0...1)] : random(1...3))
                let plan = Coach(settings: settings, log: log).plan(on: day)
                var workout = Workout(day, plan.letter, sets: [], backHurts: plan.asksAboutBack ? random(1...4) == 1 : nil)
                for slot in plan.slots {
                    guard let todo = slot.prescription else { continue }
                    let weight = todo.weight ?? Double(random(8...20) * 5)
                    // Some days go badly, and going lighter partway is common then.
                    let isBadDay = random(1...6) == 1
                    let lighter = random(1...(isBadDay ? 3 : 20)) == 1 ? max(0, weight - 20) : weight
                    for number in 0..<todo.sets where random(1...25) > 1 {
                        workout.sets.append(LoggedSet(slot.slot, todo.exercise, weight: number == 0 ? weight : lighter,
                                                      reps: max(0, todo.reps.upperBound - random(isBadDay ? 3...8 : 0...3)), repsLeft: random(0...4)))
                    }
                    if lighter != weight { workout.handChanges.append(HandChange(slot.slot, todo.exercise, random(1...2) == 1 ? .todayOnly : .fromNowOn)) }
                    if random(1...40) == 1 {
                        workout.pains.append(Pain(slot.slot, todo.exercise, random(1...3) == 1 ? .lowerBack : .elsewhere,
                                                  painFree: random(1...2) == 1 ? .notTried : .none))
                    }
                }
                log.append(.workout(workout))
                for slot in plan.slots { add("\(slot.prescription?.weight ?? -1),") }
                if random(1...40) == 1 { log.append(.backPain(began: day)) }
            }
            let coach = Coach(settings: settings, log: log)
            for rules in Program.slots {
                let plan = coach.plan(for: rules.slot, on: day + 2)
                add("\(rules.slot.rawValue) \(plan.prescription?.exercise.id ?? "-") \(plan.prescription?.weight ?? -1) \(plan.returns?.number ?? 0);")
            }
        }
        #expect(Program.logicVersion == Self.expected.version)
        #expect(fingerprint == Self.expected.fingerprint, "The rules judge workouts differently now. See the note above.")
    }
}
