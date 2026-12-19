import Foundation

enum SummaryPrompt {
    static func hourSummary(dayKey: String, hour: Int, transcript: String, marks: [Date], timeZone: TimeZone) -> String? {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let markLines: String
        if marks.isEmpty {
            markLines = "这一小时没有手动标记。"
        } else {
            let formatter = DateFormatter()
            formatter.timeZone = timeZone
            formatter.dateFormat = "HH:mm:ss"
            markLines = "用户标记过的时刻：\n" + marks.map { "- \(formatter.string(from: $0))" }.joined(separator: "\n")
        }
        return """
        你在整理一段 Apple Watch 全天录音里的一小时内容。
        日期：\(dayKey)
        小时：\(String(format: "%02d:00", hour))–\(String(format: "%02d:00", (hour + 1) % 24))
        \(markLines)

        请用中文输出：
        1. 这一小时发生了什么（3 到 6 句）
        2. 待办或需要跟进的事，没有就写“无”
        3. 值得回听的原话，最多 3 句，尽量保留原词

        转写可能有错。不要编造转写里没有的人名、数字或结论。

        转写：
        \(trimmed)
        """
    }

    static func dayRecap(dayKey: String, hourSummaries: [HourSummary]) -> String? {
        let usable = hourSummaries
            .filter { $0.dayKey == dayKey && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.hour < $1.hour }
        guard !usable.isEmpty else { return nil }
        let body = usable.map { "[\(String(format: "%02d:00", $0.hour))]\n\($0.text)" }.joined(separator: "\n\n")
        return """
        下面是 \(dayKey) 各小时的录音摘要。请用中文写一份当日回顾：
        1. 今天主要发生了什么
        2. 还没做完的事
        3. 值得明天再看一眼的内容

        只根据这些摘要写，不要补充摘要里没有的事实。

        \(body)
        """
    }
}
