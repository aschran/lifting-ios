import Foundation
import WatchConnectivity
import WorkoutCore

/// Carries messages between the phone and the Watch. Every message holds everything that isn't settled, so
/// losing one, or getting one twice, does no harm.
@MainActor
final class Link: NSObject {
    private let outgoing: () -> SyncMessage
    private let incoming: (SyncMessage) -> Void
    /// The other device can be reached right now, or no longer.
    var reachabilityChanged: () -> Void = {}
    private var lastSent: SyncMessage?
    private var lastSentLive: SyncMessage?

    /// Leaves room under the system's limits of 64 KB for a live message and 256 KB for a saved one.
    private static let liveLimit = 60_000
    private static let savedLimit = 250_000

    init(outgoing: @escaping () -> SyncMessage, incoming: @escaping (SyncMessage) -> Void) {
        self.outgoing = outgoing
        self.incoming = incoming
    }

    func open() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    var isReachable: Bool {
        WCSession.isSupported() && WCSession.default.activationState == .activated && WCSession.default.isReachable
    }

    var canSend: Bool {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return false }
        #if os(iOS)
        return WCSession.default.isPaired && WCSession.default.isWatchAppInstalled
        #else
        return true
        #endif
    }

    func send(again: Bool = false) {
        guard canSend else { return }
        let message = outgoing()
        let isNew = again || !message.saysTheSame(as: lastSent)
        let isNewLive = isReachable && (again || !message.saysTheSame(as: lastSentLive))
        guard isNew || isNewLive, let data = Self.pack(message) else { return }
        let session = WCSession.default
        if isNew {
            // Kept by the system and delivered when it can be, even if this app is closed meanwhile.
            if data.count < Self.savedLimit, (try? session.updateApplicationContext(["message": data])) != nil {
                lastSent = message
            } else if let file = Self.write(data) {
                session.transferFile(file, metadata: nil)
                lastSent = message
            }
        }
        if isNewLive && data.count < Self.liveLimit {
            // Called in the background. Without `@Sendable` it would count as main-thread code, and Swift stops the app.
            session.sendMessageData(data, replyHandler: nil) { @Sendable _ in }
            lastSentLive = message
        }
    }

    private nonisolated static func pack(_ message: SyncMessage) -> Data? {
        (try? JSONEncoder().encode(message)).flatMap { try? ($0 as NSData).compressed(using: .zlib) as Data }
    }

    private nonisolated static func unpack(_ data: Data) -> SyncMessage? {
        (try? (data as NSData).decompressed(using: .zlib) as Data).flatMap { try? JSONDecoder().decode(SyncMessage.self, from: $0) }
    }

    private nonisolated static func write(_ data: Data) -> URL? {
        let url = FileManager.default.temporaryDirectory.appending(path: "message-\(UUID().uuidString)")
        return (try? data.write(to: url)) == nil ? nil : url
    }

    private nonisolated func receive(_ data: Data?) {
        guard let message = data.flatMap(Self.unpack) else { return }
        Task { @MainActor in
            self.incoming(message)
            self.send()
        }
    }
}

extension Link: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        receive(session.receivedApplicationContext["message"] as? Data)
        Task { @MainActor in
            self.send(again: true)
            self.reachabilityChanged()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.send(again: true)
            self.reachabilityChanged()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        receive(context["message"] as? Data)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData data: Data) { receive(data) }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // The file is removed when this returns.
        receive(try? Data(contentsOf: file.fileURL))
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.send(again: true) }
    }
    #endif
}
