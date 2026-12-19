import Foundation

struct ReceivedSegment: Equatable, Sendable {
    var sessionID: UUID
    var index: Int
    var sha256: String
}

enum SyncDecision: Equatable, Sendable {
    case store
    case duplicate
    case checksumMismatch
}

enum SyncLedger {
    static func decide(incoming: ReceivedSegment, existing: AudioSegment?) -> SyncDecision {
        guard let existing else { return .store }
        if existing.sha256 == incoming.sha256 {
            return .duplicate
        }
        return .checksumMismatch
    }

    static func missingIndices(expectedCount: Int, received: Set<Int>) -> [Int] {
        guard expectedCount > 0 else { return [] }
        return (0..<expectedCount).filter { !received.contains($0) }
    }

    static func isComplete(expectedCount: Int, received: Set<Int>) -> Bool {
        expectedCount > 0 && missingIndices(expectedCount: expectedCount, received: received).isEmpty
    }
}
