import Foundation
import Testing
@testable import WorkoutCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Every weight and workout in these tests is made up.

let invented = Settings(startingWeights: [
    .init(.squat, .squat): 225, .init(.squat, .beltSquat): 100, .init(.legCurl, .legCurl): 90,
    .init(.legCurl, .lyingLegCurl): 70, .init(.facePull, .facePull): 30, .init(.benchB, .bench): 185,
    .init(.benchB, .chestPress): 155, .init(.row, .row): 110, .init(.row, .otherRow): 90,
    .init(.triceps, .triceps): 40, .init(.triceps, .pushdown): 55, .init(.curl, .curl): 45,
    .init(.legExtension, .legExtension): 100, .init(.legExtension, .beltSquat): 95,
    .init(.hipExtension, .hipThrust): 200, .init(.crunch, .crunch): 80, .init(.calfRaise, .calfRaise): 95,
    .init(.benchD, .bench): 170, .init(.benchD, .chestPress): 145, .init(.chinUp, .chinUp): 15,
    .init(.chinUp, .pulldown): 120, .init(.lateralRaise, .lateralRaise): 40,
    .init(.lateralRaise, .dumbbellRaise): 15,
])

final class PretendKeychain: KeyKeeper { var key: String? }

/// A phone and a Watch that share a clock. The link between them can be cut.
@MainActor
final class Gym {
    var time = Date(timeIntervalSince1970: 1_893_600_000) // January 2030
    let folder: URL
    let keys = PretendKeychain()
    let github = PretendGitHub()
    var phone: PhoneModel!
    var watch: WatchModel!
    var linked = true
    private var isSending = false
    private var sent: (toWatch: SyncMessage?, toPhone: SyncMessage?)

    init(_ settings: Settings = invented) throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "gym-\(UUID().uuidString)")
        let store = try FileStore(folder.appending(path: "phone"))
        try store.save(settings, as: "settings")
        restartPhone()
        restartWatch()
        sync()
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func restartPhone(program: String = Program.version, logic: Int = Program.logicVersion) {
        phone = PhoneModel(store: try! FileStore(folder.appending(path: "phone")), keys: keys, http: github, app: "test", program: program, logic: logic,
                           now: { [unowned self] in MainActor.assumeIsolated { self.time } })
        sent = (nil, nil)
        phone.changed = { [unowned self] in self.sync() }
        phone.checkForForgottenWorkout()
    }

    func restartWatch() {
        watch = WatchModel(store: try! FileStore(folder.appending(path: "watch")),
                           now: { [unowned self] in MainActor.assumeIsolated { self.time } })
        sent = (nil, nil)
        watch.changed = { [unowned self] in self.sync() }
    }

    /// Sends both ways, through the same encoding the app uses.
    func sync() {
        guard linked, !isSending, watch != nil else { return }
        isSending = true
        defer { isSending = false }
        for _ in 1...2 {
            let toWatch = phone.message()
            if !toWatch.saysTheSame(as: sent.toWatch) || watch.message().events.isEmpty { watch.receive(copy(toWatch)) }
            let toPhone = watch.message()
            if !toPhone.saysTheSame(as: sent.toPhone) { phone.receive(copy(toPhone)) }
            sent = (toWatch, toPhone)
        }
    }

    private func copy(_ message: SyncMessage) -> SyncMessage {
        try! JSONDecoder().decode(SyncMessage.self, from: JSONEncoder().encode(message))
    }

    func wait(_ seconds: TimeInterval) { time += seconds }
    func days(_ days: Int) { time += Double(days) * 86400 }

    var state: WorkoutState { phone.session!.state }

    enum Hand { case phone, watch }

    func act(_ hand: Hand, _ action: Action) {
        wait(1)
        switch hand {
        case .phone: phone.perform(action)
        case .watch: watch.perform(action)
        }
    }

    func seen(_ hand: Hand) -> WorkoutState? { hand == .phone ? phone.session?.state : watch.session?.state }

    /// Rests, starts, lifts and logs the next set.
    @discardableResult
    func lift(_ reps: Int? = nil, left: Int? = nil, on hand: Hand = .phone) -> SetRef {
        var state = seen(hand)!
        if case .warmUp = state.phase {
            act(hand, .warmedUp(state.current!.ref.slot))
            state = seen(hand)!
        }
        if case .rest(let rest) = state.phase, rest.end > time { time = rest.end }
        let current = state.current!, line = state[current.ref.slot]!
        act(hand, .started(current.ref, at: time))
        wait(40)
        log(reps ?? line.now.reps.upperBound, left: left ?? line.now.repsLeft, on: hand)
        return current.ref
    }

    /// Logs the set that is being done.
    func log(_ reps: Int, left: Int, on hand: Hand = .phone) {
        let state = seen(hand)!, running = state.running!, line = state[running.ref.slot]!
        act(hand, .logged(running.ref, Performance(line.exercise, weight: line.weight, reps: reps, repsLeft: left,
                                                   start: running.start, end: time + 1)))
    }

    /// A whole workout as planned.
    func workout(_ reps: ((Slot, Int) -> Int?)? = nil, left: Int? = nil, on hand: Hand = .phone) {
        phone.start()
        while let current = seen(hand)?.current {
            lift(reps?(current.ref.slot, current.ref.number), left: left, on: hand)
        }
        if hand == .phone { phone.finish() } else { watch.finish() }
    }

    func skipTo(_ letter: Letter) { phone.choose(letter) }
}

/// Stands in for GitHub: one repository, kept in memory.
final class PretendGitHub: HTTP, @unchecked Sendable {
    private let lock = NSLock()
    private var _files: [String: (data: Data, version: Int)] = [:]
    private var _writes: [String] = []
    private var _paths: [String] = []
    enum Trouble { case none, offline, badKey, readOnly, noRepository, conflictOnce, broken }
    private var _trouble = Trouble.none
    var expiry: String? = "2031-01-01 00:00:00 UTC"
    let goodKey = "github_pat_example"

    var files: [String: Data] {
        get { lock.withLock { _files.mapValues(\.data) } }
        set { lock.withLock { _files = newValue.mapValues { ($0, 1) } } }
    }
    /// Without the running state of the rules, which follows every change.
    var writes: [String] { lock.withLock { _writes.filter { $0 != GitHubLog.nowPath } } }
    var allWrites: [String] { lock.withLock { _writes } }
    var trouble: Trouble {
        get { lock.withLock { _trouble } }
        set { lock.withLock { _trouble = newValue } }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try lock.withLock { try answer(request) }
    }

    private func answer(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        func reply(_ status: Int, _ body: Any, headers: [String: String] = [:]) throws -> (Data, HTTPURLResponse) {
            let data = try body as? Data ?? JSONSerialization.data(withJSONObject: body)
            return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
        }
        if _trouble == .offline { throw URLError(.notConnectedToInternet) }
        if _trouble == .broken { return try reply(502, ["message": "Bad gateway"]) }
        guard request.value(forHTTPHeaderField: "Authorization") == "Bearer \(goodKey)", _trouble != .badKey else {
            return try reply(401, ["message": "Bad credentials"])
        }
        let path = request.url!.path, method = request.httpMethod ?? "GET"
        if path == "/user" {
            return try reply(200, ["login": "someone"],
                             headers: expiry.map { ["github-authentication-token-expiration": $0] } ?? [:])
        }
        let repository = "/repos/someone/lifting-data"
        guard path.hasPrefix(repository), _trouble != .noRepository else { return try reply(404, ["message": "Not Found"]) }
        if path == repository { return try reply(200, ["name": "lifting-data"]) }
        if _trouble == .readOnly && method != "GET" {
            return try reply(403, ["message": "Resource not accessible by personal access token"])
        }
        if path == repository + "/git/blobs" { return try reply(201, ["sha": "abc"]) }
        let name = String(path.dropFirst((repository + "/contents/").count))
        func entry(_ name: String) -> [String: Any] {
            ["name": name.split(separator: "/").last.map(String.init) ?? name, "path": name, "sha": "v\(_files[name]!.version)", "type": "file"]
        }
        if method == "GET" {
            if let file = _files[name] {
                let raw = request.value(forHTTPHeaderField: "Accept")?.contains("raw") ?? false
                return raw ? try reply(200, file.data) : try reply(200, entry(name))
            }
            let inside = _files.keys.filter { $0.hasPrefix(name + "/") }.sorted()
            return inside.isEmpty ? try reply(404, ["message": "Not Found"]) : try reply(200, inside.map(entry))
        }
        if method == "DELETE" {
            _files[name] = nil
            _writes.append("deleted " + name)
            return try reply(200, [:] as [String: String])
        }
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: String]
        if _trouble == .conflictOnce {
            _trouble = .none
            return try reply(409, ["message": "is at x but expected y"])
        }
        if let old = _files[name], body["sha"] != "v\(old.version)" { return try reply(422, ["message": "sha wasn't supplied"]) }
        _files[name] = (Data(base64Encoded: body["content"]!)!, (_files[name]?.version ?? 0) + 1)
        _writes.append(name)
        return try reply(201, ["content": entry(name)])
    }
}
