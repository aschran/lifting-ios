import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Sends requests. Replaced by a pretend GitHub in tests.
public protocol HTTP: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct Internet: HTTP {
    private let session: URLSession

    public init() {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 20
        settings.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: settings)
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, response)
    }
}

/// What can go wrong with the log. Each has its own message and at most one thing to do.
public enum LogProblem: Error, Equatable, Codable, Sendable {
    case keyEnded, keyRejected, cannotWrite, noInternet, noRepository
    case other(String)
}

/// The private log: one folder in one repository. Nothing outside that folder is ever written.
public struct GitHubLog: Sendable {
    public static let repository = "lifting-data"
    public static let folder = "app/"
    public static let settingsPath = folder + "settings.json"
    public static let changesPath = folder + "changes.json"
    public static let basePath = folder + "rules-start.json"
    public static let nowPath = folder + "rules-now.json"
    public static let workoutsPath = folder + "workouts"

    private let key: String
    private let http: any HTTP
    private let host: String

    public init(key: String, http: any HTTP = Internet(), host: String = "https://api.github.com") {
        self.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        self.http = http
        self.host = host
    }

    /// Opens GitHub's page for a new key with as much filled in as it allows.
    public static let newKeyPage = URL(string: "https://github.com/settings/personal-access-tokens/new"
        + "?name=Lifting%20app&description=Saves%20workouts%20to%20\(repository)&expires_in=365&contents=write")!

    public static func path(for workout: WorkoutFile) -> String {
        "\(workoutsPath)/\(workout.day)-\(workout.workout.rawValue)-\(workout.id.uuidString.prefix(8).lowercased()).json"
    }

    public struct Connection: Codable, Equatable, Sendable {
        /// The account that owns the log.
        public var owner: String
        /// When the key ends, if GitHub said.
        public var ends: Date?

        public init(owner: String, ends: Date?) {
            self.owner = owner
            self.ends = ends
        }
    }

    // MARK: Requests

    private func request(_ method: String, _ path: String, body: [String: String]? = nil) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: host + path) else { throw LogProblem.other("Bad address") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Lifting", forHTTPHeaderField: "User-Agent")
        if let body { request.httpBody = try JSONEncoder().encode(body) }
        do {
            return try await http.send(request)
        } catch let error as LogProblem {
            throw error
        } catch {
            throw LogProblem.noInternet
        }
    }

    private struct Reply: Decodable { var message: String? }

    private func problem(_ data: Data, _ response: HTTPURLResponse, keyEnds: Date? = nil) -> LogProblem {
        let message = (try? JSONDecoder().decode(Reply.self, from: data))?.message ?? ""
        switch response.statusCode {
        case 401: return (keyEnds.map { $0 <= Date() } ?? false) ? .keyEnded : .keyRejected
        case 403 where message.contains("not accessible"): return .cannotWrite
        case 403, 429: return .other("GitHub is busy. The app will try again.")
        case 500...: return .other("GitHub has a problem. The app will try again.")
        default: return .other("GitHub said \(response.statusCode).")
        }
    }

    /// "2030-01-07 18:02:11 -0500" or "2030-01-07 18:02:11 UTC"
    static func expiry(_ text: String?) -> Date? {
        guard let parts = text?.split(separator: " "), parts.count == 3 else { return nil }
        let zone = parts[2] == "UTC" ? "+00:00" : "\(parts[2].prefix(3)):\(parts[2].suffix(2))"
        return Stamp("\(parts[0])T\(parts[1])\(zone)")?.date
    }

    // MARK: Connecting

    private struct User: Decodable { var login: String }
    private struct Blob: Decodable { var sha: String }

    /// Checks the key, the repository and that it can be written to, without changing any file.
    public func connect() async throws -> Connection {
        let (data, response) = try await request("GET", "/user")
        guard response.statusCode == 200, let user = try? JSONDecoder().decode(User.self, from: data) else {
            throw problem(data, response)
        }
        let ends = Self.expiry(response.value(forHTTPHeaderField: "github-authentication-token-expiration"))
        let repository = "/repos/\(user.login)/\(Self.repository)"
        let (repoData, repo) = try await request("GET", repository)
        guard repo.statusCode == 200 else {
            throw repo.statusCode == 404 ? LogProblem.noRepository : problem(repoData, repo)
        }
        // An unattached piece of text: it needs permission to write, but appears in no file and no history.
        let (blobData, blob) = try await request("POST", repository + "/git/blobs", body: ["content": "ok", "encoding": "utf-8"])
        guard blob.statusCode == 201 else {
            throw blob.statusCode == 403 || blob.statusCode == 404 ? LogProblem.cannotWrite : problem(blobData, blob)
        }
        return Connection(owner: user.login, ends: ends)
    }

    // MARK: Files

    private struct Entry: Decodable { var name: String; var path: String; var sha: String; var type: String }
    private struct Saved: Decodable { var content: Entry }

    private func contents(_ path: String, _ connection: Connection) -> String {
        "/repos/\(connection.owner)/\(Self.repository)/contents/\(path)"
    }

    /// - Returns: `nil` if there is no such file.
    public func read(_ path: String, _ connection: Connection) async throws -> Data? {
        guard let url = URL(string: host + contents(path, connection)) else { throw LogProblem.other("Bad address") }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github.raw+json", forHTTPHeaderField: "Accept")
        request.setValue("Lifting", forHTTPHeaderField: "User-Agent")
        let (data, response): (Data, HTTPURLResponse)
        do { (data, response) = try await http.send(request) } catch { throw LogProblem.noInternet }
        if response.statusCode == 404 { return nil }
        guard response.statusCode == 200 else { throw problem(data, response, keyEnds: connection.ends) }
        return data
    }

    public func list(_ path: String, _ connection: Connection) async throws -> [String] {
        let (data, response) = try await request("GET", contents(path, connection))
        if response.statusCode == 404 { return [] }
        guard response.statusCode == 200 else { throw problem(data, response, keyEnds: connection.ends) }
        return try JSONDecoder().decode([Entry].self, from: data).filter { $0.type == "file" }.map(\.path)
    }

    private func sha(_ path: String, _ connection: Connection) async throws -> String? {
        let (data, response) = try await request("GET", contents(path, connection))
        if response.statusCode == 404 { return nil }
        guard response.statusCode == 200 else { throw problem(data, response, keyEnds: connection.ends) }
        return try JSONDecoder().decode(Entry.self, from: data).sha
    }

    /// Removes a workout that was uploaded and then deleted by choice. It stays in the repository's history.
    public func delete(_ path: String, message: String, _ connection: Connection) async throws {
        guard path.hasPrefix(Self.workoutsPath + "/"), !path.contains("..") else { throw LogProblem.other("The app may not delete \(path).") }
        guard let sha = try await sha(path, connection) else { return }
        let (reply, response) = try await request("DELETE", contents(path, connection), body: ["message": message, "sha": sha])
        guard [200, 404].contains(response.statusCode) else { throw problem(reply, response, keyEnds: connection.ends) }
    }

    /// Saves one file with its own commit. If something else was saved to the repository at the same moment,
    /// GitHub refuses, and this tries again on top of it. It never overwrites history.
    public func write(_ data: Data, to path: String, message: String, _ connection: Connection) async throws {
        guard path.hasPrefix(Self.folder), !path.contains(".."), path != Self.settingsPath else {
            throw LogProblem.other("The app may not write \(path).")
        }
        for attempt in 1...4 {
            var body = ["message": message, "content": data.base64EncodedString()]
            if let sha = try await sha(path, connection) { body["sha"] = sha }
            let (reply, response) = try await request("PUT", contents(path, connection), body: body)
            switch response.statusCode {
            case 200, 201: return
            case 409, 422:
                if attempt == 4 { throw LogProblem.other("The log was busy. The app will try again.") }
                try await Task.sleep(for: .milliseconds(200 * attempt))
            case 404: throw LogProblem.cannotWrite
            default: throw problem(reply, response, keyEnds: connection.ends)
            }
        }
    }
}
