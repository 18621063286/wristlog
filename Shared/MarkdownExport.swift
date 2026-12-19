import Foundation

enum MarkdownExport {
    static func day(
        dayKey: String,
        hours: [HourKey],
        transcript: (HourKey) -> String,
        summary: (HourKey) -> String?,
        highlights: [HourHighlight],
        recap: String?
    ) -> String {
        var lines = ["# \(dayKey)", ""]
        if let recap, !recap.isEmpty {
            lines.append("## 当日回顾")
            lines.append("")
            lines.append(recap)
            lines.append("")
        }
        let dayHighlights = highlights.filter { $0.dayKey == dayKey }
        if !dayHighlights.isEmpty {
            lines.append("## 高光")
            lines.append("")
            for item in dayHighlights {
                lines.append("- \(item.timeLabel) \(item.note)")
                if !item.quote.isEmpty {
                    lines.append("  > \(item.quote)")
                }
            }
            lines.append("")
        }
        for hour in hours {
            lines.append("## \(String(format: "%02d:00", hour.hour))")
            lines.append("")
            if let summary = summary(hour), !summary.isEmpty {
                lines.append(summary)
                lines.append("")
            }
            let text = transcript(hour)
            lines.append(text.isEmpty ? "（这一小时没有转写）" : text)
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
