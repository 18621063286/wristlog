import Foundation

enum RecordingAudio {
    static let sampleRate: Double = 16_000
    static let channelCount: Int = 1
    static let bitRate: Int = 32_000
    static let segmentDuration: TimeInterval = 10
}

enum SessionStatus: String, Codable, Sendable {
    case recording
    case stopped
    case interrupted
}

struct RecordingSession: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var startedAt: Date
    var endedAt: Date?
    var status: SessionStatus
    var timeZoneIdentifier: String
}

struct AudioSegment: Codable, Identifiable, Equatable, Sendable {
    var sessionID: UUID
    var index: Int
    var startedAt: Date
    var duration: TimeInterval
    var sha256: String
    var byteSize: Int
    var fileName: String

    var id: String { "\(sessionID.uuidString)-\(index)" }

    var endedAt: Date { startedAt.addingTimeInterval(duration) }
}

struct RecordingMark: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var sessionID: UUID
    var createdAt: Date
}

struct TranscriptSegment: Codable, Identifiable, Equatable, Sendable {
    var sessionID: UUID
    var index: Int
    var text: String
    var engine: String
    var updatedAt: Date

    var id: String { "\(sessionID.uuidString)-\(index)" }
}

struct HourSummary: Codable, Identifiable, Equatable, Sendable {
    var dayKey: String
    var hour: Int
    var text: String
    var model: String
    var updatedAt: Date

    var id: String { "\(dayKey)-\(hour)" }
}

struct DayRecap: Codable, Identifiable, Equatable, Sendable {
    var dayKey: String
    var text: String
    var model: String
    var updatedAt: Date

    var id: String { dayKey }
}

struct WatchManifest: Codable, Equatable, Sendable {
    var sessions: [RecordingSession]
    var segments: [AudioSegment]
    var marks: [RecordingMark]
    var acknowledgedSegmentIDs: [String]
}

struct PhoneArchive: Codable, Equatable, Sendable {
    var sessions: [RecordingSession]
    var segments: [AudioSegment]
    var marks: [RecordingMark]
    var transcripts: [TranscriptSegment]
    var hourSummaries: [HourSummary]
    var dayRecaps: [DayRecap]
}

enum TransferMessage {
    static let kindKey = "kind"
    static let ackKind = "ack"
    static let sessionKind = "session"
    static let markKind = "mark"
    static let segmentKind = "segment"
}
