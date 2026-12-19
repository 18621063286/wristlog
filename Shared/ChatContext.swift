import Foundation

enum ChatContext {
    static func attachment(
        explicitAsk: Bool,
        usePlace: Bool,
        useCalendar: Bool,
        placeSummary: String,
        calendarSummary: String
    ) -> String {
        guard explicitAsk else { return "" }
        var parts: [String] = []
        if usePlace {
            let text = placeSummary.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { parts.append("地点摘要：\n\(text)") }
        }
        if useCalendar {
            let text = calendarSummary.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { parts.append("日程摘要：\n\(text)") }
        }
        return parts.joined(separator: "\n\n")
    }
}
