import AVFoundation
import CoreMedia
import Foundation
import Speech

enum TranscribeError: LocalizedError {
    case unavailable
    case unsupportedLocale
    case assetsUnavailable
    case empty

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "这台设备现在不能做本地转写。"
        case .unsupportedLocale:
            return "当前语言还没有可用的本地转写模型。"
        case .assetsUnavailable:
            return "本地转写模型还没准备好。请保持联网，打开腕记后再试一次。"
        case .empty:
            return "这段音频没有识别出文字。"
        }
    }
}

enum LocalTranscriber {
    static func transcribe(fileURL: URL, locale: Locale) async throws -> (text: String, engine: String) {
        if SpeechTranscriber.isAvailable,
           let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            do {
                let text = try await transcribeWithSpeechTranscriber(fileURL: fileURL, locale: supported)
                return (text, "SpeechTranscriber")
            } catch TranscribeError.assetsUnavailable {
                // Fall through when this device cannot run the long-form model.
            }
        }
        if let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            do {
                let text = try await transcribeWithDictation(fileURL: fileURL, locale: supported)
                return (text, "DictationTranscriber")
            } catch TranscribeError.assetsUnavailable {
                // Simulator and some devices report the locale as installed but cannot run it.
            }
        }
        let text = try await transcribeWithSpeechRecognizer(fileURL: fileURL, locale: locale)
        return (text, "SFSpeechRecognizer")
    }

    private static func transcribeWithSpeechRecognizer(fileURL: URL, locale: Locale) async throws -> String {
        let authorized = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard authorized else { throw TranscribeError.unavailable }
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw TranscribeError.unavailable
        }
        let request = SFSpeechURLRecognitionRequest(url: fileURL)
        request.shouldReportPartialResults = false
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        let box = RecognitionResumeBox()
        return try await withCheckedThrowingContinuation { continuation in
            let task = recognizer.recognitionTask(with: request) { result, error in
                if let error {
                    box.resume(continuation, throwing: error)
                    return
                }
                guard let result, result.isFinal else { return }
                let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty {
                    box.resume(continuation, throwing: TranscribeError.empty)
                } else {
                    box.resume(continuation, returning: text)
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 45) {
                task.cancel()
                box.resume(continuation, throwing: TranscribeError.unavailable)
            }
        }
    }

    private static func transcribeWithSpeechTranscriber(fileURL: URL, locale: Locale) async throws -> String {
        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        try await installAssets(for: [transcriber])
        async let collected = collect(transcriber.results)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyze(fileURL: fileURL, analyzer: analyzer, modules: [transcriber])
        let text = try await collected
        guard !text.isEmpty else { throw TranscribeError.empty }
        return text
    }

    private static func transcribeWithDictation(fileURL: URL, locale: Locale) async throws -> String {
        let transcriber = DictationTranscriber(locale: locale, preset: .longDictation)
        try await installAssets(for: [transcriber])
        async let collected = collectDictation(transcriber.results)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyze(fileURL: fileURL, analyzer: analyzer, modules: [transcriber])
        let text = try await collected
        guard !text.isEmpty else { throw TranscribeError.empty }
        return text
    }

    private static func installAssets(for modules: [any SpeechModule]) async throws {
        if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            try await request.downloadAndInstall()
        }
        let status = await AssetInventory.status(forModules: modules)
        guard status == .installed else {
            throw TranscribeError.assetsUnavailable
        }
    }

    private static func analyze(fileURL: URL, analyzer: SpeechAnalyzer, modules: [any SpeechModule]) async throws {
        guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules) else {
            throw TranscribeError.assetsUnavailable
        }
        let (sequence, builder) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let feeder = Task {
            try feed(fileURL: fileURL, format: analyzerFormat, builder: builder)
            builder.finish()
        }
        do {
            if let last = try await analyzer.analyzeSequence(sequence) {
                try await analyzer.finalizeAndFinish(through: last)
            } else {
                await analyzer.cancelAndFinishNow()
            }
            try await feeder.value
        } catch {
            feeder.cancel()
            builder.finish()
            throw error
        }
    }

    private static func feed(
        fileURL: URL,
        format: AVAudioFormat,
        builder: AsyncStream<AnalyzerInput>.Continuation
    ) throws {
        let input = try AVAudioFile(forReading: fileURL)
        guard let converter = AVAudioConverter(from: input.processingFormat, to: format) else {
            throw TranscribeError.unavailable
        }
        let inputBuffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 4096)!
        var sampleTime: AVAudioFramePosition = 0
        while input.framePosition < input.length {
            try input.read(into: inputBuffer)
            if inputBuffer.frameLength == 0 { break }
            let ratio = format.sampleRate / max(input.processingFormat.sampleRate, 1)
            let capacity = AVAudioFrameCount(Double(inputBuffer.frameLength) * ratio) + 64
            guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: max(capacity, 1)) else { continue }
            var consumed = false
            var error: NSError?
            let status = converter.convert(to: converted, error: &error) { _, outStatus in
                if consumed {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                consumed = true
                outStatus.pointee = .haveData
                return inputBuffer
            }
            if let error { throw error }
            if status == .error { throw TranscribeError.unavailable }
            guard converted.frameLength > 0 else { continue }
            let start = CMTime(value: sampleTime, timescale: CMTimeScale(format.sampleRate))
            builder.yield(AnalyzerInput(buffer: converted, bufferStartTime: start))
            sampleTime += AVAudioFramePosition(converted.frameLength)
        }
    }

    private static func collect(_ results: some AsyncSequence<SpeechTranscriber.Result, Error>) async throws -> String {
        var text = ""
        for try await result in results where result.isFinal {
            text += String(result.text.characters)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func collectDictation(_ results: some AsyncSequence<DictationTranscriber.Result, Error>) async throws -> String {
        var text = ""
        for try await result in results where result.isFinal {
            text += String(result.text.characters)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private final class RecognitionResumeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false

    func resume(_ continuation: CheckedContinuation<String, Error>, returning text: String) {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        continuation.resume(returning: text)
    }

    func resume(_ continuation: CheckedContinuation<String, Error>, throwing error: Error) {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        continuation.resume(throwing: error)
    }
}
