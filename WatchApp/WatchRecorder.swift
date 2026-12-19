import AVFoundation
import Foundation

protocol WatchRecorderDelegate: AnyObject {
    func recorderDidSeal(_ segment: AudioSegment, fileURL: URL?)
    func recorderDidFail(_ message: String)
}

final class WatchRecorder {
    weak var delegate: WatchRecorderDelegate?

    private let store: WatchStore
    private let engine = AVAudioEngine()
    private let writerQueue = DispatchQueue(label: "wristlog.watch.writer")
    private var converter: AVAudioConverter?
    private var outputFormat: AVAudioFormat?
    private var currentFile: AVAudioFile?
    private var currentURL: URL?
    private var sessionID: UUID?
    private var nextIndex = 0
    private var segmentStartedAt = Date()
    private var framesInSegment: AVAudioFramePosition = 0
    private var silentFrames: AVAudioFramePosition = 0
    private var markNearby = false
    private var lastMarkAt: Date?
    private var isRunning = false
    var silenceThreshold = RecordingAudio.silenceRMS

    init(store: WatchStore) {
        self.store = store
    }

    func noteMark(at date: Date = Date()) {
        writerQueue.async {
            self.lastMarkAt = date
            self.markNearby = true
        }
    }

    func start(sessionID: UUID, startingIndex: Int) throws {
        self.sessionID = sessionID
        nextIndex = startingIndex
        try store.prepareSessionDirectory(sessionID)

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .default)
        try session.setActive(true)

        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: RecordingAudio.sampleRate,
            channels: AVAudioChannelCount(RecordingAudio.channelCount),
            interleaved: false
        ) else {
            throw RecorderError.format
        }
        self.outputFormat = outputFormat
        converter = AVAudioConverter(from: inputFormat, to: outputFormat)
        try openSegment()

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            self?.writerQueue.async {
                self?.consume(buffer)
            }
        }
        engine.prepare()
        try engine.start()
        isRunning = true
    }

    func stop() {
        writerQueue.sync {
            guard isRunning else { return }
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            sealCurrentSegment()
            isRunning = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func consume(_ buffer: AVAudioPCMBuffer) {
        guard isRunning, let converter, let outputFormat else { return }
        let ratio = outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let converted = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }

        var consumed = false
        var error: NSError?
        let status = converter.convert(to: converted, error: &error) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return buffer
        }
        if status == .error || error != nil {
            delegate?.recorderDidFail(error?.localizedDescription ?? "音频转换失败")
            return
        }
        guard converted.frameLength > 0 else { return }

        let samples = samples(from: converted)
        let rms = SilenceGate.rms(samples: samples)
        let nearby = markIsNearby()
        if nearby { markNearby = true }
        let keep = SilenceGate.shouldStore(rms: rms, threshold: silenceThreshold, markNearby: nearby)

        do {
            if keep {
                try currentFile?.write(from: converted)
            } else {
                try writeSilence(frameCount: converted.frameLength)
                silentFrames += AVAudioFramePosition(converted.frameLength)
            }
            framesInSegment += AVAudioFramePosition(converted.frameLength)
            let duration = Double(framesInSegment) / RecordingAudio.sampleRate
            if duration >= RecordingAudio.segmentDuration {
                sealCurrentSegment()
                try openSegment()
            }
        } catch {
            delegate?.recorderDidFail(error.localizedDescription)
        }
    }

    private func markIsNearby() -> Bool {
        guard let lastMarkAt else { return false }
        return abs(Date().timeIntervalSince(lastMarkAt)) <= RecordingAudio.markKeepWindow
    }

    private func samples(from buffer: AVAudioPCMBuffer) -> [Float] {
        guard let channel = buffer.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }

    private func writeSilence(frameCount: AVAudioFrameCount) throws {
        guard let outputFormat, let silent = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: frameCount) else { return }
        silent.frameLength = frameCount
        if let channel = silent.floatChannelData?[0] {
            channel.update(repeating: 0, count: Int(frameCount))
        }
        try currentFile?.write(from: silent)
    }

    private func openSegment() throws {
        guard let sessionID else { throw RecorderError.noSession }
        let url = store.segmentURL(sessionID: sessionID, index: nextIndex)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: RecordingAudio.sampleRate,
            AVNumberOfChannelsKey: RecordingAudio.channelCount,
            AVEncoderBitRateKey: RecordingAudio.bitRate,
        ]
        currentFile = try AVAudioFile(
            forWriting: url,
            settings: settings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        currentURL = url
        segmentStartedAt = Date()
        framesInSegment = 0
        silentFrames = 0
        markNearby = markIsNearby()
    }

    private func sealCurrentSegment() {
        guard let sessionID, let url = currentURL else { return }
        currentFile = nil
        let duration = Double(framesInSegment) / RecordingAudio.sampleRate
        let silent = SilenceGate.segmentIsSilent(
            silentFrames: Int(silentFrames),
            totalFrames: Int(framesInSegment),
            markNearby: markNearby
        )
        guard duration > 0.2 else {
            try? FileManager.default.removeItem(at: url)
            currentURL = nil
            return
        }
        if silent {
            try? FileManager.default.removeItem(at: url)
            let segment = AudioSegment(
                sessionID: sessionID,
                index: nextIndex,
                startedAt: segmentStartedAt,
                duration: duration,
                sha256: "silent",
                byteSize: 0,
                fileName: "",
                isSilent: true
            )
            nextIndex += 1
            currentURL = nil
            delegate?.recorderDidSeal(segment, fileURL: nil)
            return
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            currentURL = nil
            return
        }
        do {
            let data = try Data(contentsOf: url)
            let segment = AudioSegment(
                sessionID: sessionID,
                index: nextIndex,
                startedAt: segmentStartedAt,
                duration: duration,
                sha256: Checksum.sha256Hex(of: data),
                byteSize: data.count,
                fileName: url.lastPathComponent
            )
            nextIndex += 1
            currentURL = nil
            delegate?.recorderDidSeal(segment, fileURL: url)
        } catch {
            delegate?.recorderDidFail(error.localizedDescription)
        }
    }
}

enum RecorderError: Error {
    case format
    case noSession
}
