import Foundation

enum SilenceGate {
    static func rms(samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let sum = samples.reduce(Float(0)) { $0 + $1 * $1 }
        return sqrt(sum / Float(samples.count))
    }

    static func shouldStore(
        rms: Float,
        threshold: Float = RecordingAudio.silenceRMS,
        markNearby: Bool
    ) -> Bool {
        markNearby || rms >= threshold
    }

    static func segmentIsSilent(silentFrames: Int, totalFrames: Int, markNearby: Bool) -> Bool {
        guard totalFrames > 0, !markNearby else { return false }
        return Double(silentFrames) / Double(totalFrames) >= 0.95
    }
}
