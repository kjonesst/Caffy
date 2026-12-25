import Foundation

/// What a day's photos can show, for titles such as "A beach day in Hobart".
///
/// Ordered: when a day's photos show several, the first one here wins, so the
/// event ("A wedding") beats where it was held ("A beach day").
nonisolated enum PhotoScene: String, CaseIterable, Sendable {
    case wedding, graduation, birthday, concert, fireworks
    case themePark, zoo, aquarium, museum
    case snow, camping, hike, beach

    /// How a title starts, before the place or month.
    var phrase: String {
        switch self {
        case .wedding: "A wedding"
        case .graduation: "A graduation"
        case .birthday: "A birthday"
        case .concert: "A concert"
        case .fireworks: "Fireworks"
        case .themePark: "A theme park day"
        case .zoo: "A zoo day"
        case .aquarium: "An aquarium day"
        case .museum: "A museum day"
        case .snow: "A snow day"
        case .camping: "A day camping"
        case .hike: "A hike"
        case .beach: "A beach day"
        }
    }

    /// Apple Vision's labels for the scene. Remove a scene's labels to stop
    /// using it.
    var visionLabels: Set<String> {
        switch self {
        case .wedding: ["wedding", "wedding_dress", "wedding_cake"]
        case .graduation: ["graduation"]
        case .birthday: ["birthday_cake"]
        case .concert: ["concert"]
        case .fireworks: ["fireworks"]
        case .themePark: ["amusement_park"]
        case .zoo: ["zoo"]
        case .aquarium: ["aquarium"]
        case .museum: ["museum"]
        case .snow: ["snow", "skiing", "snowboarding"]
        case .camping: ["camping"]
        case .hike: ["hiking"]
        case .beach: ["beach"]
        }
    }

    /// The scene of a day, from what each of its photos shows: one that at
    /// least `minShare` of them do. `nil` photos couldn't be read, and don't
    /// count either way.
    static func scene(of photos: [Set<PhotoScene>?], minShare: Double) -> PhotoScene? {
        let read = photos.compactMap { $0 }
        guard !read.isEmpty else { return nil }
        return allCases.first { scene in
            let count = read.count { $0.contains(scene) }
            return count > 0 && Double(count) / Double(read.count) >= minShare
        }
    }
}

/// Says what photos show.
///
/// The app's version uses Apple's image recognition on the device; tests hand
/// back fixed scenes.
nonisolated protocol SceneClassifier: Sendable {
    /// The scenes each photo shows, often none, by photo id. Photos that
    /// can't be read are left out.
    func scenes(ofPhotos ids: [String]) async -> [String: Set<PhotoScene>]
}
