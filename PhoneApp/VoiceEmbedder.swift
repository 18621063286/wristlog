import AVFoundation
import Foundation

enum VoiceEmbedder {
    static func embedding(from url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let frames = AVAudioFrameCount(file.length)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            return VoiceMatch.embedding(from: [])
        }
        try file.read(into: buffer)
        guard let channel = buffer.floatChannelData?[0] else {
            return VoiceMatch.embedding(from: [])
        }
        let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        return VoiceMatch.embedding(from: samples)
    }
}

@MainActor
final class VoiceRecorder: NSObject, AVAudioRecorderDelegate {
    private var recorder: AVAudioRecorder?

    func recordSample() async throws -> URL {
        let granted = await AVAudioApplication.requestRecordPermission()
        guard granted else { throw VoiceRecordError.denied }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default)
        try session.setActive(true)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
        let recorder = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 32_000,
        ])
        self.recorder = recorder
        recorder.record(forDuration: 3)
        try await Task.sleep(nanoseconds: 3_200_000_000)
        recorder.stop()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        return url
    }
}

enum VoiceRecordError: LocalizedError {
    case denied
    var errorDescription: String? { "需要麦克风权限才能录制声纹。" }
}
