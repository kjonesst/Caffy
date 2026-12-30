import Foundation
import SwiftData
import Testing
@testable import Caffy

/// TEMPORARY: deleted once measured.
@MainActor
struct TempHomeTimingTests {
    @Test func timeHomeData() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            let context = ModelContext(try CaffyStore.makeContainer(folder: folder))
            for e in 0..<60 {
                let start = Date(timeIntervalSince1970: 1_600_000_000 + Double(e) * 2_600_000)
                let era = Era(title: "Era \(e)", whenLabel: "x", summary: "", startDate: start, palette: .olive)
                era.eraID = "era-\(e)"
                context.insert(era)
                for m in 0..<50 {
                    let songs = (0..<8).map { s -> Song in
                        let n = (e * 37 + m * 5 + s * 11) % 900
                        return Song(id: "\(n)", title: "Song \(n)", artist: "Artist \(n % 90)", artworkURL: URL(string: "https://art.example/\(n).jpg"), genre: "Pop")
                    }
                    let moment = Moment(date: start.addingTimeInterval(Double(m) * 40_000), songs: songs, photoAssetIdentifier: "p\(e)-\(m)")
                    moment.momentID = "m\(e)-\(m)"
                    moment.songScores = songs.map { Double($0.title.count) }
                    moment.songObserved = songs.map { _ in true }
                    context.insert(moment)
                    moment.era = era
                }
                let all = era.songs
                era.saveCounts(of: all)
            }
            try context.save()
        }
        for run in 1...3 {
            let context = ModelContext(try CaffyStore.makeContainer(folder: folder))
            let clock = ContinuousClock()
            var eras: [Era] = []
            let fetch = try clock.measure { eras = try context.fetch(FetchDescriptor<Era>(sortBy: [SortDescriptor(\.startDate, order: .reverse)])) }
            var sorting = Duration.zero, songs = Duration.zero, photos = 0, listed = 0
            for era in eras {
                var moments: [Moment] = []
                sorting += clock.measure { moments = era.momentsNewestFirst; photos += moments.prefix(5).filter { $0.photoAssetIdentifier != nil }.count }
                songs += clock.measure {
                    listed += era.cardList(in: moments).songs.count
                }
            }
            print("TIMING run \(run): fetch \(fetch), moments+sort \(sorting), songs \(songs), photos \(photos), listed \(listed)")
        }
    }
}
