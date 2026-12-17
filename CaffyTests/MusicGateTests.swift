import Testing
@testable import Caffy

/// Tests for `MusicGate`: Caffy is locked without Apple Music or without a
/// subscription, and never by a check that couldn't run.
struct MusicGateTests {
    private static let everyLibraryAccess: [MusicLibraryAccess] = [
        .unknown, .canAddToLibrary, .needsSubscription(canSubscribe: true),
        .needsSubscription(canSubscribe: false), .syncLibraryOff
    ]

    @Test(arguments: [MusicAccess.notDetermined, .denied, .restricted])
    func withoutAppleMusicItsLocked(music: MusicAccess) {
        for library in Self.everyLibraryAccess {
            #expect(MusicGate.isLocked(music: music, library: library))
        }
    }

    @Test func withoutASubscriptionItsLocked() {
        #expect(MusicGate.isLocked(music: .authorized, library: .needsSubscription(canSubscribe: true)))
        #expect(MusicGate.isLocked(music: .authorized, library: .needsSubscription(canSubscribe: false)))
    }

    @Test func subscribersAreNeverLocked() {
        #expect(!MusicGate.isLocked(music: .authorized, library: .canAddToLibrary))
        // Subscribed, with Sync Library off: the listen button explains that.
        #expect(!MusicGate.isLocked(music: .authorized, library: .syncLibraryOff))
    }

    @Test func aCheckThatCouldntRunDoesntLock() {
        // Not checked yet, or offline: a subscriber mustn't see the prompt flash.
        #expect(!MusicGate.isLocked(music: .authorized, library: .unknown))
    }

    @Test func thePermissionsManagerLocksOnceItKnows() async {
        let permissions = PermissionsManager(client: PreviewPermissionsClient.noSubscription)
        #expect(!permissions.isMusicLocked)
        await permissions.refresh()
        #expect(permissions.isMusicLocked)
    }
}
