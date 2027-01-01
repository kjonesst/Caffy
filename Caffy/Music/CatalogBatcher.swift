import Foundation

/// Fetches catalog items by id in batches, and narrows down failures.
///
/// On a device, a catalog request for 100 song ids failed with
/// `DecodingError` ("Unexpected end of file": an empty or cut-off response).
/// So a batch that fails to decode is split in half and each half retried,
/// down to single ids. If the batch was too big, the halves succeed. If one
/// id breaks the response, it ends up failing alone and is left out, and
/// every other id is still fetched. Any other error (offline, no access)
/// is thrown straight away, since splitting can't fix it.
///
/// Plain values and a request closure, so it's tested without MusicKit.
nonisolated enum CatalogBatcher {
    /// Fetches `ids` (repeats once each) in batches of `batchSize`, one after
    /// another.
    static func fetch<Item: Sendable>(
        _ ids: [String],
        batchSize: Int,
        request: @Sendable ([String]) async throws -> [String: Item]
    ) async throws -> [String: Item] {
        let unique = MusicKitCatalog.uniqued(ids)
        let size = max(batchSize, 1)
        var result: [String: Item] = [:]
        for start in stride(from: 0, to: unique.count, by: size) {
            try await fetch(Array(unique[start..<min(start + size, unique.count)]), into: &result, request: request)
        }
        return result
    }

    private static func fetch<Item: Sendable>(
        _ batch: [String],
        into result: inout [String: Item],
        request: @Sendable ([String]) async throws -> [String: Item]
    ) async throws {
        do {
            result.merge(try await request(batch)) { _, new in new }
        } catch is DecodingError {
            guard batch.count > 1 else { return }
            let middle = batch.count / 2
            try await fetch(Array(batch[..<middle]), into: &result, request: request)
            try await fetch(Array(batch[middle...]), into: &result, request: request)
        }
    }
}
