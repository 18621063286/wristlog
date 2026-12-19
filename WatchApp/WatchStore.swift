import Foundation

final class WatchStore {
    private let root: URL
    private let manifestURL: URL

    init(root: URL? = nil) {
        let base = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WristLog", isDirectory: true)
        self.root = base
        self.manifestURL = base.appendingPathComponent("manifest.json")
        try? FileManager.default.createDirectory(at: audioRoot, withIntermediateDirectories: true)
    }

    var audioRoot: URL {
        root.appendingPathComponent("audio", isDirectory: true)
    }

    func load() -> WatchManifest {
        (try? JSONStore.load(WatchManifest.self, from: manifestURL))
            ?? WatchManifest(sessions: [], segments: [], marks: [], acknowledgedSegmentIDs: [], acknowledgedAt: [:])
    }

    func save(_ manifest: WatchManifest) throws {
        try JSONStore.save(manifest, to: manifestURL)
    }

    func segmentURL(sessionID: UUID, index: Int) -> URL {
        audioRoot
            .appendingPathComponent(sessionID.uuidString, isDirectory: true)
            .appendingPathComponent(String(format: "%05d.m4a", index))
    }

    func prepareSessionDirectory(_ sessionID: UUID) throws {
        try FileManager.default.createDirectory(
            at: audioRoot.appendingPathComponent(sessionID.uuidString, isDirectory: true),
            withIntermediateDirectories: true
        )
    }
}
