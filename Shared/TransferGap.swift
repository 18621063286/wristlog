import Foundation

struct TransferRow: Identifiable, Equatable, Sendable {
    var sessionID: UUID
    var startedAt: Date
    var watchSeconds: Int
    var phoneSeconds: Int
    var missingCount: Int

    var id: UUID { sessionID }
}

enum TransferGap {
    static func rows(
        sessions: [RecordingSession],
        segments: [AudioSegment],
        watchDurations: [UUID: Int] = [:]
    ) -> [TransferRow] {
        sessions.sorted { $0.startedAt > $1.startedAt }.map { session in
            let mine = segments.filter { $0.sessionID == session.id }
            let phoneSeconds = Int(mine.reduce(0) { $0 + $1.duration })
            let watchSeconds = watchDurations[session.id] ?? phoneSeconds
            let expected = (mine.map(\.index).max() ?? -1) + 1
            let missing = SyncLedger.missingIndices(expectedCount: expected, received: Set(mine.map(\.index)))
            return TransferRow(
                sessionID: session.id,
                startedAt: session.startedAt,
                watchSeconds: max(watchSeconds, phoneSeconds),
                phoneSeconds: phoneSeconds,
                missingCount: missing.count
            )
        }
    }
}
