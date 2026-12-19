import Foundation

struct VoiceProfile: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var isSelf: Bool
    var embedding: [Float]
    var createdAt: Date
}

enum VoiceMatch {
    static func cosine(_ lhs: [Float], _ rhs: [Float]) -> Float {
        guard !lhs.isEmpty, lhs.count == rhs.count else { return 0 }
        var dot: Float = 0
        var left: Float = 0
        var right: Float = 0
        for index in lhs.indices {
            dot += lhs[index] * rhs[index]
            left += lhs[index] * lhs[index]
            right += rhs[index] * rhs[index]
        }
        let denom = sqrt(left) * sqrt(right)
        guard denom > 0 else { return 0 }
        return dot / denom
    }

    static func bestName(embedding: [Float], profiles: [VoiceProfile], threshold: Float) -> String? {
        let ranked = profiles
            .map { ($0.name, cosine(embedding, $0.embedding)) }
            .sorted { $0.1 > $1.1 }
        guard let best = ranked.first, best.1 >= threshold else { return nil }
        return best.0
    }

    static func embedding(from samples: [Float]) -> [Float] {
        guard !samples.isEmpty else { return Array(repeating: 0, count: 8) }
        let bands = 8
        let chunk = max(1, samples.count / bands)
        return (0..<bands).map { band in
            let start = band * chunk
            let end = min(samples.count, start + chunk)
            guard start < end else { return 0 }
            let slice = samples[start..<end]
            let energy = slice.reduce(Float(0)) { $0 + $1 * $1 } / Float(slice.count)
            return sqrt(energy)
        }
    }
}
