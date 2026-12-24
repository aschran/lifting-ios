import Foundation
import Testing
@testable import WorkoutCore

private struct RNG: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
}

@MainActor @Suite struct RestartsAndCorrections {
    /// Corrections, late Watch sets and restarts must never change what is saved, or lose a set.
    @Test(arguments: [3, 7, 18, 24]) func restartsChangeNothing(_ seed: Int) throws {
        var r = RNG(s: UInt64(seed) &* 0x9E3779B97F4A7C15 | 1); for _ in 0..<5 { _ = r.next() }
        func one(_ n: Int) -> Bool { Int.random(in: 0..<n, using: &r) == 0 }
        let g = try Gym(); var logged: [UUID: Int] = [:], fixed: [String: Double] = [:]
        for _ in 0..<14 {
            g.linked = true; g.sync(); g.phone.start(); let id = g.state.id; var n = 0
            while true {
                let hand: Gym.Hand = one(2) || g.watch.session?.state.id != id ? .phone : .watch
                if one(12) { g.linked.toggle(); if g.linked { g.sync() } }
                if one(15) { g.restartPhone(); if g.linked { g.sync() } }
                if one(15) { g.restartWatch(); if g.linked { g.sync() } }
                guard let s = g.seen(hand), let c = s.current else { break }
                if one(14) { g.act(hand, .skipped([c.ref], .tooTired)); continue }
                if one(20), !s.isEmpty { g.act(hand, .hurt(c.ref.slot, s[c.ref.slot]!.exercise, one(3) ? .lowerBack : .elsewhere, .switched, weight: s[c.ref.slot]!.weight)); continue }
                if one(15) { g.act(hand, .changedWeight(c.ref.slot, s[c.ref.slot]!.weight + 5)); continue }
                g.lift(Int.random(in: 4...12, using: &r), left: Int.random(in: 0...4, using: &r), on: hand); n += 1
            }
            if g.seen(.phone) != nil, one(2) { g.phone.finish() } else if g.seen(.watch) != nil { g.watch.finish() } else if g.phone.session != nil { g.phone.finish() }
            // Corrections before the devices meet again.
            if g.phone.session == nil, let w = g.phone.log.workouts.randomElement(using: &r), let rec = w.exercises.randomElement(using: &r), let set = rec.sets.first(where: \.isDone), one(2) {
                let new = set.weight! + 1
                _ = g.phone.correct(w.id, rec.slot, set.number, weight: new, reps: set.reps, repsLeft: set.repsLeft, note: "fixed")
                fixed["\(w.id) \(rec.slot) \(set.number)"] = new
            }
            g.linked = true; g.sync(); g.wait(3 * 3600); g.phone.checkForForgottenWorkout(); g.watch.checkForForgottenWorkout(); g.sync(); g.sync()
            #expect(g.phone.session == nil)
            logged[id] = n
            let before = g.phone.log
            g.restartPhone(); 
            #expect(g.phone.log.workouts == before.workouts)
            g.sync()
            #expect(g.phone.log.workouts == before.workouts)
            g.days(Int.random(in: 1...3, using: &r)); if g.phone.plan.asksAboutBack { g.phone.backHurts = false }
        }
        for (k, v) in fixed {
            let p = k.split(separator: " ").map(String.init)
            #expect(g.phone.log[UUID(uuidString: p[0])!]?[Slot(rawValue: p[1])!]?.sets.first { $0.number == Int(p[2]) }?.weight == v)
        }
        // Sets logged on both devices apart can be the same set, so count what the journals know.
        let store = try FileStore(g.folder.appending(path: "phone"))
        for w in g.phone.log.workouts { #expect(w.doneCount == WorkoutState(store.events(of: w.id))!.doneCount) }
    }
}
