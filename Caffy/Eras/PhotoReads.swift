import Foundation

/// Reads photos a few at a time.
nonisolated enum PhotoReads {
    /// What `read` gives for each of `ids`, by id, with at most `limit`
    /// running at once. Photos it gives `nil` for are left out.
    static func read<Result: Sendable>(
        _ ids: [String],
        atMost limit: Int,
        _ read: @escaping @Sendable (String) async -> Result?
    ) async -> [String: Result] {
        await withTaskGroup(of: (String, Result?).self) { group in
            var next = 0
            func startNext() {
                let id = ids[next]
                next += 1
                group.addTask { (id, await read(id)) }
            }
            for _ in 0..<min(max(limit, 1), ids.count) { startNext() }
            var found: [String: Result] = [:]
            while let (id, result) = await group.next() {
                found[id] = result
                if next < ids.count { startNext() }
            }
            return found
        }
    }
}
