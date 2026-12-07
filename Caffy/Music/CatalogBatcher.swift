import Foundation

/// Fetches catalog items by id in batches, and narrows down failures.
///
/// On a device, a catalog request for 100 song ids failed with
/// `DecodingError` ("Unexpected end of file": an empty or cut-off response).
/// So a batch that fails to decode is split in half and each half retried,
/// down to single ids. If the batch was too big, the halves succeed. If one
/// id breaks the response, it ends up failing alone and is reported, and
/// every other id is still fetched. Any other error (offline, no access)
/// is thrown straight away, since splitting can't fix it.
///
/// Plain values and a request closure, so it's tested without MusicKit.
nonisolated enum CatalogBatcher {
    struct Fetch<Item: Sendable>: Sendable {
        var items: [String: Item] = [:]
        /// How many ids each request that failed to decode asked for.
        var failedRequestSizes: [Int] = []
        /// Ids whose response failed to decode even when asked for alone.
        var undecodableIDs: [String] = []
        /// The first decoding error, to report.
        var firstError: String?
        /// How many requests were made in all.
        var requests = 0
    }

    /// Fetches `ids` (repeats once each) in batches of `batchSize`, with up
    /// to `maxConcurrent` batches in flight at once. Results are combined in
    /// batch order, so they don't depend on which request finishes first.
    static func fetch<Item: Sendable>(
        _ ids: [String],
        batchSize: Int,
        maxConcurrent: Int = 1,
        request: @escaping @Sendable ([String]) async throws -> [String: Item]
    ) async throws -> Fetch<Item> {
        let unique = MusicKitCatalog.uniqued(ids)
        let size = max(batchSize, 1)
        let batches = stride(from: 0, to: unique.count, by: size).map { Array(unique[$0..<min($0 + size, unique.count)]) }

        var parts = [Fetch<Item>?](repeating: nil, count: batches.count)
        try await withThrowingTaskGroup(of: (Int, Fetch<Item>).self) { group in
            var next = 0
            func startNext() {
                let index = next
                next += 1
                group.addTask {
                    var part = Fetch<Item>()
                    try await fetch(batches[index], into: &part, request: request)
                    return (index, part)
                }
            }
            for _ in 0..<min(max(maxConcurrent, 1), batches.count) { startNext() }
            // Any error other than a bad response ends the whole fetch, as
            // before; leaving the group cancels the batches still running.
            while let (index, part) = try await group.next() {
                parts[index] = part
                if next < batches.count { startNext() }
            }
        }

        var result = Fetch<Item>()
        for part in parts.compactMap({ $0 }) {
            result.items.merge(part.items) { _, new in new }
            result.failedRequestSizes += part.failedRequestSizes
            result.undecodableIDs += part.undecodableIDs
            result.firstError = result.firstError ?? part.firstError
            result.requests += part.requests
        }
        return result
    }

    private static func fetch<Item: Sendable>(
        _ batch: [String],
        into result: inout Fetch<Item>,
        request: @Sendable ([String]) async throws -> [String: Item]
    ) async throws {
        result.requests += 1
        do {
            result.items.merge(try await request(batch)) { _, new in new }
        } catch let error as DecodingError {
            result.failedRequestSizes.append(batch.count)
            if result.firstError == nil { result.firstError = String(describing: error) }
            guard batch.count > 1 else {
                result.undecodableIDs.append(contentsOf: batch)
                return
            }
            let middle = batch.count / 2
            try await fetch(Array(batch[..<middle]), into: &result, request: request)
            try await fetch(Array(batch[middle...]), into: &result, request: request)
        }
    }

    /// `[100, 50, 50]` as "100 ×1, 50 ×2", largest first.
    static func summarise(_ sizes: [Int]) -> String {
        Dictionary(grouping: sizes, by: { $0 })
            .sorted { $0.key > $1.key }
            .map { "\($0.key) ×\($0.value.count)" }
            .joined(separator: ", ")
    }
}
