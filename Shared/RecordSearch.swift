import Foundation

struct SearchHit: Identifiable, Equatable, Sendable {
    var id: String
    var dayKey: String
    var hour: Int?
    var title: String
    var snippet: String
}

enum RecordSearch {
    static func keyword(_ query: String, archive: PhoneArchive, timeZone: TimeZone) -> [SearchHit] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        var hits: [SearchHit] = []

        for transcript in archive.transcripts where transcript.text.localizedCaseInsensitiveContains(needle) {
            guard let segment = archive.segments.first(where: { $0.sessionID == transcript.sessionID && $0.index == transcript.index }) else {
                continue
            }
            let key = HourBucketing.hourKey(for: segment.startedAt, timeZone: timeZone)
            hits.append(
                SearchHit(
                    id: "t-\(transcript.id)",
                    dayKey: key.dayKey,
                    hour: key.hour,
                    title: "\(key.dayKey) \(String(format: "%02d:00", key.hour))",
                    snippet: transcript.text
                )
            )
        }

        for summary in archive.hourSummaries where summary.text.localizedCaseInsensitiveContains(needle) {
            hits.append(
                SearchHit(
                    id: "s-\(summary.id)",
                    dayKey: summary.dayKey,
                    hour: summary.hour,
                    title: "\(summary.dayKey) \(String(format: "%02d:00", summary.hour)) 总结",
                    snippet: summary.text
                )
            )
        }

        for recap in archive.dayRecaps where recap.text.localizedCaseInsensitiveContains(needle) {
            hits.append(
                SearchHit(
                    id: "r-\(recap.id)",
                    dayKey: recap.dayKey,
                    hour: nil,
                    title: "\(recap.dayKey) 当日回顾",
                    snippet: recap.text
                )
            )
        }

        for highlight in archive.highlights where highlight.quote.localizedCaseInsensitiveContains(needle) || highlight.note.localizedCaseInsensitiveContains(needle) {
            hits.append(
                SearchHit(
                    id: "h-\(highlight.id.uuidString)",
                    dayKey: highlight.dayKey,
                    hour: highlight.hour,
                    title: "\(highlight.dayKey) \(highlight.timeLabel)",
                    snippet: highlight.quote.isEmpty ? highlight.note : highlight.quote
                )
            )
        }

        return hits
    }
}
