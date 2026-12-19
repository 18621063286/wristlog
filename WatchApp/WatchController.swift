import AVFoundation
import Combine
import Foundation
import WatchKit

@MainActor
final class WatchController: ObservableObject {
    @Published var isRecording = false
    @Published var elapsedText = "00:00:00"
    @Published var statusText = "轻点开始。录音时再点一下标记，长按结束。"
    @Published var pendingText = "待同步 0 秒"
    @Published var todayText = "今天 0 秒"
    @Published var markFlash = false

    let versionText = "数据只留在本机。（版本 0.2.0）"

    private let store = WatchStore()
    private let recorder: WatchRecorder
    private let sync = WatchSync()
    private var manifest: WatchManifest
    private var currentSession: RecordingSession?
    private var startedAt: Date?
    private var timer: Timer?
    private var interruptionStartedAt: Date?
    private var resumeAttempts = 0

    init() {
        recorder = WatchRecorder(store: store)
        manifest = store.load()
        recorder.delegate = self
        sync.onAck = { [weak self] sessionID, index, sha256 in
            Task { @MainActor in
                self?.handleAck(sessionID: sessionID, index: index, sha256: sha256)
            }
        }
        sync.activate()
        WKInterfaceDevice.current().isBatteryMonitoringEnabled = true
        observeInterruptions()
        recoverInterruptedSession()
        republishPending()
        refreshSyncText()
    }

    func start() async {
        let granted = await AVAudioApplication.requestRecordPermission()
        guard granted else {
            statusText = "需要麦克风权限才能录音。"
            return
        }
        do {
            let session = RecordingSession(
                id: UUID(),
                startedAt: Date(),
                endedAt: nil,
                status: .recording,
                timeZoneIdentifier: TimeZone.current.identifier
            )
            currentSession = session
            startedAt = session.startedAt
            manifest.sessions.append(session)
            try store.save(manifest)
            try recorder.start(sessionID: session.id, startingIndex: 0)
            sync.sendSession(session)
            isRecording = true
            interruptionStartedAt = nil
            resumeAttempts = 0
            statusText = "录音中。轻点标记，长按结束。"
            startTimer()
            refreshSyncText()
        } catch {
            statusText = "无法开始录音：\(error.localizedDescription)"
        }
    }

    func addMark() {
        guard let session = currentSession, isRecording else { return }
        let mark = RecordingMark(id: UUID(), sessionID: session.id, createdAt: Date())
        manifest.marks.append(mark)
        try? store.save(manifest)
        recorder.noteMark(at: mark.createdAt)
        sync.sendMark(mark)
        markFlash = true
        statusText = "已标记 \(Self.clock.string(from: mark.createdAt))"
        WKInterfaceDevice.current().play(.click)
    }

    func stop() {
        recorder.stop()
        finishSession(status: .stopped)
        syncNow()
    }

    func syncNow() {
        republishPending()
        refreshSyncText()
        statusText = pendingSeconds() == 0 ? "没有待同步的录音。" : "正在把录音发到 iPhone。"
    }

    private func finishSession(status: SessionStatus) {
        timer?.invalidate()
        timer = nil
        isRecording = false
        if var session = currentSession {
            session.endedAt = Date()
            session.status = status
            if let index = manifest.sessions.firstIndex(where: { $0.id == session.id }) {
                manifest.sessions[index] = session
            }
            try? store.save(manifest)
            sync.sendSession(session)
        }
        currentSession = nil
        startedAt = nil
        elapsedText = "00:00:00"
        statusText = status == .interrupted ? "录音被中断，已保存现有片段。" : "已停止。片段会同步到 iPhone。"
        refreshSyncText()
    }

    private func observeInterruptions() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in
                self?.handleInterruption(notification)
            }
        }
    }

    private func handleInterruption(_ notification: Notification) {
        guard isRecording else { return }
        let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        guard let typeValue, let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        switch type {
        case .began:
            recorder.stop()
            interruptionStartedAt = Date()
            statusText = "录音被系统打断，结束后会尝试继续。"
        case .ended:
            Task { await resumeAfterInterruption() }
        @unknown default:
            recorder.stop()
            finishSession(status: .interrupted)
        }
    }

    private func resumeAfterInterruption() async {
        guard let session = currentSession else { return }
        if batteryTooLow() {
            finishSession(status: .interrupted)
            statusText = "电量偏低，已停止录音。"
            return
        }
        if let started = interruptionStartedAt, Date().timeIntervalSince(started) > 3600 {
            finishSession(status: .interrupted)
            statusText = "打断超过一小时，请重新开始。"
            return
        }
        let nextIndex = (manifest.segments.filter { $0.sessionID == session.id }.map(\.index).max() ?? -1) + 1
        do {
            try recorder.start(sessionID: session.id, startingIndex: nextIndex)
            isRecording = true
            interruptionStartedAt = nil
            resumeAttempts = 0
            statusText = "打断结束，已继续录音。"
        } catch {
            resumeAttempts += 1
            if resumeAttempts >= 3 {
                finishSession(status: .interrupted)
                statusText = "打断后没能自动继续，请重新打开腕记再开始。"
            } else {
                statusText = "正在尝试继续录音…"
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                await resumeAfterInterruption()
            }
        }
    }

    private func batteryTooLow() -> Bool {
        let level = WKInterfaceDevice.current().batteryLevel
        return level >= 0 && level < 0.05
    }

    private func recoverInterruptedSession() {
        guard let index = manifest.sessions.lastIndex(where: { $0.status == .recording }) else { return }
        manifest.sessions[index].status = .interrupted
        manifest.sessions[index].endedAt = Date()
        try? store.save(manifest)
        statusText = "上次录音没有正常结束，已保存现有片段。"
    }

    private func republishPending() {
        let acked = Set(manifest.acknowledgedSegmentIDs)
        for segment in manifest.segments where !acked.contains(segment.id) {
            if segment.isSilent {
                sync.sendSegment(segment, fileURL: nil)
                continue
            }
            let url = store.segmentURL(sessionID: segment.sessionID, index: segment.index)
            if FileManager.default.fileExists(atPath: url.path) {
                sync.sendSegment(segment, fileURL: url)
            }
        }
        for session in manifest.sessions {
            sync.sendSession(session)
        }
        for mark in manifest.marks {
            sync.sendMark(mark)
        }
    }

    private func handleAck(sessionID: UUID, index: Int, sha256: String) {
        let id = "\(sessionID.uuidString)-\(index)"
        guard let segment = manifest.segments.first(where: { $0.id == id }), segment.sha256 == sha256 else { return }
        if !manifest.acknowledgedSegmentIDs.contains(id) {
            manifest.acknowledgedSegmentIDs.append(id)
            try? store.save(manifest)
        }
        if !segment.isSilent {
            let url = store.segmentURL(sessionID: sessionID, index: index)
            try? FileManager.default.removeItem(at: url)
        }
        refreshSyncText()
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    private func tick() {
        guard let startedAt else { return }
        let elapsed = Int(Date().timeIntervalSince(startedAt))
        let hours = elapsed / 3600
        let minutes = (elapsed % 3600) / 60
        let seconds = elapsed % 60
        elapsedText = String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        refreshSyncText()
    }

    private func refreshSyncText() {
        let pending = pendingSeconds()
        pendingText = "待同步 \(formatDuration(pending))"
        todayText = "今天 \(formatDuration(todaySeconds()))"
    }

    private func pendingSeconds() -> Int {
        let acked = Set(manifest.acknowledgedSegmentIDs)
        return Int(manifest.segments.filter { !acked.contains($0.id) }.reduce(0) { $0 + $1.duration })
    }

    private func todaySeconds() -> Int {
        let today = HourBucketing.dayKey(for: Date(), timeZone: .current)
        return Int(manifest.segments.filter { HourBucketing.dayKey(for: $0.startedAt, timeZone: .current) == today }.reduce(0) { $0 + $1.duration })
    }

    private func formatDuration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) 秒" }
        return "\(seconds / 60) 分钟"
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
}

extension WatchController: WatchRecorderDelegate {
    nonisolated func recorderDidSeal(_ segment: AudioSegment, fileURL: URL?) {
        Task { @MainActor in
            manifest.segments.append(segment)
            try? store.save(manifest)
            sync.sendSegment(segment, fileURL: fileURL)
            refreshSyncText()
            if isRecording {
                statusText = segment.isSilent ? "安静片段已跳过存储，时间轴仍保留。" : "录音中。轻点标记，长按结束。"
            }
        }
    }

    nonisolated func recorderDidFail(_ message: String) {
        Task { @MainActor in
            statusText = message
        }
    }
}
