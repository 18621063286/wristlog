import Foundation

enum DayProgress {
    static func recordedSeconds(segments: [AudioSegment], dayKey: String, timeZone: TimeZone) -> Int {
        Int(segments.filter { HourBucketing.dayKey(for: $0.startedAt, timeZone: timeZone) == dayKey }.reduce(0) { $0 + $1.duration })
    }

    static func transcriptionCounts(segments: [AudioSegment], transcripts: [TranscriptSegment]) -> (done: Int, total: Int) {
        let voiced = segments.filter { !$0.isSilent }
        let done = voiced.filter { segment in
            transcripts.contains { $0.sessionID == segment.sessionID && $0.index == segment.index }
        }.count
        return (done, voiced.count)
    }

    static func formatMinutes(_ seconds: Int) -> String {
        if seconds < 60 { return "今日已录制 \(seconds) 秒" }
        return "今日已录制 \(seconds / 60) 分钟"
    }
}
