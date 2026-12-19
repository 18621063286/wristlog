import Foundation
import WatchConnectivity

final class WatchSync: NSObject, WCSessionDelegate {
    var onAck: ((UUID, Int, String) -> Void)?

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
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

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard userInfo[TransferMessage.kindKey] as? String == TransferMessage.ackKind,
              let sessionID = (userInfo["sessionID"] as? String).flatMap(UUID.init(uuidString:)),
              let index = userInfo["index"] as? Int,
              let sha256 = userInfo["sha256"] as? String
        else { return }
        onAck?(sessionID, index, sha256)
    }
}
