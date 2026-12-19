import Foundation

struct HourKey: Hashable, Codable, Sendable {
    var dayKey: String
    var hour: Int
}

enum HourBucketing {
    static func dayKey(for date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func hourKey(for date: Date, timeZone: TimeZone) -> HourKey {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return HourKey(
            dayKey: dayKey(for: date, timeZone: timeZone),
            hour: calendar.component(.hour, from: date)
        )
    }

    static func hourStart(dayKey: String, hour: Int, timeZone: TimeZone) -> Date? {
        let pieces = dayKey.split(separator: "-").compactMap { Int($0) }
        guard pieces.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var components = DateComponents()
        components.year = pieces[0]
        components.month = pieces[1]
        components.day = pieces[2]
        components.hour = hour
        components.minute = 0
        components.second = 0
        return calendar.date(from: components)
    }

    static func segments(_ segments: [AudioSegment], in key: HourKey, timeZone: TimeZone) -> [AudioSegment] {
        segments
            .filter { hourKey(for: $0.startedAt, timeZone: timeZone) == key }
            .sorted { lhs, rhs in
                if lhs.startedAt == rhs.startedAt {
                    return lhs.index < rhs.index
                }
                return lhs.startedAt < rhs.startedAt
            }
    }

    static func hourIsClosed(_ key: HourKey, now: Date, timeZone: TimeZone, sessionStillRecording: Bool) -> Bool {
        guard let start = hourStart(dayKey: key.dayKey, hour: key.hour, timeZone: timeZone) else {
            return false
        }
        let end = start.addingTimeInterval(3600)
        if now >= end {
            return true
        }
        return !sessionStillRecording && now >= start
    }
}
