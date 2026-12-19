import Foundation

enum WatchCleanup {
    static func shouldDelete(acknowledgedAt: Date, now: Date, delayHours: Int) -> Bool {
        if delayHours <= 0 { return true }
        return now.timeIntervalSince(acknowledgedAt) >= Double(delayHours) * 3600
    }
}
