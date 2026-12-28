/// Whether Caffy is locked until Apple Music can be used.
///
/// Every era is built from what the user listens to, so without Apple Music,
/// or without an active subscription, Home and Library show skeletons in
/// place of their eras and ask the user to connect (see
/// `AppleMusicRequiredPrompt`).
nonisolated enum MusicGate {
    /// Locked until Apple Music is connected, and while there's no
    /// subscription. A subscription check that hasn't run or couldn't (say,
    /// offline) doesn't lock, so a subscriber never sees the prompt flash.
    /// Sync Library being off doesn't lock either: that user is subscribed,
    /// and the listen button explains it.
    static func isLocked(music: MusicAccess, library: MusicLibraryAccess) -> Bool {
        guard music == .authorized else { return true }
        if case .needsSubscription = library { return true }
        return false
    }
}

extension PermissionsManager {
    /// See `MusicGate`.
    var isMusicLocked: Bool { MusicGate.isLocked(music: music, library: library) }

    /// Whether Caffy has both things an era is made from. Without them there
    /// is nothing to notify anyone about either.
    var canMakeEras: Bool { photos.isGranted && !isMusicLocked }
}
