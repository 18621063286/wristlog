import Foundation

enum WatchFaceStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case wave
    case duration
    case clock

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wave: return "指针"
        case .duration: return "模块"
        case .clock: return "大数字"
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
        watchFace: .clock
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
            watchFace: WatchFaceStyle(rawValue: raw["watchFace"] as? String ?? "") ?? .clock
        )
    }
}
