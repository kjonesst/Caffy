import Foundation

/// Remembers what photos show between launches, so each photo is only
/// recognised once.
///
/// A small JSON file in the caches folder: iOS never backs that up, so what
/// the user's photos show stays on the iPhone. It can be thrown away at any
/// time and is rebuilt by looking at the photos again. An actor, because
/// photos are recognised a few at a time.
actor PhotoSceneCache {
    /// One photo's scenes, as it looked when last modified at `modified`.
    private struct Entry: Codable {
        let modified: Date?
        let scenes: [String]
    }

    private struct Contents: Codable {
        /// What the scenes were recognised with (see `init`).
        let rules: String
        var photos: [String: Entry] = [:]
    }

    /// Where the cache is saved, or `nil` to keep it in memory only.
    private let fileURL: URL?
    private let rules: String
    /// Which of some photos are still in the library.
    private let existing: @Sendable ([String]) -> Set<String>
    /// Loaded from the file on first use.
    private var contents: Contents?
    private var unsaved = 0
    /// Saved this often during a long run, so closing the app loses little.
    private static let saveEvery = 50

    /// - Parameters:
    ///   - rules: how scenes are recognised. Results saved under other rules
    ///     are thrown away, so a change to them reaches every photo.
    ///   - existing: which of some photos are still in the library. What a
    ///     deleted photo showed is forgotten at the next launch.
    init(fileURL: URL?, rules: String, existing: @escaping @Sendable ([String]) -> Set<String> = { Set($0) }) {
        self.fileURL = fileURL
        self.rules = rules
        self.existing = existing
    }

    /// The app's cache file.
    nonisolated static var standardFileURL: URL {
        URL.cachesDirectory.appending(path: "PhotoScenes.json")
    }

    /// What photo `id` shows, if it hasn't been edited since it was recognised.
    func scenes(for id: String, modified: Date?) -> Set<PhotoScene>? {
        guard let entry = loaded().photos[id], entry.modified == modified else { return nil }
        return Set(entry.scenes.compactMap(PhotoScene.init))
    }

    func store(_ scenes: Set<PhotoScene>, for id: String, modified: Date?) {
        var all = loaded()
        all.photos[id] = Entry(modified: modified, scenes: scenes.map(\.rawValue).sorted())
        contents = all
        unsaved += 1
        if unsaved >= Self.saveEvery { save() }
    }

    /// Writes what's new to the file. Saving can fail (disk full); the cache
    /// then just lives in memory.
    func save() {
        guard unsaved > 0, let fileURL, let contents else { return }
        unsaved = 0
        guard let data = try? JSONEncoder().encode(contents) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        // What the user's photos show: locked away while the iPhone is
        // locked, unless Caffy has it open.
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    private func loaded() -> Contents {
        if let contents { return contents }
        var loaded = fileURL
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Contents.self, from: $0) }
            ?? Contents(rules: rules)
        if loaded.rules != rules { loaded = Contents(rules: rules) }
        let kept = existing(Array(loaded.photos.keys))
        let gone = loaded.photos.keys.filter { !kept.contains($0) }
        for id in gone { loaded.photos[id] = nil }
        contents = loaded
        if !gone.isEmpty {
            unsaved += gone.count
            save()
        }
        return loaded
    }
}
