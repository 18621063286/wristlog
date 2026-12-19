import Foundation

enum WatchFaceStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case wave
    case duration
    case clock

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wave: return "声波"
        case .duration: return "录音时长"
        case .clock: return "简洁时钟"
        }
    }
}

struct WatchRemoteSettings: Equatable, Sendable {
    var cleanupHours: Int
    var stopWhenCharging: Bool
    var transferImmediately: Bool
    var watchFace: WatchFaceStyle

    static let `default` = WatchRemoteSettings(
        cleanupHours: 1,
        stopWhenCharging: false,
        transferImmediately: true,
        watchFace: .duration
    )

    var dictionary: [String: Any] {
        [
            "cleanupHours": cleanupHours,
            "stopWhenCharging": stopWhenCharging,
            "transferImmediately": transferImmediately,
            "watchFace": watchFace.rawValue,
        ]
    }

    static func parse(_ raw: [String: Any]) -> WatchRemoteSettings {
        WatchRemoteSettings(
            cleanupHours: raw["cleanupHours"] as? Int ?? 1,
            stopWhenCharging: raw["stopWhenCharging"] as? Bool ?? false,
            transferImmediately: raw["transferImmediately"] as? Bool ?? true,
            watchFace: WatchFaceStyle(rawValue: raw["watchFace"] as? String ?? "") ?? .duration
        )
    }
}
