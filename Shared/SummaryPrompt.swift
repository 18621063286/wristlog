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
            markLines = "用户标记过的时刻，写高光时请优先看这些时刻附近的话：\n" + marks.map { "- \(formatter.string(from: $0))" }.joined(separator: "\n")
        }
        return """
        你在整理一段 Apple Watch 全天录音里的一小时内容。
        日期：\(dayKey)
        小时：\(String(format: "%02d:00", hour))–\(String(format: "%02d:00", (hour + 1) % 24))
        \(markLines)

        只输出 JSON，不要 Markdown：
        {"summary":"中文总结，含发生了什么、待办、值得回听的原话","score":0到100的整数，表示这一小时有多少值得回看的内容,"highlights":[{"time":"HH:mm","quote":"原话","note":"为什么值得回看"}]}

        highlights 最多 3 条。转写可能有错。不要编造转写里没有的人名、数字或结论。没有值得留下的内容时 highlights 用空数组，score 给低分。

        转写：
        \(trimmed)
        """
    }

    static func dayRecap(dayKey: String, hourSummaries: [HourSummary], customPrompt: String) -> String? {
        let usable = hourSummaries
            .filter { $0.dayKey == dayKey && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.hour < $1.hour }
        guard !usable.isEmpty else { return nil }
        let body = usable.map { "[\(String(format: "%02d:00", $0.hour))]\n\($0.text)" }.joined(separator: "\n\n")
        let extra = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let instruction = extra.isEmpty
            ? "请用中文写一份当日回顾：今天主要发生了什么、还没做完的事、值得明天再看一眼的内容。"
            : extra
        return """
        下面是 \(dayKey) 各小时的录音摘要。\(instruction)

        只根据这些摘要写，不要补充摘要里没有的事实。

        \(body)
        """
    }

    static func chat(question: String, records: String, memories: [String], context: String = "") -> String {
        let memoryText = memories.isEmpty ? "没有已保存的记忆。" : memories.map { "- \($0)" }.joined(separator: "\n")
        let contextBlock = context.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : "\n\n补充上下文：\n\(context)"
        return """
        根据下面的记录回答问题。回答里引用原话时，标明日期和小时。记录里没有的内容不要编造。

        记忆：
        \(memoryText)

        记录：
        \(records)\(contextBlock)

        问题：
        \(question)
        """
    }
}
