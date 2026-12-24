import Foundation

/// Files on the phone or the Watch. Everything is on disk before it is shown as saved.
public struct FileStore: Sendable {
    public let folder: URL

    public init(_ folder: URL) throws {
        self.folder = folder
        for name in ["workouts", "journals"] {
            try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true)
        }
    }

    // MARK: Journals: the events of each workout, one per line

    private func journal(_ workout: UUID) -> URL { folder.appending(path: "journals/\(workout.uuidString).jsonl") }

    /// Added to the end and flushed, so a crash or a flat battery can lose at most a line that was never
    /// reported as saved.
    public func append(_ events: [Event]) throws {
        for (workout, events) in Dictionary(grouping: events, by: \.workout) {
            let url = journal(workout)
            var data = Data()
            for event in events {
                data.append(try JSONEncoder().encode(event))
                data.append(UInt8(ascii: "\n"))
            }
            if !FileManager.default.fileExists(atPath: url.path) {
                guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
                    throw CocoaError(.fileWriteUnknown)
                }
            }
            let file = try FileHandle(forUpdating: url)
            defer { try? file.close() }
            let length = try file.seekToEnd()
            // A line cut short by a crash must not swallow the next one.
            if length > 0 {
                try file.seek(toOffset: length - 1)
                if try file.read(upToCount: 1) != Data([UInt8(ascii: "\n")]) { data.insert(UInt8(ascii: "\n"), at: 0) }
                try file.seekToEnd()
            }
            try file.write(contentsOf: data)
            try file.synchronize()
        }
    }

    /// Lines that can't be read are left out, never removed.
    public func events(of workout: UUID) -> [Event] {
        guard let data = try? Data(contentsOf: journal(workout)) else { return [] }
        return data.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(Event.self, from: Data($0)) }
    }

    /// Newest first.
    public func journals() -> [UUID] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder.appending(path: "journals"), includingPropertiesForKeys: Array(keys))) ?? []
        return files.compactMap { url in
            UUID(uuidString: url.deletingPathExtension().lastPathComponent).map {
                ($0, (try? url.resourceValues(forKeys: keys).contentModificationDate) ?? .distantPast)
            }
        }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    public func removeJournal(_ workout: UUID) { try? FileManager.default.removeItem(at: journal(workout)) }

    // MARK: Finished workouts

    public func save(_ workout: WorkoutFile) throws {
        try WorkoutFile.encoder.encode(workout)
            .write(to: folder.appending(path: "workouts/\(workout.id.uuidString).json"), options: .atomic)
    }

    public func removeWorkout(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder.appending(path: "workouts/\(id.uuidString).json"))
    }

    /// - Returns: the workouts, and how many files couldn't be read. Those stay where they are.
    public func workouts() -> (workouts: [WorkoutFile], unreadable: Int) {
        let files = ((try? FileManager.default.contentsOfDirectory(
            at: folder.appending(path: "workouts"), includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
        let read = files.compactMap { url in
            (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(WorkoutFile.self, from: $0) }
        }
        return (read, files.count - read.count)
    }

    // MARK: Everything else

    public func save(_ value: some Encodable, as name: String) throws {
        try WorkoutFile.encoder.encode(value).write(to: folder.appending(path: name + ".json"), options: .atomic)
    }

    public func load<Value: Decodable>(_ type: Value.Type, from name: String) -> Value? { try? read(type, from: name) }

    /// - Returns: `nil` if there is no such file, or if its contents make no sense. Then it is put aside, so
    ///   that saving doesn't replace it.
    /// - Throws: if it can't be opened now, as before the phone was first unlocked.
    public func read<Value: Decodable>(_ type: Value.Type, from name: String) throws -> Value? {
        let url = folder.appending(path: name + ".json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        if let value = try? JSONDecoder().decode(type, from: data) { return value }
        try FileManager.default.moveItem(at: url, to: folder.appending(path: "\(name)-unreadable-\(UUID().uuidString.prefix(8)).json"))
        return nil
    }

    func data(of name: String) -> Data? { try? Data(contentsOf: folder.appending(path: name + ".json")) }

    /// Files that were put aside.
    public var unreadable: Int {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).count { $0.contains("-unreadable-") }
    }

    public func remove(_ name: String) { try? FileManager.default.removeItem(at: folder.appending(path: name + ".json")) }
}
