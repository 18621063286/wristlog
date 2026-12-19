import Foundation

enum RecordingAudio {
    static let sampleRate: Double = 16_000
    static let channelCount: Int = 1
    static let bitRate: Int = 32_000
    static let segmentDuration: TimeInterval = 10
    static let silenceRMS: Float = 0.012
    static let markKeepWindow: TimeInterval = 8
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
    var isSilent: Bool

    var id: String { "\(sessionID.uuidString)-\(index)" }
    var endedAt: Date { startedAt.addingTimeInterval(duration) }

    init(
        sessionID: UUID,
        index: Int,
        startedAt: Date,
        duration: TimeInterval,
        sha256: String,
        byteSize: Int,
        fileName: String,
        isSilent: Bool = false
    ) {
        self.sessionID = sessionID
        self.index = index
        self.startedAt = startedAt
        self.duration = duration
        self.sha256 = sha256
        self.byteSize = byteSize
        self.fileName = fileName
        self.isSilent = isSilent
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionID = try container.decode(UUID.self, forKey: .sessionID)
        index = try container.decode(Int.self, forKey: .index)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        duration = try container.decode(TimeInterval.self, forKey: .duration)
        sha256 = try container.decode(String.self, forKey: .sha256)
        byteSize = try container.decode(Int.self, forKey: .byteSize)
        fileName = try container.decode(String.self, forKey: .fileName)
        isSilent = try container.decodeIfPresent(Bool.self, forKey: .isSilent) ?? false
    }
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
    var speakerName: String

    var id: String { "\(sessionID.uuidString)-\(index)" }

    init(sessionID: UUID, index: Int, text: String, engine: String, updatedAt: Date, speakerName: String = "") {
        self.sessionID = sessionID
        self.index = index
        self.text = text
        self.engine = engine
        self.updatedAt = updatedAt
        self.speakerName = speakerName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionID = try container.decode(UUID.self, forKey: .sessionID)
        index = try container.decode(Int.self, forKey: .index)
        text = try container.decode(String.self, forKey: .text)
        engine = try container.decode(String.self, forKey: .engine)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        speakerName = try container.decodeIfPresent(String.self, forKey: .speakerName) ?? ""
    }
}

struct PlaceSample: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var recordedAt: Date
    var latitude: Double
    var longitude: Double
    var label: String
}

struct HourHighlight: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var dayKey: String
    var hour: Int
    var timeLabel: String
    var quote: String
    var note: String
}

struct HourSummary: Codable, Identifiable, Equatable, Sendable {
    var dayKey: String
    var hour: Int
    var text: String
    var model: String
    var updatedAt: Date
    var score: Int

    var id: String { "\(dayKey)-\(hour)" }

    init(dayKey: String, hour: Int, text: String, model: String, updatedAt: Date, score: Int = 0) {
        self.dayKey = dayKey
        self.hour = hour
        self.text = text
        self.model = model
        self.updatedAt = updatedAt
        self.score = score
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dayKey = try container.decode(String.self, forKey: .dayKey)
        hour = try container.decode(Int.self, forKey: .hour)
        text = try container.decode(String.self, forKey: .text)
        model = try container.decode(String.self, forKey: .model)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        score = try container.decodeIfPresent(Int.self, forKey: .score) ?? 0
    }
}

struct DayRecap: Codable, Identifiable, Equatable, Sendable {
    var dayKey: String
    var text: String
    var model: String
    var updatedAt: Date

    var id: String { dayKey }
}

struct MemoryItem: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var text: String
    var createdAt: Date
    var isActive: Bool
}

struct WatchManifest: Codable, Equatable, Sendable {
    var sessions: [RecordingSession]
    var segments: [AudioSegment]
    var marks: [RecordingMark]
    var acknowledgedSegmentIDs: [String]
    var acknowledgedAt: [String: Date]

    init(
        sessions: [RecordingSession],
        segments: [AudioSegment],
        marks: [RecordingMark],
        acknowledgedSegmentIDs: [String],
        acknowledgedAt: [String: Date] = [:]
    ) {
        self.sessions = sessions
        self.segments = segments
        self.marks = marks
        self.acknowledgedSegmentIDs = acknowledgedSegmentIDs
        self.acknowledgedAt = acknowledgedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessions = try container.decode([RecordingSession].self, forKey: .sessions)
        segments = try container.decode([AudioSegment].self, forKey: .segments)
        marks = try container.decode([RecordingMark].self, forKey: .marks)
        acknowledgedSegmentIDs = try container.decode([String].self, forKey: .acknowledgedSegmentIDs)
        acknowledgedAt = try container.decodeIfPresent([String: Date].self, forKey: .acknowledgedAt) ?? [:]
    }
}

struct PhoneArchive: Codable, Equatable, Sendable {
    var sessions: [RecordingSession]
    var segments: [AudioSegment]
    var marks: [RecordingMark]
    var transcripts: [TranscriptSegment]
    var hourSummaries: [HourSummary]
    var dayRecaps: [DayRecap]
    var highlights: [HourHighlight]
    var memories: [MemoryItem]
    var voiceProfiles: [VoiceProfile]
    var places: [PlaceSample]

    init(
        sessions: [RecordingSession],
        segments: [AudioSegment],
        marks: [RecordingMark],
        transcripts: [TranscriptSegment],
        hourSummaries: [HourSummary],
        dayRecaps: [DayRecap],
        highlights: [HourHighlight] = [],
        memories: [MemoryItem] = [],
        voiceProfiles: [VoiceProfile] = [],
        places: [PlaceSample] = []
    ) {
        self.sessions = sessions
        self.segments = segments
        self.marks = marks
        self.transcripts = transcripts
        self.hourSummaries = hourSummaries
        self.dayRecaps = dayRecaps
        self.highlights = highlights
        self.memories = memories
        self.voiceProfiles = voiceProfiles
        self.places = places
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessions = try container.decode([RecordingSession].self, forKey: .sessions)
        segments = try container.decode([AudioSegment].self, forKey: .segments)
        marks = try container.decode([RecordingMark].self, forKey: .marks)
        transcripts = try container.decode([TranscriptSegment].self, forKey: .transcripts)
        hourSummaries = try container.decode([HourSummary].self, forKey: .hourSummaries)
        dayRecaps = try container.decode([DayRecap].self, forKey: .dayRecaps)
        highlights = try container.decodeIfPresent([HourHighlight].self, forKey: .highlights) ?? []
        memories = try container.decodeIfPresent([MemoryItem].self, forKey: .memories) ?? []
        voiceProfiles = try container.decodeIfPresent([VoiceProfile].self, forKey: .voiceProfiles) ?? []
        places = try container.decodeIfPresent([PlaceSample].self, forKey: .places) ?? []
    }
}

enum TransferMessage {
    static let kindKey = "kind"
    static let ackKind = "ack"
    static let sessionKind = "session"
    static let markKind = "mark"
    static let segmentKind = "segment"
    static let silentKind = "silent"
    static let commandKind = "command"
    static let inventoryKind = "inventory"
    static let retryKind = "retry"
}

enum AIProvider: String, CaseIterable, Identifiable {
    case deepseek
    case openai
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .deepseek: return "DeepSeek"
        case .openai: return "OpenAI"
        case .custom: return "自定义"
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .deepseek: return "https://api.deepseek.com/v1"
        case .openai: return "https://api.openai.com/v1"
        case .custom: return "https://api.openai.com/v1"
        }
    }

    var defaultModel: String {
        switch self {
        case .deepseek: return "deepseek-chat"
        case .openai: return "gpt-4.1-mini"
        case .custom: return "gpt-4.1-mini"
        }
    }
}
