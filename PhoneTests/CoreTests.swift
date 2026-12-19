import XCTest
@testable import WristLog

final class CoreTests: XCTestCase {
    func testSHA256KnownValue() {
        let digest = Checksum.sha256Hex(of: Data("abc".utf8))
        XCTAssertEqual(digest, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testHourBucketingUsesProvidedTimeZone() {
        let shanghai = TimeZone(identifier: "Asia/Shanghai")!
        let date = ISO8601DateFormatter().date(from: "2026-12-19T16:30:00Z")!
        let key = HourBucketing.hourKey(for: date, timeZone: shanghai)
        XCTAssertEqual(key.dayKey, "2026-12-20")
        XCTAssertEqual(key.hour, 0)
    }

    func testSegmentsStayInsideTheirHour() {
        let zone = TimeZone(secondsFromGMT: 0)!
        let start = ISO8601DateFormatter().date(from: "2026-12-19T10:59:50Z")!
        let next = ISO8601DateFormatter().date(from: "2026-12-19T11:00:00Z")!
        let segments = [
            AudioSegment(sessionID: UUID(), index: 0, startedAt: start, duration: 10, sha256: "a", byteSize: 1, fileName: "00000.m4a"),
            AudioSegment(sessionID: UUID(), index: 1, startedAt: next, duration: 10, sha256: "b", byteSize: 1, fileName: "00001.m4a"),
        ]
        let ten = HourBucketing.segments(segments, in: HourKey(dayKey: "2026-12-19", hour: 10), timeZone: zone)
        let eleven = HourBucketing.segments(segments, in: HourKey(dayKey: "2026-12-19", hour: 11), timeZone: zone)
        XCTAssertEqual(ten.map(\.index), [0])
        XCTAssertEqual(eleven.map(\.index), [1])
    }

    func testSyncLedgerDetectsDuplicateAndMismatch() {
        let session = UUID()
        let existing = AudioSegment(sessionID: session, index: 2, startedAt: Date(), duration: 10, sha256: "aaa", byteSize: 8, fileName: "00002.m4a")
        XCTAssertEqual(
            SyncLedger.decide(incoming: ReceivedSegment(sessionID: session, index: 2, sha256: "aaa"), existing: existing),
            .duplicate
        )
        XCTAssertEqual(
            SyncLedger.decide(incoming: ReceivedSegment(sessionID: session, index: 2, sha256: "bbb"), existing: existing),
            .checksumMismatch
        )
        XCTAssertEqual(
            SyncLedger.decide(incoming: ReceivedSegment(sessionID: session, index: 3, sha256: "ccc"), existing: nil),
            .store
        )
    }

    func testMissingIndices() {
        XCTAssertEqual(SyncLedger.missingIndices(expectedCount: 4, received: [0, 2]), [1, 3])
        XCTAssertTrue(SyncLedger.isComplete(expectedCount: 2, received: [0, 1]))
        XCTAssertFalse(SyncLedger.isComplete(expectedCount: 2, received: [0]))
    }

    func testHourSummaryPromptRequiresTranscript() {
        XCTAssertNil(SummaryPrompt.hourSummary(dayKey: "2026-12-19", hour: 9, transcript: "  ", marks: [], timeZone: .gmt))
        let prompt = SummaryPrompt.hourSummary(
            dayKey: "2026-12-19",
            hour: 9,
            transcript: "下午三点开会",
            marks: [],
            timeZone: .gmt
        )
        XCTAssertNotNil(prompt)
        XCTAssertTrue(prompt?.contains("下午三点开会") == true)
    }

    func testDayRecapNeedsHourSummaries() {
        XCTAssertNil(SummaryPrompt.dayRecap(dayKey: "2026-12-19", hourSummaries: [], customPrompt: ""))
        let recap = SummaryPrompt.dayRecap(
            dayKey: "2026-12-19",
            hourSummaries: [HourSummary(dayKey: "2026-12-19", hour: 9, text: "开了会", model: "x", updatedAt: Date())],
            customPrompt: ""
        )
        XCTAssertTrue(recap?.contains("开了会") == true)
    }

    func testChatCompletionsURL() {
        XCTAssertEqual(
            LLMParsing.chatCompletionsURL(baseURL: "https://api.openai.com/v1")?.absoluteString,
            "https://api.openai.com/v1/chat/completions"
        )
        XCTAssertEqual(
            LLMParsing.chatCompletionsURL(baseURL: "https://example.com/v1/chat/completions")?.absoluteString,
            "https://example.com/v1/chat/completions"
        )
    }

    func testParseChatCompletion() throws {
        let data = Data(#"{"choices":[{"message":{"content":"  今日回顾  "}}]}"#.utf8)
        XCTAssertEqual(try LLMParsing.messageContent(from: data), "今日回顾")
    }

    func testHourClosesAfterTheHourEnds() {
        let zone = TimeZone(secondsFromGMT: 0)!
        let key = HourKey(dayKey: "2026-12-19", hour: 10)
        let during = ISO8601DateFormatter().date(from: "2026-12-19T10:30:00Z")!
        let after = ISO8601DateFormatter().date(from: "2026-12-19T11:00:00Z")!
        XCTAssertFalse(HourBucketing.hourIsClosed(key, now: during, timeZone: zone, sessionStillRecording: true))
        XCTAssertTrue(HourBucketing.hourIsClosed(key, now: during, timeZone: zone, sessionStillRecording: false))
        XCTAssertTrue(HourBucketing.hourIsClosed(key, now: after, timeZone: zone, sessionStillRecording: true))
    }

    func testSilenceGateKeepsSpeechAndMarks() {
        XCTAssertFalse(SilenceGate.shouldStore(rms: 0.001, markNearby: false))
        XCTAssertTrue(SilenceGate.shouldStore(rms: 0.001, markNearby: true))
        XCTAssertTrue(SilenceGate.shouldStore(rms: 0.2, markNearby: false))
        XCTAssertTrue(SilenceGate.segmentIsSilent(silentFrames: 96, totalFrames: 100, markNearby: false))
        XCTAssertFalse(SilenceGate.segmentIsSilent(silentFrames: 96, totalFrames: 100, markNearby: true))
    }

    func testKeywordSearchFindsTranscript() {
        let session = UUID()
        let segment = AudioSegment(sessionID: session, index: 0, startedAt: Date(), duration: 10, sha256: "a", byteSize: 1, fileName: "00000.m4a")
        let archive = PhoneArchive(
            sessions: [],
            segments: [segment],
            marks: [],
            transcripts: [TranscriptSegment(sessionID: session, index: 0, text: "下午三点开会", engine: "test", updatedAt: Date())],
            hourSummaries: [],
            dayRecaps: []
        )
        let hits = RecordSearch.keyword("开会", archive: archive, timeZone: .current)
        XCTAssertEqual(hits.count, 1)
        XCTAssertTrue(hits[0].snippet.contains("开会"))
        XCTAssertTrue(RecordSearch.keyword("不存在的词", archive: archive, timeZone: .current).isEmpty)
    }

    func testHourNotesParsingReadsJSONAndPlainText() {
        let parsed = HourNotesParsing.parse(#"{"summary":"开了会","score":42,"highlights":[{"time":"09:10","quote":"三点见","note":"约定"}]}"#)
        XCTAssertEqual(parsed.summary, "开了会")
        XCTAssertEqual(parsed.score, 42)
        XCTAssertEqual(parsed.highlights.first?.quote, "三点见")
        let plain = HourNotesParsing.parse("普通总结")
        XCTAssertEqual(plain.summary, "普通总结")
        XCTAssertEqual(plain.score, 0)
    }

    func testMarkdownExportIncludesTranscript() {
        let key = HourKey(dayKey: "2026-12-19", hour: 9)
        let markdown = MarkdownExport.day(
            dayKey: "2026-12-19",
            hours: [key],
            transcript: { _ in "下午三点开会" },
            summary: { _ in "开了会" },
            highlights: [],
            recap: "今天开了会"
        )
        XCTAssertTrue(markdown.contains("今天开了会"))
        XCTAssertTrue(markdown.contains("下午三点开会"))
    }

    func testTodayDurationAndTranscriptionProgress() {
        let session = UUID()
        let start = ISO8601DateFormatter().date(from: "2026-12-19T01:00:00Z")!
        let segments = [
            AudioSegment(sessionID: session, index: 0, startedAt: start, duration: 40, sha256: "a", byteSize: 1, fileName: "00000.m4a"),
            AudioSegment(sessionID: session, index: 1, startedAt: start.addingTimeInterval(40), duration: 20, sha256: "silent", byteSize: 0, fileName: "", isSilent: true),
        ]
        let zone = TimeZone(secondsFromGMT: 0)!
        XCTAssertEqual(DayProgress.recordedSeconds(segments: segments, dayKey: "2026-12-19", timeZone: zone), 60)
        let counts = DayProgress.transcriptionCounts(
            segments: segments,
            transcripts: [TranscriptSegment(sessionID: session, index: 0, text: "开会", engine: "test", updatedAt: Date())]
        )
        XCTAssertEqual(counts.done, 1)
        XCTAssertEqual(counts.total, 1)
    }

    func testTransferGapCountsMissingSegments() {
        let sessionID = UUID()
        let session = RecordingSession(id: sessionID, startedAt: Date(), endedAt: nil, status: .stopped, timeZoneIdentifier: "UTC")
        let segments = [
            AudioSegment(sessionID: sessionID, index: 0, startedAt: Date(), duration: 10, sha256: "a", byteSize: 1, fileName: "00000.m4a"),
            AudioSegment(sessionID: sessionID, index: 2, startedAt: Date(), duration: 10, sha256: "b", byteSize: 1, fileName: "00002.m4a"),
        ]
        let rows = TransferGap.rows(sessions: [session], segments: segments, watchDurations: [sessionID: 30])
        XCTAssertEqual(rows.first?.watchSeconds, 30)
        XCTAssertEqual(rows.first?.phoneSeconds, 20)
        XCTAssertEqual(rows.first?.missingCount, 1)
    }

    func testWatchCleanupWaitsForDelay() {
        let acknowledged = Date()
        XCTAssertTrue(WatchCleanup.shouldDelete(acknowledgedAt: acknowledged, now: acknowledged, delayHours: 0))
        XCTAssertFalse(WatchCleanup.shouldDelete(acknowledgedAt: acknowledged, now: acknowledged.addingTimeInterval(1800), delayHours: 1))
        XCTAssertTrue(WatchCleanup.shouldDelete(acknowledgedAt: acknowledged, now: acknowledged.addingTimeInterval(3600), delayHours: 1))
    }

    func testVoiceMatchThresholdSeparatesSameAndDifferentVoices() {
        let mine: [Float] = [1, 0, 0, 0, 0, 0, 0, 0]
        let similar: [Float] = [0.92, 0.08, 0, 0, 0, 0, 0, 0]
        let different: [Float] = [0, 0, 0, 0, 0, 0, 0, 1]
        let profile = VoiceProfile(id: UUID(), name: "我", isSelf: true, embedding: mine, createdAt: Date())
        XCTAssertGreaterThan(VoiceMatch.cosine(mine, similar), 0.55)
        XCTAssertEqual(VoiceMatch.bestName(embedding: similar, profiles: [profile], threshold: 0.55), "我")
        XCTAssertNil(VoiceMatch.bestName(embedding: different, profiles: [profile], threshold: 0.55))
        XCTAssertEqual(VoiceMatch.embedding(from: Array(repeating: 0.2, count: 16)).count, 8)
    }

    func testChatContextOnlyAttachesWhenAskedAndEnabled() {
        XCTAssertTrue(ChatContext.attachment(explicitAsk: false, usePlace: true, useCalendar: true, placeSummary: "咖啡馆", calendarSummary: "开会").isEmpty)
        let attached = ChatContext.attachment(explicitAsk: true, usePlace: true, useCalendar: false, placeSummary: "咖啡馆", calendarSummary: "开会")
        XCTAssertTrue(attached.contains("咖啡馆"))
        XCTAssertFalse(attached.contains("开会"))
        let prompt = SummaryPrompt.chat(question: "我在哪", records: "无", memories: [], context: attached)
        XCTAssertTrue(prompt.contains("咖啡馆"))
        let recap = SummaryPrompt.dayRecap(
            dayKey: "2026-12-19",
            hourSummaries: [HourSummary(dayKey: "2026-12-19", hour: 9, text: "开了会", model: "x", updatedAt: Date())],
            customPrompt: ""
        )
        XCTAssertFalse(recap?.contains("咖啡馆") == true)
    }
}
