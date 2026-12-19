import Foundation
import WatchConnectivity

final class PhoneSync: NSObject, WCSessionDelegate {
    var onSession: ((RecordingSession) -> Void)?
    var onMark: ((RecordingMark) -> Void)?
    var onSegment: ((AudioSegment, URL) -> Void)?
    var onSilent: ((AudioSegment) -> Void)?

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func ack(sessionID: UUID, index: Int, sha256: String) {
        guard WCSession.default.activationState == .activated else { return }
        WCSession.default.transferUserInfo([
            TransferMessage.kindKey: TransferMessage.ackKind,
            "sessionID": sessionID.uuidString,
            "index": index,
            "sha256": sha256,
        ])
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let kind = userInfo[TransferMessage.kindKey] as? String
        let formatter = ISO8601DateFormatter()
        switch kind {
        case TransferMessage.sessionKind:
            guard
                let id = (userInfo["id"] as? String).flatMap(UUID.init(uuidString:)),
                let started = (userInfo["startedAt"] as? String).flatMap(formatter.date(from:)),
                let statusRaw = userInfo["status"] as? String,
                let status = SessionStatus(rawValue: statusRaw),
                let timeZone = userInfo["timeZoneIdentifier"] as? String
            else { return }
            let ended = (userInfo["endedAt"] as? String).flatMap { $0.isEmpty ? nil : formatter.date(from: $0) }
            onSession?(RecordingSession(id: id, startedAt: started, endedAt: ended, status: status, timeZoneIdentifier: timeZone))
        case TransferMessage.markKind:
            guard
                let id = (userInfo["id"] as? String).flatMap(UUID.init(uuidString:)),
                let sessionID = (userInfo["sessionID"] as? String).flatMap(UUID.init(uuidString:)),
                let created = (userInfo["createdAt"] as? String).flatMap(formatter.date(from:))
            else { return }
            onMark?(RecordingMark(id: id, sessionID: sessionID, createdAt: created))
        case TransferMessage.silentKind:
            guard
                let sessionID = (userInfo["sessionID"] as? String).flatMap(UUID.init(uuidString:)),
                let index = userInfo["index"] as? Int,
                let startedRaw = userInfo["startedAt"] as? String,
                let started = formatter.date(from: startedRaw),
                let duration = userInfo["duration"] as? Double
            else { return }
            onSilent?(
                AudioSegment(
                    sessionID: sessionID,
                    index: index,
                    startedAt: started,
                    duration: duration,
                    sha256: "silent",
                    byteSize: 0,
                    fileName: "",
                    isSilent: true
                )
            )
        default:
            break
        }
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        let metadata = file.metadata ?? [:]
        guard
            metadata[TransferMessage.kindKey] as? String == TransferMessage.segmentKind,
            let sessionID = (metadata["sessionID"] as? String).flatMap(UUID.init(uuidString:)),
            let index = metadata["index"] as? Int,
            let startedRaw = metadata["startedAt"] as? String,
            let started = ISO8601DateFormatter().date(from: startedRaw),
            let duration = metadata["duration"] as? Double,
            let sha256 = metadata["sha256"] as? String,
            let byteSize = metadata["byteSize"] as? Int,
            let fileName = metadata["fileName"] as? String
        else { return }

        let inbox = FileManager.default.temporaryDirectory.appendingPathComponent("wristlog-inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let copied = inbox.appendingPathComponent("\(sessionID.uuidString)-\(index)-\(UUID().uuidString).m4a")
        do {
            if FileManager.default.fileExists(atPath: copied.path) {
                try FileManager.default.removeItem(at: copied)
            }
            try FileManager.default.copyItem(at: file.fileURL, to: copied)
        } catch {
            return
        }
        let segment = AudioSegment(
            sessionID: sessionID,
            index: index,
            startedAt: started,
            duration: duration,
            sha256: sha256,
            byteSize: byteSize,
            fileName: fileName
        )
        onSegment?(segment, copied)
    }
}
