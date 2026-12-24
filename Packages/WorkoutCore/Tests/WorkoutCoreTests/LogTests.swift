import Foundation
import Testing
@testable import WorkoutCore

@MainActor @Suite struct PrivateLog {
    static let example = """
    {
      "format": 1,
      "startingWeights": { "squat": 225, "squat.beltSquat": 100, "row": 110 },
      "machineWeights": { "row": [100, 110, 125] },
      "gentleStarts": { "facePull": { "workouts": 2, "sets": 1, "repsLeft": 4 } },
      "repeatedPain": { "crunch": "drop", "legExtension": { "restartAt": 35 } }
    }
    """

    @Test func readsTheSettingsFile() throws {
        let settings = try SettingsFile.read(Data(Self.example.utf8))
        #expect(settings.startingWeights[.init(.squat, .beltSquat)] == 100)
        #expect(settings.gentleStarts[.facePull] == .init(workouts: 2, sets: 1, repsLeft: 4))
        #expect(settings.repeatedPain == [.crunch: .drop, .legExtension: .restart(at: 35)])
        let step = try #require(Coach(settings: settings, log: []).stepUp(from: 110, in: .row))
        #expect(step.weight == 125 && step.isBig)
        for bad in ["{}", "{\"format\":2}", "{\"format\":1,\"startingWeights\":{\"sqat\":1}}",
                    "{\"format\":1,\"startingWeights\":{\"squat.curl\":1}}", "{\"format\":1,\"repeatedPain\":{\"crunch\":\"x\"}}"] {
            #expect(throws: SettingsFile.Mistake.self) { try SettingsFile.read(Data(bad.utf8)) }
        }
    }

    @Test func connectingLoadsWeightsAndUploadsWhatWaits() async throws {
        let gym = try Gym(Settings())
        gym.github.files = [GitHubLog.settingsPath: Data(Self.example.utf8), "data.json": Data("old".utf8), "data-v2.json": Data("old".utf8)]
        #expect(await gym.phone.connect("  \(gym.github.goodKey)\n"))
        #expect(gym.phone.plan.slots[0].prescription?.weight == 225)
        #expect(gym.phone.memory.connection?.owner == "someone")
        #expect(gym.phone.memory.connection?.ends != nil)
        gym.workout()
        #expect(gym.phone.waiting == 1)
        await gym.phone.upload()
        #expect(gym.phone.waiting == 0)
        let path = GitHubLog.path(for: gym.phone.log.workouts[0])
        #expect(gym.github.writes == [path])
        #expect(path.hasPrefix("app/workouts/2030-01-0"))
        #expect(try JSONDecoder().decode(WorkoutFile.self, from: gym.github.files[path]!) == gym.phone.log.workouts[0])
        // A correction goes up as the same file.
        gym.phone.correct(gym.phone.log.workouts[0].id, .squat, 1, weight: 225, reps: 7, repsLeft: 2, note: "Fixed")
        #expect(gym.phone.waiting == 1)
        await gym.phone.upload()
        #expect(gym.github.writes == [path, path])
        await gym.phone.upload()
        #expect(gym.github.writes.count == 2)
        #expect(gym.github.files["data.json"] == Data("old".utf8) && gym.github.files["data-v2.json"] == Data("old".utf8))
    }

    @Test func eachFailureHasItsOwnMessage() async throws {
        let gym = try Gym()
        for (trouble, problem) in [(PretendGitHub.Trouble.badKey, LogProblem.keyRejected), (.readOnly, .cannotWrite),
                                   (.offline, .noInternet), (.noRepository, .noRepository)] {
            gym.github.trouble = trouble
            #expect(await !gym.phone.connect(gym.github.goodKey))
            #expect(gym.phone.memory.problem == problem)
            #expect(!gym.phone.hasKey)
        }
        gym.github.trouble = .none
        #expect(await gym.phone.connect(gym.github.goodKey))
        #expect(gym.phone.memory.problem == nil)
        #expect(gym.phone.memory.settingsProblem == "There's no weights file yet.")
        gym.github.trouble = .offline
        gym.workout()
        await gym.phone.upload()
        #expect(gym.phone.memory.problem == .noInternet && gym.phone.waiting == 1)
        gym.restartPhone()
        #expect(gym.phone.waiting == 1)
        gym.github.trouble = .conflictOnce
        await gym.phone.upload()
        #expect(gym.phone.memory.problem == nil && gym.phone.waiting == 0)
        gym.phone.disconnect()
        #expect(gym.keys.key == nil && gym.phone.log.workouts.count == 1)
    }

    @Test func anEndedKeyIsNamed() async throws {
        let gym = try Gym()
        gym.github.expiry = "2020-01-01 00:00:00 -0500"
        #expect(await gym.phone.connect(gym.github.goodKey))
        #expect(gym.phone.keyEndsSoon)
        gym.workout()
        gym.github.trouble = .badKey
        await gym.phone.upload()
        #expect(gym.phone.memory.problem == .keyEnded)
    }

    @Test func aNewPhoneGetsEverythingBack() async throws {
        let old = try Gym(Settings())
        old.github.files = [GitHubLog.settingsPath: Data(Self.example.utf8)]
        #expect(await old.phone.connect(old.github.goodKey))
        for _ in 1...4 {
            old.workout()
            old.days(2)
        }
        old.phone.setWeight(130, .row, .row)
        old.phone.reportBackPain(daysAgo: 0)
        await old.phone.upload()

        let new = try Gym(Settings())
        new.time = old.time
        new.github.files = old.github.files
        #expect(await new.phone.connect(new.github.goodKey))
        #expect(new.phone.log == old.phone.log)
        #expect(new.phone.letter == old.phone.letter && new.phone.plan == old.phone.plan)
        #expect(new.phone.waiting == 0)
        #expect(new.github.allWrites.isEmpty)
        new.restartPhone()
        await new.phone.upload()
        #expect(new.github.allWrites.isEmpty)
    }

    @Test func onlyTheAppsFolderCanBeWritten() async throws {
        let github = GitHubLog(key: "x", http: PretendGitHub())
        for path in ["data-v2.json", "data.json", "app/../data.json", "README.md", GitHubLog.settingsPath] {
            await #expect(throws: LogProblem.self) {
                try await github.write(Data(), to: path, message: "", .init(owner: "someone", ends: nil))
            }
        }
    }

    @Test func theKeyIsNeverSentToTheWatchOrSavedInAFile() async throws {
        let gym = try Gym()
        #expect(await gym.phone.connect(gym.github.goodKey))
        gym.workout()
        await gym.phone.upload()
        #expect(!String(decoding: try JSONEncoder().encode(gym.phone.message()), as: UTF8.self).contains(gym.github.goodKey))
        for case let url as URL in FileManager.default.enumerator(at: gym.folder, includingPropertiesForKeys: nil)! {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            #expect(!text.contains(gym.github.goodKey))
        }
    }

    @Test func aFullDiskIsReportedAndNothingLooksSaved() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        let journals = gym.folder.appending(path: "phone/journals")
        try FileManager.default.moveItem(at: journals, to: gym.folder.appending(path: "away"))
        gym.act(.phone, .noted(SetRef(.squat, 1), "Lost"))
        #expect(gym.phone.saveError != nil)
        #expect(gym.state.set(SetRef(.squat, 1))?.note == "")
        try FileManager.default.moveItem(at: gym.folder.appending(path: "away"), to: journals)
        gym.act(.phone, .noted(SetRef(.squat, 1), "Kept"))
        #expect(gym.state.set(SetRef(.squat, 1))?.note == "Kept")
    }

    @Test func stamps() throws {
        let zone = TimeZone(secondsFromGMT: -5 * 3600)!
        let stamp = Stamp(Date(timeIntervalSince1970: 1_893_600_000), in: zone)
        #expect(stamp.description == "2030-01-02T11:00:00-05:00")
        #expect(Stamp(stamp.description) == stamp)
        #expect(stamp.day == CalendarDay(2030, 1, 2))
        #expect(Stamp("2030-01-02") == nil)
    }

    @Test func photoReminder() throws {
        let gym = try Gym()
        #expect(!gym.phone.photosAreDue)
        gym.phone.finishSetUp()
        #expect(gym.phone.photosAreDue)
        gym.phone.photosTaken()
        gym.days(90)
        #expect(!gym.phone.photosAreDue)
        gym.days(1)
        #expect(gym.phone.photosAreDue)
        gym.phone.photosNextWeek()
        #expect(!gym.phone.photosAreDue)
        gym.phone.setPhotoReminder(false)
        gym.days(30)
        #expect(!gym.phone.photosAreDue)
    }
}
