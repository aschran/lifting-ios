import Foundation
import Testing
@testable import WorkoutCore

@MainActor @Suite struct FoundInFourthReviewToo {
    @Test func a2_findingGoesAboveTheWeightThatHurt() throws {
        var s = invented; s.startingWeights[.init(.legExtension, .legExtension)] = nil
        let g = try Gym(s); g.skipTo(.c); g.phone.start()
        g.act(.phone, .changedWeight(.legExtension, 100))
        g.act(.phone, .hurt(.legExtension, .legExtension, .elsewhere, .wentLighter, weight: 100))
        g.act(.phone, .changedWeight(.legExtension, 95)); g.lift(15, left: 4)
        #expect(g.state[.legExtension]!.weight < 100)
    }
    // Pain during squats (no four weeks), the return at 170, then back pain four days later from something else.
    @Test func c3_backPainFourDaysAfterLighterSquats() throws {
        let g = try Gym(); g.phone.start(); g.lift()
        g.act(.phone, .hurt(.squat, .squat, .lowerBack, .switched, weight: 225))
        while g.state.current != nil { g.lift() }; g.phone.finish()
        for _ in 1...3 { g.days(3); g.phone.backHurts = false; g.workout() }
        g.days(2); let used = g.phone.plan(for: .squat)!; g.workout()
        let climbed = g.phone.savedWeight(.squat, .squat)!
        g.days(4); g.phone.reportBackPain(daysAgo: 0)
        #expect(g.phone.savedWeight(.squat, .squat)! <= used * 0.78)
    }
    // Hurt at 170 the first time and again below; then back pain four days later.
    @Test func c4_heavierThanLast() throws {
        let g = try Gym(); g.phone.start(); g.lift()
        func hurtSquat(_ w: Double) { g.act(.phone, .hurt(.squat, .squat, .lowerBack, .switched, weight: w)); while g.state.current != nil { g.lift() }; g.phone.finish() }
        hurtSquat(225)
        for _ in 1...3 { g.days(3); g.phone.backHurts = false; g.workout() }
        g.days(3); g.phone.start(); g.lift(); hurtSquat(170)
        for _ in 1...3 { g.days(3); g.phone.backHurts = false; g.workout() }
        g.days(3); let used = g.phone.plan(for: .squat)!; g.workout()
        g.days(4); g.phone.reportBackPain(daysAgo: 0)
        #expect(g.phone.savedWeight(.squat, .squat)! <= used * 0.78)
    }
    @Test func f_listFromYesterday() throws {
        let g = try Gym(); g.skipTo(.c); g.workout(); g.days(1); g.phone.reportBackPain(daysAgo: 0)
        g.days(1); g.phone.backHurts = false; g.skipTo(.c); g.phone.start()
        while g.state.current!.ref.slot != .hipExtension { g.lift() }
        g.act(.phone, .hurt(.hipExtension, .hipThrust, .elsewhere, .stopped, weight: 200))
        while g.state.current != nil { g.lift() }; g.phone.finish()
        for _ in 1...3 { g.days(2); if g.phone.plan.asksAboutBack { g.phone.backHurts = false }; g.skipTo(.b); g.workout() }
        g.skipTo(.c)
        let until = g.phone.backBreaks.breaks[0].1
        g.days(until - g.phone.today)
        g.phone.start()
        #expect(g.state.order.contains { $0.slots == [.hipExtension] })
    }
    @Test func k2_chinUpsFindingNoCheck() throws {
        let g = try Gym(); g.skipTo(.d); g.workout(); g.days(70); g.skipTo(.d); g.phone.start()
        while g.state.current!.ref.slot != .chinUp { g.lift() }
        #expect(g.state.phase != .ready)
    }
    @Test func o_lateAnswer() throws {
        let g = try Gym(); var asked: UUID?
        for drop in 0..<4 where asked == nil { for l in [Letter.a, .b] where asked == nil {
            g.skipTo(l); g.phone.start()
            while let ref = g.state.current?.ref { g.lift(max(1, g.state[ref.slot]!.now.reps.upperBound - 1 - drop), left: 2) }
            let q = g.phone.session!.questions(now: g.time).contains { $0.id == "fourthSets" }
            g.watch.finish(); if q { asked = g.phone.log.workouts.last!.id }
            g.days(q ? 9 : 2)
        } }
        let id = try #require(asked)
        #expect(g.phone.memory.leftover.contains(id))
        g.phone.answerFourthSets(id, skip: true)
        func sets(_ d: Int) -> Int { g.phone.log.coach.plan(for: .squat, on: g.phone.today + d).prescription!.sets }
        #expect(sets(12) == 3)
    }
    @Test func v_noWayBackToChinUps() throws {
        var s = invented; s.startingWeights[.init(.chinUp, .chinUp)] = 0
        let g = try Gym(s)
        for _ in 1...2 { g.skipTo(.d); g.workout { s, _ in s == .chinUp ? 4 : nil }; g.days(5) }
        g.skipTo(.d)
        g.phone.setWeight(2.5, .chinUp, .chinUp)
        #expect(g.phone.plan.slots[1].prescription!.exercise == .chinUp || g.phone.plan.slots[1].replacement?.exercise == .chinUp)
    }
    // Bench at half weight hurts too.
    @Test func w_halfHurtsAgain() throws {
        let g = try Gym()
        func pain(_ w: Double) { g.skipTo(.b); g.phone.start(); g.lift(); g.act(.phone, .hurt(.benchB, .bench, .elsewhere, .switched, weight: w)); while g.state.current != nil { g.lift() }; g.act(.phone, .answeredPain(.benchB, .bench, .none)); g.phone.finish(); g.days(3) }
        pain(185)
        for _ in 1...2 { g.skipTo(.b); g.workout(); g.days(3) }
        g.skipTo(.b); let half = g.phone.plan(for: .benchB)!
        pain(half)
        #expect(g.phone.savedWeight(.benchB, .bench)! < half)
    }
}
extension PhoneModel { func plan(for s: Slot, _ g: Gym) -> Double? { plan(for: s) } }
