import Foundation

struct ParsedHourNotes: Equatable {
    var summary: String
    var score: Int
    var highlights: [(time: String, quote: String, note: String)]

    static func == (lhs: ParsedHourNotes, rhs: ParsedHourNotes) -> Bool {
        lhs.summary == rhs.summary && lhs.score == rhs.score && lhs.highlights.map(\.quote) == rhs.highlights.map(\.quote)
    }
}

enum HourNotesParsing {
    static func parse(_ raw: String) -> ParsedHourNotes {
        let trimmed = stripFence(raw)
        if let data = trimmed.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let summary = (object["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? trimmed
            let score = object["score"] as? Int ?? 0
            let items = object["highlights"] as? [[String: Any]] ?? []
            let highlights = items.compactMap { item -> (String, String, String)? in
                let quote = (item["quote"] as? String) ?? ""
                let note = (item["note"] as? String) ?? ""
                let time = (item["time"] as? String) ?? ""
                guard !quote.isEmpty || !note.isEmpty else { return nil }
                return (time, quote, note)
            }
            return ParsedHourNotes(summary: summary, score: max(0, min(score, 100)), highlights: highlights)
        }
        return ParsedHourNotes(summary: raw.trimmingCharacters(in: .whitespacesAndNewlines), score: 0, highlights: [])
    }

    private static func stripFence(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            text = text.replacingOccurrences(of: "```json", with: "")
            text = text.replacingOccurrences(of: "```", with: "")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
