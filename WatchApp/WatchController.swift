import AVFoundation
import Combine
import Foundation

@MainActor
final class WatchController: ObservableObject {
    @Published var isRecording = false
    @Published var elapsedText = "00:00:00"
    @Published var statusText = "点开始后，放下手腕也会继续录。"

    private let store = WatchStore()
    private let recorder: WatchRecorder
    private let sync = WatchSync()
    private var manifest: WatchManifest
    private var currentSession: RecordingSession?
    private var startedAt: Date?
    private var timer: Timer?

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
        observeInterruptions()
        recoverInterruptedSession()
        republishPending()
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
            statusText = "录音中。点一下标记，长按结束。"
            startTimer()
        } catch {
            statusText = "无法开始录音：\(error.localizedDescription)"
        }
    }

    func addMark() {
        guard let session = currentSession else { return }
        let mark = RecordingMark(id: UUID(), sessionID: session.id, createdAt: Date())
        manifest.marks.append(mark)
        try? store.save(manifest)
        sync.sendMark(mark)
        statusText = "已标记 \(Self.clock.string(from: mark.createdAt))"
    }

    func stop() {
        recorder.stop()
        finishSession(status: .stopped)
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
            statusText = "录音被系统打断，已保存现有片段。"
        case .ended:
            Task { await resumeAfterInterruption() }
        @unknown default:
            recorder.stop()
            finishSession(status: .interrupted)
        }
    }

    private func resumeAfterInterruption() async {
        guard let session = currentSession else { return }
        let nextIndex = (manifest.segments.filter { $0.sessionID == session.id }.map(\.index).max() ?? -1) + 1
        do {
            try recorder.start(sessionID: session.id, startingIndex: nextIndex)
            isRecording = true
            statusText = "打断结束，已继续录音。"
        } catch {
            finishSession(status: .interrupted)
            statusText = "打断后没能自动继续，请重新打开腕记再开始。"
        }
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
        let url = store.segmentURL(sessionID: sessionID, index: index)
        try? FileManager.default.removeItem(at: url)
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
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
}

extension WatchController: WatchRecorderDelegate {
    nonisolated func recorderDidSeal(_ segment: AudioSegment, fileURL: URL) {
        Task { @MainActor in
            manifest.segments.append(segment)
            try? store.save(manifest)
            sync.sendSegment(segment, fileURL: fileURL)
            let pending = manifest.segments.count - manifest.acknowledgedSegmentIDs.count
            statusText = "已保存 \(manifest.segments.count) 段，待同步 \(max(pending, 0)) 段。"
        }
    }

    nonisolated func recorderDidFail(_ message: String) {
        Task { @MainActor in
            statusText = message
        }
    }
}
