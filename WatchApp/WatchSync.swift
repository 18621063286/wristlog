import Foundation
import WatchConnectivity

final class WatchSync: NSObject, WCSessionDelegate {
    var onAck: ((UUID, Int, String) -> Void)?
    var onCommand: ((String) -> Void)?
    var onSettings: ((WatchRemoteSettings) -> Void)?
    var onRetry: ((UUID) -> Void)?

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
        applyContext(session.receivedApplicationContext)
    }

    var isReachable: Bool {
        WCSession.isSupported() && WCSession.default.isReachable
    }

    func sendSession(_ session: RecordingSession) {
        transfer([
            TransferMessage.kindKey: TransferMessage.sessionKind,
            "id": session.id.uuidString,
            "startedAt": ISO8601DateFormatter().string(from: session.startedAt),
            "endedAt": session.endedAt.map { ISO8601DateFormatter().string(from: $0) } ?? "",
            "status": session.status.rawValue,
            "timeZoneIdentifier": session.timeZoneIdentifier,
        ])
    }

    func sendMark(_ mark: RecordingMark) {
        transfer([
            TransferMessage.kindKey: TransferMessage.markKind,
            "id": mark.id.uuidString,
            "sessionID": mark.sessionID.uuidString,
            "createdAt": ISO8601DateFormatter().string(from: mark.createdAt),
        ])
    }

    func sendInventory(sessionID: UUID, seconds: Int, segmentCount: Int) {
        transfer([
            TransferMessage.kindKey: TransferMessage.inventoryKind,
            "sessionID": sessionID.uuidString,
            "seconds": seconds,
            "segmentCount": segmentCount,
        ])
    }

    func sendSegment(_ segment: AudioSegment, fileURL: URL?) {
        if segment.isSilent {
            transfer([
                TransferMessage.kindKey: TransferMessage.silentKind,
                "sessionID": segment.sessionID.uuidString,
                "index": segment.index,
                "startedAt": ISO8601DateFormatter().string(from: segment.startedAt),
                "duration": segment.duration,
                "sha256": segment.sha256,
                "byteSize": segment.byteSize,
                "fileName": segment.fileName,
                "isSilent": true,
            ])
            return
        }
        guard let fileURL, WCSession.default.activationState == .activated else { return }
        WCSession.default.transferFile(fileURL, metadata: [
            TransferMessage.kindKey: TransferMessage.segmentKind,
            "sessionID": segment.sessionID.uuidString,
            "index": segment.index,
            "startedAt": ISO8601DateFormatter().string(from: segment.startedAt),
            "duration": segment.duration,
            "sha256": segment.sha256,
            "byteSize": segment.byteSize,
            "fileName": segment.fileName,
            "isSilent": false,
        ])
    }

    private func transfer(_ payload: [String: Any]) {
        guard WCSession.default.activationState == .activated else { return }
        WCSession.default.transferUserInfo(payload)
    }

    private func applyContext(_ context: [String: Any]) {
        guard !context.isEmpty else { return }
        onSettings?(WatchRemoteSettings.parse(context))
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        applyContext(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        applyContext(applicationContext)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo)
    }

    private func handle(_ payload: [String: Any]) {
        let kind = payload[TransferMessage.kindKey] as? String
        if kind == TransferMessage.ackKind,
           let sessionID = (payload["sessionID"] as? String).flatMap(UUID.init(uuidString:)),
           let index = payload["index"] as? Int,
           let sha256 = payload["sha256"] as? String {
            onAck?(sessionID, index, sha256)
            return
        }
        if kind == TransferMessage.commandKind, let command = payload["command"] as? String {
            onCommand?(command)
            return
        }
        if kind == TransferMessage.retryKind,
           let sessionID = (payload["sessionID"] as? String).flatMap(UUID.init(uuidString:)) {
            onRetry?(sessionID)
        }
    }
}
