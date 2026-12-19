import AVFoundation
import Combine
import CoreLocation
import Foundation
import Speech

@MainActor
final class PhoneStore: ObservableObject {
    @Published var archive = PhoneArchive(sessions: [], segments: [], marks: [], transcripts: [], hourSummaries: [], dayRecaps: [])
    @Published var statusText = "等待手表同步录音。"
    @Published var baseURL = UserDefaults.standard.string(forKey: "llm.baseURL") ?? "https://api.deepseek.com/v1"
    @Published var model = UserDefaults.standard.string(forKey: "llm.model") ?? "deepseek-chat"
    @Published var localeIdentifier = UserDefaults.standard.string(forKey: "asr.locale") ?? "zh-CN"
    @Published var apiKey = KeychainStore.loadAPIKey()
    @Published var providerRaw = UserDefaults.standard.string(forKey: "llm.provider") ?? AIProvider.deepseek.rawValue
    @Published var autoSummaries = UserDefaults.standard.object(forKey: "ai.autoSummaries") as? Bool ?? true
    @Published var autoReflection = UserDefaults.standard.object(forKey: "ai.autoReflection") as? Bool ?? true
    @Published var autoTranscribe = UserDefaults.standard.object(forKey: "asr.auto") as? Bool ?? true
    @Published var reflectionPrompt = UserDefaults.standard.string(forKey: "ai.reflectionPrompt") ?? ""
    @Published var retentionDays = UserDefaults.standard.object(forKey: "archive.retentionDays") as? Int ?? 30
    @Published var chatAnswer = ""
    @Published var cleanupHours = UserDefaults.standard.object(forKey: "watch.cleanupHours") as? Int ?? 1
    @Published var stopWhenCharging = UserDefaults.standard.object(forKey: "watch.stopWhenCharging") as? Bool ?? false
    @Published var transferImmediately = UserDefaults.standard.object(forKey: "watch.transferImmediately") as? Bool ?? true
    @Published var watchFaceRaw = UserDefaults.standard.string(forKey: "watch.face") ?? WatchFaceStyle.duration.rawValue
    @Published var followWatchFace = UserDefaults.standard.object(forKey: "watch.followFace") as? Bool ?? true
    @Published var locationEnabled = UserDefaults.standard.object(forKey: "context.location") as? Bool ?? false
    @Published var calendarEnabled = UserDefaults.standard.object(forKey: "context.calendar") as? Bool ?? false
    @Published var usePlaceWhenAsked = UserDefaults.standard.object(forKey: "context.askPlace") as? Bool ?? false
    @Published var useCalendarWhenAsked = UserDefaults.standard.object(forKey: "context.askCalendar") as? Bool ?? false
    @Published var identifySpeakers = UserDefaults.standard.object(forKey: "voice.identify") as? Bool ?? true
    @Published var voiceThreshold = UserDefaults.standard.object(forKey: "voice.threshold") as? Double ?? 0.55
    @Published var watchPaired = false
    @Published var watchInstalled = false
    @Published var watchReachable = false
    @Published var watchDurations: [UUID: Int] = [:]
    @Published var feedbackDraft = ""

    private let root: URL
    private let archiveURL: URL
    private let sync = PhoneSync()
    private let places = PlaceCalendarService()
    private let voiceRecorder = VoiceRecorder()
    private var processing = false

    init() {
        root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WristLog", isDirectory: true)
        archiveURL = root.appendingPathComponent("archive.json")
        try? FileManager.default.createDirectory(at: audioRoot, withIntermediateDirectories: true)
        if let loaded = try? JSONStore.load(PhoneArchive.self, from: archiveURL) {
            archive = loaded
        }
        sync.onSession = { [weak self] session in
            Task { @MainActor in self?.upsert(session) }
        }
        sync.onMark = { [weak self] mark in
            Task { @MainActor in self?.upsert(mark) }
        }
        sync.onSegment = { [weak self] segment, url in
            Task { @MainActor in self?.receive(segment, fileURL: url) }
        }
        sync.onSilent = { [weak self] segment in
            Task { @MainActor in self?.receiveSilent(segment) }
        }
        sync.onInventory = { [weak self] sessionID, seconds, _ in
            Task { @MainActor in self?.watchDurations[sessionID] = seconds }
        }
        sync.onReachability = { [weak self] in
            Task { @MainActor in self?.refreshWatchState() }
        }
        places.onPlace = { [weak self] sample in
            Task { @MainActor in self?.storePlace(sample) }
        }
        sync.activate()
        refreshWatchState()
        pushWatchSettings()
        SFSpeechRecognizer.requestAuthorization { _ in }
    }

    var audioRoot: URL { root.appendingPathComponent("audio", isDirectory: true) }

    var provider: AIProvider {
        get { AIProvider(rawValue: providerRaw) ?? .custom }
        set {
            providerRaw = newValue.rawValue
            if newValue != .custom {
                baseURL = newValue.defaultBaseURL
                model = newValue.defaultModel
            }
        }
    }

    var watchFace: WatchFaceStyle {
        get { WatchFaceStyle(rawValue: watchFaceRaw) ?? .duration }
        set { watchFaceRaw = newValue.rawValue }
    }

    var todayKey: String {
        HourBucketing.dayKey(for: Date(), timeZone: .current)
    }

    var todayRecordedText: String {
        DayProgress.formatMinutes(DayProgress.recordedSeconds(segments: archive.segments, dayKey: todayKey, timeZone: .current))
    }

    var processingText: String {
        let counts = DayProgress.transcriptionCounts(segments: archive.segments, transcripts: archive.transcripts)
        if counts.total == 0 { return "还没有需要转写的录音。" }
        if counts.done >= counts.total { return "今天的录音已转写完。" }
        return "正在准备转写 · \(counts.done)/\(counts.total)"
    }

    var watchStatusText: String {
        if !watchPaired { return "未配对 Apple Watch" }
        if !watchInstalled { return "已配对 · 手表上还没有腕记" }
        if watchReachable { return "已配对 · 可达" }
        return "已配对 · 暂不可达"
    }

    var transferRows: [TransferRow] {
        TransferGap.rows(sessions: archive.sessions, segments: archive.segments, watchDurations: watchDurations)
    }

    var days: [String] {
        let zone = TimeZone.current
        let keys = Set(archive.segments.map { HourBucketing.dayKey(for: $0.startedAt, timeZone: zone) })
        return keys.sorted(by: >)
    }

    func hours(on dayKey: String) -> [HourKey] {
        let zone = TimeZone.current
        let keys = Set(archive.segments.compactMap { segment -> HourKey? in
            let key = HourBucketing.hourKey(for: segment.startedAt, timeZone: zone)
            return key.dayKey == dayKey ? key : nil
        })
        return keys.sorted { $0.hour < $1.hour }
    }

    func hourScores(on dayKey: String) -> [Int] {
        (0..<24).map { hour in
            let key = HourKey(dayKey: dayKey, hour: hour)
            if let score = summary(for: key)?.score, score > 0 { return score }
            let text = transcript(for: key)
            if text.isEmpty { return archive.segments.contains(where: { HourBucketing.hourKey(for: $0.startedAt, timeZone: .current) == key }) ? 8 : 0 }
            return min(100, max(12, text.count / 4))
        }
    }

    func transcript(for key: HourKey) -> String {
        transcriptPieces(for: key).map(\.text).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    func hourPreview(for key: HourKey) -> String {
        if let summary = summary(for: key)?.text, !summary.isEmpty { return summary }
        let text = transcript(for: key)
        if !text.isEmpty { return text }
        let zone = TimeZone.current
        let segments = HourBucketing.segments(archive.segments, in: key, timeZone: zone)
        if !segments.isEmpty && segments.allSatisfy(\.isSilent) { return "安静" }
        return "尚未转写"
    }

    func transcriptPieces(for key: HourKey) -> [TranscriptSegment] {
        let zone = TimeZone.current
        return HourBucketing.segments(archive.segments, in: key, timeZone: zone).compactMap { segment in
            archive.transcripts.first(where: { $0.sessionID == segment.sessionID && $0.index == segment.index })
        }
    }

    func summary(for key: HourKey) -> HourSummary? {
        archive.hourSummaries.first(where: { $0.dayKey == key.dayKey && $0.hour == key.hour })
    }

    func recap(for dayKey: String) -> DayRecap? {
        archive.dayRecaps.first(where: { $0.dayKey == dayKey })
    }

    func highlights(on dayKey: String) -> [HourHighlight] {
        archive.highlights.filter { $0.dayKey == dayKey }.sorted { $0.hour < $1.hour }
    }

    func marks(in key: HourKey) -> [RecordingMark] {
        let zone = TimeZone.current
        return archive.marks.filter { HourBucketing.hourKey(for: $0.createdAt, timeZone: zone) == key }
            .sorted { $0.createdAt < $1.createdAt }
    }

    func audioURL(for segment: AudioSegment) -> URL {
        audioRoot
            .appendingPathComponent(segment.sessionID.uuidString, isDirectory: true)
            .appendingPathComponent(segment.fileName.isEmpty ? "silent.m4a" : segment.fileName)
    }

    func assembledHourAudio(for key: HourKey) async throws -> URL {
        let zone = TimeZone.current
        let segments = HourBucketing.segments(archive.segments, in: key, timeZone: zone)
        var files: [URL] = []
        for segment in segments {
            if segment.isSilent {
                let silence = root.appendingPathComponent("silence/\(segment.id).m4a")
                if !FileManager.default.fileExists(atPath: silence.path) {
                    try AudioAssembler.silenceFile(duration: segment.duration, to: silence)
                }
                files.append(silence)
            } else {
                let url = audioURL(for: segment)
                if FileManager.default.fileExists(atPath: url.path) {
                    files.append(url)
                }
            }
        }
        let output = root.appendingPathComponent("hours/\(key.dayKey)-\(key.hour).m4a")
        try await AudioAssembler.concatenate(files: files, to: output)
        return output
    }

    func saveSettings() {
        UserDefaults.standard.set(baseURL, forKey: "llm.baseURL")
        UserDefaults.standard.set(model, forKey: "llm.model")
        UserDefaults.standard.set(localeIdentifier, forKey: "asr.locale")
        UserDefaults.standard.set(providerRaw, forKey: "llm.provider")
        UserDefaults.standard.set(autoSummaries, forKey: "ai.autoSummaries")
        UserDefaults.standard.set(autoReflection, forKey: "ai.autoReflection")
        UserDefaults.standard.set(autoTranscribe, forKey: "asr.auto")
        UserDefaults.standard.set(reflectionPrompt, forKey: "ai.reflectionPrompt")
        UserDefaults.standard.set(retentionDays, forKey: "archive.retentionDays")
        UserDefaults.standard.set(cleanupHours, forKey: "watch.cleanupHours")
        UserDefaults.standard.set(stopWhenCharging, forKey: "watch.stopWhenCharging")
        UserDefaults.standard.set(transferImmediately, forKey: "watch.transferImmediately")
        UserDefaults.standard.set(watchFaceRaw, forKey: "watch.face")
        UserDefaults.standard.set(followWatchFace, forKey: "watch.followFace")
        UserDefaults.standard.set(locationEnabled, forKey: "context.location")
        UserDefaults.standard.set(calendarEnabled, forKey: "context.calendar")
        UserDefaults.standard.set(usePlaceWhenAsked, forKey: "context.askPlace")
        UserDefaults.standard.set(useCalendarWhenAsked, forKey: "context.askCalendar")
        UserDefaults.standard.set(identifySpeakers, forKey: "voice.identify")
        UserDefaults.standard.set(voiceThreshold, forKey: "voice.threshold")
        try? KeychainStore.saveAPIKey(apiKey)
        pushWatchSettings()
        statusText = "设置已保存。"
    }

    func refreshWatchState() {
        watchPaired = sync.isPaired
        watchInstalled = sync.isWatchAppInstalled
        watchReachable = sync.isReachable
    }

    func pushWatchSettings() {
        sync.pushSettings(
            WatchRemoteSettings(
                cleanupHours: cleanupHours,
                stopWhenCharging: stopWhenCharging,
                transferImmediately: transferImmediately,
                watchFace: watchFace
            )
        )
    }

    func requestWatchStart() {
        refreshWatchState()
        if sync.sendCommand("start") {
            statusText = "已请手表开始录音。"
        } else {
            statusText = "手表暂时连不上。请在 Apple Watch 上打开腕记，再轻点开始。"
        }
    }

    func retryTransfer(sessionID: UUID) {
        sync.retry(sessionID: sessionID)
        statusText = "已请手表重传这条录音。"
    }

    func enableLocation() {
        locationEnabled = true
        places.requestLocation()
        saveSettings()
    }

    func enableCalendar() async {
        calendarEnabled = true
        await places.requestCalendar()
        saveSettings()
    }

    func currentContextSummary() -> String {
        var parts: [String] = []
        if locationEnabled {
            let labels = archive.places.suffix(8).map { sample in
                sample.label.isEmpty ? "一处未命名地点" : sample.label
            }
            parts.append(labels.isEmpty ? "还没有地点记录。" : labels.joined(separator: "\n"))
        }
        if calendarEnabled {
            let calendar = places.todayCalendarSummary()
            parts.append(calendar.isEmpty ? "今天没有读到日程。" : calendar)
        }
        return parts.isEmpty ? "位置和日历都还没打开。" : parts.joined(separator: "\n\n")
    }

    func enrollVoice(name: String, isSelf: Bool) async {
        do {
            statusText = "请对着手机说几句话…"
            let url = try await voiceRecorder.recordSample()
            let embedding = try VoiceEmbedder.embedding(from: url)
            archive.voiceProfiles.removeAll { $0.isSelf && isSelf }
            archive.voiceProfiles.append(
                VoiceProfile(id: UUID(), name: name, isSelf: isSelf, embedding: embedding, createdAt: Date())
            )
            persist()
            statusText = "已保存\(name)的声音样本。"
        } catch {
            statusText = error.localizedDescription
        }
    }

    func updateSpeaker(sessionID: UUID, index: Int, name: String) {
        guard let position = archive.transcripts.firstIndex(where: { $0.sessionID == sessionID && $0.index == index }) else { return }
        archive.transcripts[position].speakerName = name
        persist()
    }

    func search(_ query: String) -> [SearchHit] {
        RecordSearch.keyword(query, archive: archive, timeZone: .current)
    }

    func exportMarkdown(dayKey: String) -> String {
        MarkdownExport.day(
            dayKey: dayKey,
            hours: hours(on: dayKey),
            transcript: { transcript(for: $0) },
            summary: { summary(for: $0)?.text },
            highlights: archive.highlights,
            recap: recap(for: dayKey)?.text
        )
    }

    func updateTranscript(sessionID: UUID, index: Int, text: String) {
        guard let position = archive.transcripts.firstIndex(where: { $0.sessionID == sessionID && $0.index == index }) else { return }
        archive.transcripts[position].text = text
        archive.transcripts[position].updatedAt = Date()
        persist()
    }

    func deleteHour(_ key: HourKey) {
        let zone = TimeZone.current
        let doomed = HourBucketing.segments(archive.segments, in: key, timeZone: zone)
        for segment in doomed where !segment.isSilent {
            try? FileManager.default.removeItem(at: audioURL(for: segment))
        }
        let ids = Set(doomed.map(\.id))
        archive.segments.removeAll { ids.contains($0.id) }
        archive.transcripts.removeAll { transcript in
            doomed.contains { $0.sessionID == transcript.sessionID && $0.index == transcript.index }
        }
        archive.hourSummaries.removeAll { $0.dayKey == key.dayKey && $0.hour == key.hour }
        archive.highlights.removeAll { $0.dayKey == key.dayKey && $0.hour == key.hour }
        persist()
        statusText = "已删除 \(key.dayKey) \(String(format: "%02d:00", key.hour))。"
    }

    func regenerateHour(_ key: HourKey) async {
        archive.hourSummaries.removeAll { $0.dayKey == key.dayKey && $0.hour == key.hour }
        archive.highlights.removeAll { $0.dayKey == key.dayKey && $0.hour == key.hour }
        persist()
        await summarizeClosedHours(force: key)
    }

    func nudgeRecap(dayKey: String) async {
        archive.dayRecaps.removeAll { $0.dayKey == dayKey }
        persist()
        await recapClosedDays(force: dayKey)
    }

    func ask(_ question: String) async {
        let settings = SummarySettings(baseURL: baseURL, model: model, apiKey: apiKey)
        let records = days.prefix(7).flatMap { day in
            hours(on: day).map { key in
                "[\(key.dayKey) \(String(format: "%02d:00", key.hour))]\n\(transcript(for: key))"
            }
        }.joined(separator: "\n\n")
        let placeSummary = archive.places.suffix(8).map { $0.label.isEmpty ? "一处未命名地点" : $0.label }.joined(separator: "\n")
        let context = ChatContext.attachment(
            explicitAsk: true,
            usePlace: usePlaceWhenAsked && locationEnabled,
            useCalendar: useCalendarWhenAsked && calendarEnabled,
            placeSummary: placeSummary,
            calendarSummary: places.todayCalendarSummary()
        )
        let prompt = SummaryPrompt.chat(
            question: question,
            records: records,
            memories: archive.memories.filter(\.isActive).map(\.text),
            context: context
        )
        do {
            chatAnswer = try await SummaryClient.complete(prompt: prompt, settings: settings)
        } catch {
            chatAnswer = error.localizedDescription
        }
    }

    func setMemoryActive(id: UUID, active: Bool) {
        guard let index = archive.memories.firstIndex(where: { $0.id == id }) else { return }
        archive.memories[index].isActive = active
        persist()
    }

    func importAudio(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let data = try Data(contentsOf: url)
            let session = RecordingSession(
                id: UUID(),
                startedAt: Date(),
                endedAt: Date(),
                status: .stopped,
                timeZoneIdentifier: TimeZone.current.identifier
            )
            let fileName = "00000.m4a"
            let segment = AudioSegment(
                sessionID: session.id,
                index: 0,
                startedAt: session.startedAt,
                duration: 0,
                sha256: Checksum.sha256Hex(of: data),
                byteSize: data.count,
                fileName: fileName
            )
            upsert(session)
            let directory = audioRoot.appendingPathComponent(session.id.uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent(fileName), options: .atomic)
            receive(segment, fileURL: directory.appendingPathComponent(fileName), alreadyStored: true)
        } catch {
            statusText = "导入失败：\(error.localizedDescription)"
        }
    }

    func processPending() async {
        guard !processing else { return }
        processing = true
        defer { processing = false }
        if autoTranscribe {
            await transcribePending()
        }
        if autoSummaries {
            await summarizeClosedHours()
        }
        if autoReflection {
            await recapClosedDays()
        }
        purgeExpiredAudio()
    }

    private func receiveSilent(_ segment: AudioSegment) {
        if archive.segments.contains(where: { $0.id == segment.id }) {
            sync.ack(sessionID: segment.sessionID, index: segment.index, sha256: segment.sha256)
            return
        }
        archive.segments.append(segment)
        archive.transcripts.append(
            TranscriptSegment(sessionID: segment.sessionID, index: segment.index, text: "", engine: "silence", updatedAt: Date())
        )
        persist()
        sync.ack(sessionID: segment.sessionID, index: segment.index, sha256: segment.sha256)
        statusText = "收到一段安静录音，时间轴已保留。"
    }

    private func receive(_ segment: AudioSegment, fileURL: URL, alreadyStored: Bool = false) {
        let existing = archive.segments.first(where: { $0.sessionID == segment.sessionID && $0.index == segment.index })
        switch SyncLedger.decide(
            incoming: ReceivedSegment(sessionID: segment.sessionID, index: segment.index, sha256: segment.sha256),
            existing: existing
        ) {
        case .duplicate:
            sync.ack(sessionID: segment.sessionID, index: segment.index, sha256: segment.sha256)
            statusText = "收到重复片段，已忽略。"
        case .checksumMismatch:
            statusText = "片段校验不一致，已保留先到的版本。"
        case .store:
            do {
                let actual = try Checksum.sha256Hex(ofFile: fileURL)
                guard actual == segment.sha256 else {
                    statusText = "片段校验失败，等待手表重传。"
                    return
                }
                if !alreadyStored {
                    let directory = audioRoot.appendingPathComponent(segment.sessionID.uuidString, isDirectory: true)
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let destination = directory.appendingPathComponent(segment.fileName)
                    if FileManager.default.fileExists(atPath: destination.path) {
                        try FileManager.default.removeItem(at: destination)
                    }
                    try FileManager.default.copyItem(at: fileURL, to: destination)
                }
                archive.segments.append(segment)
                persist()
                sync.ack(sessionID: segment.sessionID, index: segment.index, sha256: segment.sha256)
                statusText = "已收到 \(archive.segments.count) 段录音。"
                Task { await processPending() }
            } catch {
                statusText = "保存片段失败：\(error.localizedDescription)"
            }
        }
    }

    private func upsert(_ session: RecordingSession) {
        if let index = archive.sessions.firstIndex(where: { $0.id == session.id }) {
            archive.sessions[index] = session
        } else {
            archive.sessions.append(session)
        }
        persist()
        if locationEnabled, session.status == .recording {
            places.capturePlaceIfAllowed()
        }
        Task { await processPending() }
    }

    private func upsert(_ mark: RecordingMark) {
        if !archive.marks.contains(where: { $0.id == mark.id }) {
            archive.marks.append(mark)
            persist()
        }
    }

    private func transcribePending() async {
        let locale = Locale(identifier: localeIdentifier)
        for segment in archive.segments.sorted(by: { $0.startedAt < $1.startedAt }) {
            if segment.isSilent { continue }
            if archive.transcripts.contains(where: { $0.sessionID == segment.sessionID && $0.index == segment.index }) {
                continue
            }
            statusText = "正在本地转写第 \(segment.index + 1) 段…"
            do {
                let result = try await LocalTranscriber.transcribe(fileURL: audioURL(for: segment), locale: locale)
                var speaker = ""
                if identifySpeakers, !archive.voiceProfiles.isEmpty, let embedding = try? VoiceEmbedder.embedding(from: audioURL(for: segment)) {
                    speaker = VoiceMatch.bestName(
                        embedding: embedding,
                        profiles: archive.voiceProfiles,
                        threshold: Float(voiceThreshold)
                    ) ?? ""
                }
                archive.transcripts.append(
                    TranscriptSegment(
                        sessionID: segment.sessionID,
                        index: segment.index,
                        text: result.text,
                        engine: result.engine,
                        updatedAt: Date(),
                        speakerName: speaker
                    )
                )
                persist()
            } catch {
                statusText = "转写失败：\(error.localizedDescription)"
                return
            }
        }
    }

    private func summarizeClosedHours(force: HourKey? = nil) async {
        let settings = SummarySettings(baseURL: baseURL, model: model, apiKey: apiKey)
        guard !settings.apiKey.isEmpty else { return }
        let zone = TimeZone.current
        let recording = archive.sessions.contains(where: { $0.status == .recording })
        for day in days {
            for key in hours(on: day) {
                if let force, force != key { continue }
                if archive.hourSummaries.contains(where: { $0.dayKey == key.dayKey && $0.hour == key.hour }) {
                    continue
                }
                guard HourBucketing.hourIsClosed(key, now: Date(), timeZone: zone, sessionStillRecording: recording) else {
                    continue
                }
                let text = transcript(for: key)
                let markDates = marks(in: key).map(\.createdAt)
                guard let prompt = SummaryPrompt.hourSummary(
                    dayKey: key.dayKey,
                    hour: key.hour,
                    transcript: text,
                    marks: markDates,
                    timeZone: zone
                ) else { continue }
                statusText = "正在总结 \(key.dayKey) \(String(format: "%02d:00", key.hour))…"
                do {
                    let raw = try await SummaryClient.complete(prompt: prompt, settings: settings)
                    let parsed = HourNotesParsing.parse(raw)
                    archive.hourSummaries.append(
                        HourSummary(dayKey: key.dayKey, hour: key.hour, text: parsed.summary, model: model, updatedAt: Date(), score: parsed.score)
                    )
                    for item in parsed.highlights {
                        archive.highlights.append(
                            HourHighlight(
                                id: UUID(),
                                dayKey: key.dayKey,
                                hour: key.hour,
                                timeLabel: item.time.isEmpty ? String(format: "%02d:00", key.hour) : item.time,
                                quote: item.quote,
                                note: item.note
                            )
                        )
                    }
                    persist()
                } catch {
                    statusText = error.localizedDescription
                    return
                }
            }
        }
    }

    private func recapClosedDays(force: String? = nil) async {
        let settings = SummarySettings(baseURL: baseURL, model: model, apiKey: apiKey)
        guard !settings.apiKey.isEmpty else { return }
        let today = HourBucketing.dayKey(for: Date(), timeZone: .current)
        for day in days where force == nil ? day < today : day == force {
            if archive.dayRecaps.contains(where: { $0.dayKey == day }) { continue }
            let summaries = archive.hourSummaries.filter { $0.dayKey == day }
            guard let prompt = SummaryPrompt.dayRecap(dayKey: day, hourSummaries: summaries, customPrompt: reflectionPrompt) else { continue }
            do {
                let text = try await SummaryClient.complete(prompt: prompt, settings: settings)
                archive.dayRecaps.append(DayRecap(dayKey: day, text: text, model: model, updatedAt: Date()))
                persist()
            } catch {
                statusText = error.localizedDescription
                return
            }
        }
    }

    private func purgeExpiredAudio() {
        guard retentionDays > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(retentionDays) * 86_400)
        for segment in archive.segments where !segment.isSilent && segment.startedAt < cutoff {
            let transcribed = archive.transcripts.contains { $0.sessionID == segment.sessionID && $0.index == segment.index }
            if transcribed {
                try? FileManager.default.removeItem(at: audioURL(for: segment))
            }
        }
    }

    private func storePlace(_ sample: PlaceSample) {
        archive.places.append(sample)
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        archive.places.removeAll { $0.recordedAt < cutoff }
        persist()
        Task { await labelPlace(sample) }
    }

    private func labelPlace(_ sample: PlaceSample) async {
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: sample.latitude, longitude: sample.longitude)
        guard let placemark = try? await geocoder.reverseGeocodeLocation(location).first else { return }
        let label = [placemark.subLocality, placemark.locality].compactMap { $0 }.joined(separator: " · ")
        guard !label.isEmpty, let index = archive.places.firstIndex(where: { $0.id == sample.id }) else { return }
        archive.places[index].label = label
        persist()
    }

    private func persist() {
        try? JSONStore.save(archive, to: archiveURL)
    }
}
