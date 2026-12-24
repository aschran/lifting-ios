import Foundation
import Testing
@testable import WorkoutCore

// From a second independent review: long stretches of training, updates and changes of phone.

@MainActor @Suite struct AfterMonths {
    static let settings = Data(#"{"format":1,"startingWeights":{"squat":225,"row":110}}"#.utf8)

    // Installed, set-up skipped; an update with a rule fix; then connected.
    @Test func a1_updateBeforeConnecting() async throws {
        let g = try Gym(Settings())
        g.restartPhone(logic: 99)
        g.github.files = ["app/settings.json": Self.settings]
        #expect(await g.phone.connect(g.github.goodKey))
        #expect(g.phone.plan(for: .squat) == 225)
    }
    // Connected with example weights, update, real weights put in the file before the first workout.
    @Test func a2_weightsFileChangedAfterUpdate() async throws {
        let g = try Gym(Settings())
        g.github.files = ["app/settings.json": Data(#"{"format":1,"startingWeights":{"squat":100}}"#.utf8)]
        #expect(await g.phone.connect(g.github.goodKey))
        g.restartPhone(logic: 99)
        g.github.files = ["app/settings.json": Self.settings]
        await g.phone.upload()
        #expect(g.phone.plan(for: .squat) == 225)
    }
    // New phone: opened, updated, then connected: history ignored?
    @Test func a3_newPhoneUpdatedBeforeConnecting() async throws {
        let old = try Gym(Settings())
        old.github.files = ["app/settings.json": Self.settings]
        #expect(await old.phone.connect(old.github.goodKey))
        for _ in 1...4 { old.workout(left: 3); old.days(2) }
        await old.phone.upload()
        let new = try Gym(Settings()); new.time = old.time; try FileManager.default.removeItem(at: new.folder.appending(path: "phone")); new.restartPhone(); new.days(1); new.restartPhone(logic: 99)
        new.github.files = old.github.files
        #expect(await new.phone.connect(new.github.goodKey))
        #expect(new.phone.log.workouts.count == 4)
        for rules in Program.slots { #expect(new.phone.savedWeight(rules.slot, rules.exercise) == old.phone.savedWeight(rules.slot, rules.exercise), "\(rules.slot)") }
        #expect(new.phone.letter == old.phone.letter)
    }
    // New phone gets a newer app version straight away: old workouts judged again by new rules?
    @Test func a4_newPhoneWithNewerApp() async throws {
        let old = try Gym(Settings())
        old.github.files = ["app/settings.json": Self.settings]
        #expect(await old.phone.connect(old.github.goodKey))
        for _ in 1...4 { old.workout(left: 3); old.days(2) }
        await old.phone.upload()
        let new = try Gym(Settings()); new.time = old.time
        let p = PhoneModel(store: try FileStore(new.folder.appending(path: "p2")), keys: new.keys, http: new.github, app: "t", program: "9.0", logic: 99, now: { MainActor.assumeIsolated { new.time } })
        new.github.files = old.github.files
        #expect(await p.connect(new.github.goodKey))
        #expect(p.log.workouts.allSatisfy { $0.program == Program.version })
        #expect(p.log.base != nil || p.log.entries.isEmpty, "old workouts are judged by the new rules")
    }
    // Restored from a backup made before the last workout.
    @Test func b1_restoredFromOlderBackup() async throws {
        let g = try Gym()
        #expect(await g.phone.connect(g.github.goodKey))
        g.workout(); await g.phone.upload()
        let backup = g.folder.appending(path: "backup")
        try FileManager.default.copyItem(at: g.folder.appending(path: "phone"), to: backup)
        g.days(1); g.workout(); g.phone.setWeight(300, .squat, .squat); await g.phone.upload()
        #expect(g.phone.letter == .c)
        g.days(1)
        let p = PhoneModel(store: try FileStore(backup), keys: g.keys, http: g.github, app: "t", now: { MainActor.assumeIsolated { g.time } })
        await p.upload()
        #expect(p.log.workouts.count == 2)
        #expect(p.letter == .c)
        p.setWeight(100, .row, .row); await p.upload()
        let text = String(decoding: g.github.files["app/changes.json"]!, as: UTF8.self)
        #expect(text.contains("300"), "a weight set by hand was overwritten in the log")
    }
    // Pain began before a workout done since, reported afterwards.
    @Test func c1_backPainReportedAfterSquatting() throws {
        let g = try Gym()
        g.days(3)
        g.skipTo(.a); g.workout(left: 2)
        g.days(1)
        g.phone.reportBackPain(daysAgo: 2)
        #expect(g.phone.savedWeight(.squat, .squat)! < 180)
    }
    @Test func c2_backPainReportedAfterHipExtensions() throws {
        let g = try Gym()
        for _ in 0..<5 { g.skipTo(.c); g.workout(left: 4); g.days(7) }
        #expect(g.phone.savedWeight(.hipExtension, .hipExtension)! > 0)
        g.skipTo(.a); g.workout(left: 2); g.days(2)      // squats day 0
        g.skipTo(.c); g.workout(left: 2); g.days(1)      // hip extensions day 2, back sore since day 1
        g.phone.reportBackPain(daysAgo: 2)
        #expect(g.phone.savedWeight(.hipExtension, .hipExtension) == 0)
        #expect(g.phone.savedWeight(.squat, .squat)! < 180)
    }
    // a correction and an earlier late set
    @Test func d1_lateSetUndoesACorrection() throws {
        let g = try Gym()
        g.skipTo(.a); g.phone.start(); g.lift(8, left: 2)
        g.linked = false
        g.lift(7, left: 2, on: .watch)          // set 2 on the Watch only
        g.wait(200)
        g.act(.phone, .logged(SetRef(.legCurl, 1), Performance(.legCurl, weight: 90, reps: 12, repsLeft: 1, start: nil, end: g.time + 1)))
        g.act(.phone, .endedEarly(.shortOnTime)); g.phone.finish()
        let id = g.phone.log.workouts[0].id
        g.phone.correct(id, .legCurl, 1, weight: 90, reps: 9, repsLeft: 1, note: "Fixed")
        #expect(g.phone.log[id]![.legCurl]!.sets[0].reps == 9)
        g.linked = true; g.sync(); g.sync()
        #expect(g.phone.log[id]!.doneCount == 3)
        #expect(g.phone.log[id]![.legCurl]!.sets[0].reps == 9)
        #expect(g.phone.log[id]![.legCurl]!.sets[0].note == "Fixed")
    }
    // workoutEnded twice
    @Test func e1_healthTwice() throws {
        let g = try Gym(); var n = 0
        g.phone.workoutEnded = { _, rec in if !rec { n += 1 } }
        g.phone.start(); g.lift(); g.linked = false
        for _ in 0..<2 { g.wait(3000); g.lift(on: .watch) }
        g.act(.watch, .recordingInHealth)
        g.wait(3500)
        g.phone.checkForForgottenWorkout()
        g.linked = true; g.sync()
        while g.phone.session?.state.current != nil { g.lift() }
        g.phone.finish()
        #expect(g.phone.log.workouts.count == 1)
        #expect(n == 0)
    }
    @Test func e2_reopenedThenDeletedStaysInLog() async throws {
        let g = try Gym(); #expect(await g.phone.connect(g.github.goodKey))
        g.phone.start(); g.lift(); g.linked = false
        g.wait(3000); g.lift(on: .watch); g.wait(5000)
        g.phone.checkForForgottenWorkout(); await g.phone.upload()
        #expect(g.github.writes.count == 1)
        g.linked = true; g.sync()
        #expect(g.phone.session != nil)
        g.act(.phone, .deleted); await g.phone.upload()
        let new = try Gym(Settings()); new.github.files = g.github.files
        #expect(await new.phone.connect(new.github.goodKey))
        #expect(new.phone.log.workouts.isEmpty)
    }
    // Watch clock an hour ahead
    @Test func f1_watchClockAhead() throws {
        let g = try Gym()
        g.watch = WatchModel(store: try FileStore(g.folder.appending(path: "w2")), now: { MainActor.assumeIsolated { g.time + 3600 } })
        g.watch.changed = { g.sync() }
        g.phone.start(); g.sync()
        g.watch.perform(.warmedUp(.squat)); g.watch.startSet(timed: true); g.wait(40); g.watch.log(repsLeft: 2)
        g.wait(200)
        #expect(g.state.doneCount == 1)
        #expect(g.state.canStart(at: g.time))
    }
    @Test func h1_unreadableChanges() throws {
        let g = try Gym()
        g.phone.setWeight(300, .squat, .squat)
        let url = g.folder.appending(path: "phone/changes.json")
        try Data("[{\"id\":1}]".utf8).write(to: url)
        g.restartPhone()
        g.phone.setWeight(100, .row, .row)
        #expect(g.phone.unreadableFiles > 0 || g.phone.saveError != nil || (try! FileManager.default.contentsOfDirectory(atPath: g.folder.appending(path: "phone").path)).count > 6)
    }
}
extension PhoneModel { func plan(for s: Slot) -> Double? { nextWeight(s, Program.rules(for: s).exercise)?.weight } }

@MainActor @Suite struct AfterMonthsToo {
    // Sore for a week, kept training, then reports it.
    @Test func c3_soreForAWeek() throws {
        let g = try Gym()
        for _ in 0..<8 { g.workout(left: 4); g.days(2) }
        #expect(g.phone.savedWeight(.hipExtension, .hipExtension) == 0)
        for _ in 0..<8 { g.workout(left: 4); g.days(2) }
        let squat = g.phone.savedWeight(.squat, .squat)!, hip = g.phone.savedWeight(.hipExtension, .hipExtension)!
        g.phone.reportBackPain(daysAgo: 7)
        for _ in 0..<2 { g.phone.backHurts = false; g.workout(); g.days(2) }
        g.days(35 - 4)
        #expect(g.phone.savedWeight(.squat, .squat)! <= squat * 0.8)
        #expect(g.phone.savedWeight(.hipExtension, .hipExtension) == 0)
    }
    // finished on the Watch with a question; app updated before it is answered
    @Test func y1_leftoverAfterUpdate() throws {
        for update in [false, true] {
            let g = try Gym(); var done = false
            for drop in 0..<4 where !done { for l in [Letter.a, .b] where !done {
                g.skipTo(l); g.phone.start()
                while let ref = g.state.current?.ref { g.lift(max(1, g.state[ref.slot]!.now.reps.upperBound - 1 - drop), left: 2) }
                g.watch.finish(); g.days(1)
                done = !g.phone.memory.leftover.isEmpty
            } }
            let id = g.phone.memory.leftover[0]
            if update { g.restartPhone(logic: 99) }
            g.phone.answerFourthSets(id, skip: true); g.phone.closeLeftover(id)
            g.skipTo(.a)
            #expect(g.phone.plan.slots[0].prescription?.sets == 3, "update \(update)")
        }
    }
    @Test func y2_leftoverPainAnswerAfterUpdate() throws {
        for update in [false, true] {
            let g = try Gym(); g.skipTo(.b); g.phone.start(); g.lift()
            g.act(.phone, .hurt(.benchB, .bench, .elsewhere, .stopped, weight: 185))
            while g.state.current != nil { g.lift(on: .watch) }
            g.watch.finish(); let id = g.phone.memory.leftover[0]
            if update { g.restartPhone(logic: 99) }
            #expect(g.phone.log.questions(about: id).count == 1)
            g.phone.edit(id, .benchB) { $0.setLighterWeight(.weight(135), for: .bench) }
            #expect(g.phone.savedWeight(.benchB, .bench) == 135, "update \(update)")
        }
    }
    // first workout, connect in the middle, then My weights for an exercise still to come
    @Test func w1_weightAfterLateConnect() async throws {
        let g = try Gym(Settings()); g.skipTo(.b); g.phone.start(); g.lift(8, left: 2)
        g.github.files = ["app/settings.json": Data(#"{"format":1,"startingWeights":{"row":110}}"#.utf8)]
        #expect(await g.phone.connect(g.github.goodKey))
        let today = g.phone.setWeight(155, .row, .row)
        #expect(!today || g.state[.row]!.weight == 155)
        while g.state.current != nil { g.lift() }
        g.phone.finish()
        #expect(g.phone.savedWeight(.row, .row) == 155)
    }
    // A forgotten workout is saved, the app updates, then the Watch brings its sets.
    @Test func z1_lateSetsAfterUpdate() throws {
        for update in [false, true] {
            let g = try Gym(); g.skipTo(.d); g.phone.start(); g.lift(left: 4); g.linked = false
            while g.watch.session?.state.current != nil { g.lift(left: 4, on: .watch) }
            g.watch.finish(); g.wait(3 * 3600); g.phone.checkForForgottenWorkout()
            if update { g.restartPhone(logic: 99) }
            g.linked = true; g.sync(); g.sync()
            #expect(g.phone.log.workouts[0].doneCount == 9)
            let next: Double = 170.0 + 5.0
            #expect(g.phone.savedWeight(.benchD, .bench) == next, "update \(update)")
        }
    }
    // Two phones: back to the first one, still connected.
    @Test func b2_backToTheOldPhone() async throws {
        let a = try Gym(); #expect(await a.phone.connect(a.github.goodKey))
        a.workout(); a.phone.setWeight(120, .row, .row); await a.phone.upload(); a.days(2)
        let b = try Gym(Settings()); b.time = a.time; b.github.files = a.github.files
        #expect(await b.phone.connect(b.github.goodKey))
        b.workout(); b.phone.setWeight(300, .squat, .squat); await b.phone.upload(); b.days(2)
        a.time = b.time; a.github.files = b.github.files
        a.phone.setWeight(60, .curl, .curl)
        await a.phone.upload()
        #expect(a.phone.log.workouts.count == 2)
        #expect(String(decoding: a.github.files["app/changes.json"]!, as: UTF8.self).contains("300"))
        // the way out he has: connect again
        #expect(await a.phone.connect(a.github.goodKey))
        #expect(a.phone.log.workouts.count == 2, "after connecting again")
        #expect(a.phone.savedWeight(.squat, .squat) == 300, "after connecting again")
    }
    // Both back-pain paths, seen from the phone.
    @Test func p1_duringSquatsThenStillSore() throws {
        let g = try Gym()
        func hurtSquat() {
            g.skipTo(.a); g.phone.start(); g.lift(8, left: 2)
            g.act(.phone, .hurt(.squat, .squat, .lowerBack, .switched, weight: g.state[.squat]!.weight))
            #expect(g.state[.squat]!.exercise == .beltSquat)
            while g.state.current != nil { g.lift() }
            g.phone.finish()
        }
        hurtSquat(); #expect(g.phone.backBreaks.breaks.isEmpty)
        for _ in 0..<2 { g.days(1); g.phone.backHurts = false; g.workout() }
        #expect(g.phone.plan(for: .squat)! < 180 && g.phone.plan(for: .squat)! > 160)
        g.days(1); hurtSquat(); g.days(1); g.phone.reportBackPain(daysAgo: 0)
        #expect(g.phone.backBreaks.breaks.map(\.0) == [.squat])
        for _ in 0..<2 { g.days(1); g.phone.backHurts = false; g.workout() }
        g.days(30); g.skipTo(.a)
        #expect(g.phone.plan.slots[0].prescription?.exercise == .squat)
        g.workout(); g.days(1); g.phone.reportBackPain(daysAgo: 0)
        for _ in 0..<2 { g.days(1); g.phone.backHurts = false; g.workout() }
        g.days(300); g.skipTo(.a)
        #expect(g.phone.plan.slots[0].prescription?.exercise == .beltSquat)
        #expect(g.phone.plan.slots[0].change?.contains("for good") == true)
    }
    // The empty start of rules from a3 also replaces nothing but stays in the log for every later phone.
    @Test func a5_poisonedLog() async throws {
        let old = try Gym(); #expect(await old.phone.connect(old.github.goodKey))
        for _ in 1...4 { old.workout(left: 4); old.days(2) }
        await old.phone.upload()
        let new = try Gym(Settings()); new.time = old.time; try FileManager.default.removeItem(at: new.folder.appending(path: "phone")); new.restartPhone(); new.days(1); new.restartPhone(logic: 99); new.github.files = old.github.files
        #expect(await new.phone.connect(new.github.goodKey))
        #expect(new.phone.savedWeight(.benchB, .bench) == old.phone.savedWeight(.benchB, .bench))
    }
    // Sore since Sunday, squatted Monday, reported Tuesday. Then the pain goes away.
    @Test func c4_squatsComeBackAtFullWeight() throws {
        let g = try Gym(); g.days(3); g.skipTo(.a); g.workout(); g.days(1)
        g.phone.reportBackPain(daysAgo: 2)
        for _ in 0..<2 { g.phone.backHurts = false; g.workout(); g.days(1) }
        g.skipTo(.a)
        #expect(g.phone.plan(for: .squat)! < 180)
    }
    // still nothing found: does the next workout go on from there?
    @Test func q1_findingGoesOn() throws {
        let g = try Gym(Settings()); g.skipTo(.c); g.phone.start()
        while let ref = g.state.current?.ref {
            if ref.slot == .crunch { g.lift(18, left: 4) } else { g.lift() }
        }
        let last = g.state[.crunch]!.doneSets.last!.set.weight
        g.phone.finish(); g.days(7); g.skipTo(.c); g.phone.start()
        #expect(g.state[.crunch]!.weight >= last)
    }
}

/// Months of made-up training with every exception mixed in.
@MainActor @Suite struct Seasons {
    @Test(arguments: 0..<4) func season(_ seed: Int) async throws {
        var r = Seeded(UInt64(seed) &* 104729 + 5)
        func one(in n: Int) -> Bool { Int.random(in: 0..<n, using: &r) == 0 }
        var settings = invented
        settings.repeatedPain = [.crunch: .drop, .legExtension: .restart(at: 35)]
        settings.gentleStarts = [.facePull: .init(workouts: 2, sets: 1, repsLeft: 4)]
        let g = try Gym(seed % 3 == 0 ? Settings() : settings)
        #expect(await g.phone.connect(g.github.goodKey))
        var logic = 1, finished = 0, deleted = 0
        for w in 0..<24 {
            g.time += Double([1, 1, 2, 2, 3, 1, 2, 4, one(in: 4) ? 24 : 2, one(in: 6) ? 60 : 1].randomElement(using: &r)!) * 86400 + Double.random(in: -30000...30000, using: &r)
            if one(in: 8) { g.phone.reportBackPain(daysAgo: Int.random(in: 0...7, using: &r)) }
            if one(in: 6), let rules = Program.slots.randomElement(using: &r) {
                g.phone.setWeight(Double(Int.random(in: 10...50, using: &r) * 5), rules.slot, one(in: 3) ? rules.replacement ?? rules.exercise : rules.exercise)
            }
            if one(in: 5), let old = g.phone.log.workouts.randomElement(using: &r), let e = old.exercises.randomElement(using: &r), let s = e.sets.filter(\.isDone).randomElement(using: &r) {
                let before = Program.slots.map { g.phone.savedWeight($0.slot, $0.exercise) }
                let superseded = g.phone.log.isSuperseded(old, e.slot, s.exercise)
                g.phone.correct(old.id, e.slot, s.number, weight: s.weight! + 5, reps: 3, repsLeft: 0, note: "")
                if superseded { #expect(before == Program.slots.map { g.phone.savedWeight($0.slot, $0.exercise) }, "superseded edit moved a weight, seed \(seed)") }
            }
            if one(in: 7) { g.skipTo(Letter.allCases.randomElement(using: &r)!) }
            if g.phone.plan.asksAboutBack { g.phone.backHurts = [false, false, false, true, nil].randomElement(using: &r)! }
            if one(in: 15) { // an app update; weights must not move
                let day = g.phone.today, before = Letter.allCases.map { g.phone.log.coach.plan(on: day, letter: $0) }
                logic += 1; let back = g.phone.backHurts
                g.restartPhone(logic: logic); g.phone.backHurts = back
                #expect(before == Letter.allCases.map { g.phone.log.coach.plan(on: day, letter: $0) }, "update moved a plan, seed \(seed)")
            }
            let promised = g.phone.plan
            g.phone.start()
            #expect(g.state.beginning.plan == promised)
            var steps = 0, hand0 = ""
            while let state = g.phone.session?.state, let ref = state.current?.ref {
                steps += 1; if steps > 200 { Issue.record("stuck seed \(seed) \(ref) \(state.phase) \(state.order) \(state.lines.map(\.sets.count)) lift\(hand0)"); return }
                let hand: Gym.Hand = g.linked && one(in: 2) && g.watch.session != nil ? .watch : .phone
                let pickN = Int.random(in: 0..<60, using: &r); hand0 += " \(pickN)"
                switch pickN {
                case 0:
                    let line = state[ref.slot]!
                    g.act(.phone, .hurt(ref.slot, line.exercise, one(in: 3) ? .lowerBack : .elsewhere, [.wentLighter, .shorterRange, .switched, .stopped].randomElement(using: &r)!, weight: line.weight))
                    if one(in: 2) { g.act(.phone, .answeredPain(ref.slot, line.exercise, [Pain.PainFree.none, .notTried, .weight(max(0, line.weight - 10))].randomElement(using: &r)!)) }
                case 1: g.act(.phone, .changedWeight(ref.slot, max(5, state[ref.slot]!.weight + [-10, -5, 5, 10].randomElement(using: &r)!)))
                        if one(in: 2) { g.act(.phone, .answeredWeight(ref.slot, state[ref.slot]!.exercise, [.keep, .notAvailable, .backToPlan].randomElement(using: &r)!)) }
                case 2: g.act(.phone, .replaced(ref.slot))
                case 3: g.act(.phone, .skipped([ref], .tooTired))
                case 4: g.act(.phone, .ordered(state.order.shuffled(using: &r)))
                case 5 where one(in: 4): g.act(.phone, .endedEarly(.shortOnTime))
                case 6: g.phone.setWeight(Double(Int.random(in: 10...50, using: &r) * 5), ref.slot, state[ref.slot]!.exercise)
                default:
                    let top = state[ref.slot]!.now.reps.upperBound
                    g.lift(max(0, top - Int.random(in: 0...(one(in: 8) ? 7 : 2), using: &r)), left: Int.random(in: 1...4, using: &r), on: hand)
                    if let q = g.phone.verdict.machineQuestion, one(in: 2) {
                        g.act(one(in: 2) ? .phone : .watch, .answeredNextWeight(q.exercise, above: q.above, guess: q.guess, real: [nil, q.guess, q.guess + 5].randomElement(using: &r)!))
                    }
                }
            }
            if one(in: 25) { g.act(.phone, .deleted); deleted += 1 } else {
                if one(in: 2) { g.phone.finish() } else if g.watch.session != nil { g.watch.finish() } else { g.phone.finish() }
                finished += 1
                let id = g.phone.memory.nextTime
                if let id { for next in g.phone.log.nextTime(after: id) where !next.isPaused {
                    #expect(next.weight == g.phone.nextWeight(next.slot, next.exercise)?.weight)
                } }
            }
            #expect(g.phone.session == nil && g.watch.session == nil)
            #expect(g.phone.log.workouts.count == finished)
            await g.phone.upload()
            #expect(g.phone.waiting == 0)
            #expect(g.github.files.keys.count { $0.contains("workouts/") } == finished)
            // Every weight can be shown and is sensible.
            for letter in Letter.allCases { for p in g.phone.log.coach.plan(on: g.phone.today, letter: letter).slots.compactMap(\.prescription) {
                #expect((p.weight ?? 0) >= 0 && !p.reason.isEmpty)
            } }
            if w % 12 == 11 {
                let new = try Gym(Settings()); new.time = g.time; new.github.files = g.github.files
                let p = PhoneModel(store: try FileStore(new.folder.appending(path: "p2")), keys: new.keys, http: new.github, app: "test", logic: logic, now: { MainActor.assumeIsolated { new.time } })
                if g.phone.log.base == nil { p.preset(g.phone.log.settings) }
                #expect(await p.connect(new.github.goodKey))
                #expect(p.log.workouts == g.phone.log.workouts); #expect(Set(p.log.changes.map(\.id)) == Set(g.phone.log.changes.map(\.id)))
                for l in Letter.allCases { #expect(p.log.coach.plan(on: g.phone.today, letter: l) == g.phone.log.coach.plan(on: g.phone.today, letter: l), "restored plan differs seed \(seed) \(l)") }
            }
        }
    }
}
extension PhoneModel { func preset(_ s: Settings) { log.settings = s } }
