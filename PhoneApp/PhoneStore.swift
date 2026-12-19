import AVFoundation
import Combine
import Foundation
import Speech

@MainActor
final class PhoneStore: ObservableObject {
    @Published var archive = PhoneArchive(sessions: [], segments: [], marks: [], transcripts: [], hourSummaries: [], dayRecaps: [])
    @Published var statusText = "等待手表同步录音。"
    @Published var baseURL = UserDefaults.standard.string(forKey: "llm.baseURL") ?? "https://api.openai.com/v1"
    @Published var model = UserDefaults.standard.string(forKey: "llm.model") ?? "gpt-4.1-mini"
    @Published var localeIdentifier = UserDefaults.standard.string(forKey: "asr.locale") ?? "zh-CN"
    @Published var apiKey = KeychainStore.loadAPIKey()

    private let root: URL
    private let archiveURL: URL
    private let sync = PhoneSync()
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
        sync.activate()
        SFSpeechRecognizer.requestAuthorization { _ in }
    }

    var audioRoot: URL { root.appendingPathComponent("audio", isDirectory: true) }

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

    func transcript(for key: HourKey) -> String {
        let zone = TimeZone.current
        let pieces = HourBucketing.segments(archive.segments, in: key, timeZone: zone)
        return pieces.compactMap { segment in
            archive.transcripts.first(where: { $0.sessionID == segment.sessionID && $0.index == segment.index })?.text
        }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
    }

    func summary(for key: HourKey) -> HourSummary? {
        archive.hourSummaries.first(where: { $0.dayKey == key.dayKey && $0.hour == key.hour })
    }

    func recap(for dayKey: String) -> DayRecap? {
        archive.dayRecaps.first(where: { $0.dayKey == dayKey })
    }

    func marks(in key: HourKey) -> [RecordingMark] {
        let zone = TimeZone.current
        return archive.marks.filter { HourBucketing.hourKey(for: $0.createdAt, timeZone: zone) == key }
            .sorted { $0.createdAt < $1.createdAt }
    }

    func audioURL(for segment: AudioSegment) -> URL {
        audioRoot
            .appendingPathComponent(segment.sessionID.uuidString, isDirectory: true)
            .appendingPathComponent(segment.fileName)
    }

    func assembledHourAudio(for key: HourKey) async throws -> URL {
        let zone = TimeZone.current
        let files = HourBucketing.segments(archive.segments, in: key, timeZone: zone).map(audioURL(for:))
        let output = root.appendingPathComponent("hours/\(key.dayKey)-\(key.hour).m4a")
        try await AudioAssembler.concatenate(files: files, to: output)
        return output
    }

    func saveSettings() {
        UserDefaults.standard.set(baseURL, forKey: "llm.baseURL")
        UserDefaults.standard.set(model, forKey: "llm.model")
        UserDefaults.standard.set(localeIdentifier, forKey: "asr.locale")
        try? KeychainStore.saveAPIKey(apiKey)
        statusText = "设置已保存。"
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
        await transcribePending()
        await summarizeClosedHours()
        await recapClosedDays()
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
            if archive.transcripts.contains(where: { $0.sessionID == segment.sessionID && $0.index == segment.index }) {
                continue
            }
            statusText = "正在本地转写第 \(segment.index + 1) 段…"
            do {
                let result = try await LocalTranscriber.transcribe(fileURL: audioURL(for: segment), locale: locale)
                archive.transcripts.append(
                    TranscriptSegment(
                        sessionID: segment.sessionID,
                        index: segment.index,
                        text: result.text,
                        engine: result.engine,
                        updatedAt: Date()
                    )
                )
                persist()
            } catch {
                statusText = "转写失败：\(error.localizedDescription)"
                return
            }
        }
    }

    private func summarizeClosedHours() async {
        let settings = SummarySettings(baseURL: baseURL, model: model, apiKey: apiKey)
        guard !settings.apiKey.isEmpty else { return }
        let zone = TimeZone.current
        let recording = archive.sessions.contains(where: { $0.status == .recording })
        for day in days {
            for key in hours(on: day) {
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
                    let summary = try await SummaryClient.complete(prompt: prompt, settings: settings)
                    archive.hourSummaries.append(
                        HourSummary(dayKey: key.dayKey, hour: key.hour, text: summary, model: model, updatedAt: Date())
                    )
                    persist()
                } catch {
                    statusText = error.localizedDescription
                    return
                }
            }
        }
    }

    private func recapClosedDays() async {
        let settings = SummarySettings(baseURL: baseURL, model: model, apiKey: apiKey)
        guard !settings.apiKey.isEmpty else { return }
        let today = HourBucketing.dayKey(for: Date(), timeZone: .current)
        for day in days where day < today {
            if archive.dayRecaps.contains(where: { $0.dayKey == day }) { continue }
            let summaries = archive.hourSummaries.filter { $0.dayKey == day }
            guard let prompt = SummaryPrompt.dayRecap(dayKey: day, hourSummaries: summaries) else { continue }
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

    private func persist() {
        try? JSONStore.save(archive, to: archiveURL)
    }
}
