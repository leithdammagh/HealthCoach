import AppIntents
import Foundation

/// Small file the app writes and the widget reads, in the shared App Group folder when one is available.
enum SharedState {
    static let groups = ["group.com.leith.songs"]

    static var fileURL: URL? {
        var names = groups
        if let extra = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] { names.append(contentsOf: extra) }
        for name in names {
            if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name) {
                return dir.appendingPathComponent("now-playing.json")
            }
        }
        return nil
    }

    /// False when the shared folder isn't available on this install.
    static func write(title: String, artist: String, playing: Bool) -> Bool {
        guard let url = fileURL else { return false }
        let payload: [String: Any] = ["title": title, "artist": artist, "playing": playing]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    static func read() -> (title: String, artist: String, playing: Bool)? {
        guard let url = fileURL, let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (obj["title"] as? String ?? "", obj["artist"] as? String ?? "", obj["playing"] as? Bool ?? false)
    }
}

// The widget's buttons. They are compiled into both the app and the widget; iOS runs them inside the app.

struct TogglePlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or pause"
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        let player = Player.shared
        player.restoreState()
        if player.current == nil {
            player.shufflePlay(Library.shared.songs)
        } else {
            player.toggle()
        }
        #endif
        return .result()
    }
}

struct NextTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next song"
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        Player.shared.restoreState()
        Player.shared.next()
        #endif
        return .result()
    }
}

struct PreviousTrackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Previous song"
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        Player.shared.restoreState()
        Player.shared.previous()
        #endif
        return .result()
    }
}

#if !WIDGET

struct PlayDailyMixIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play daily mix"
    static let description = IntentDescription("Plays today's mix from your songs.")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        Player.shared.shuffle = false
        Player.shared.play(Library.shared.dailyMix())
        return .result()
    }
}

struct ShuffleAllIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Shuffle all songs"
    static let description = IntentDescription("Shuffles everything in Leith Songs.")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        Player.shared.shufflePlay(Library.shared.songs)
        return .result()
    }
}

struct PlayFavoritesIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play favorites"
    static let description = IntentDescription("Shuffles the songs you hearted.")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        Player.shared.shufflePlay(Library.shared.songs.filter { $0.favorite })
        return .result()
    }
}

struct ResumeMusicIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Resume music"
    static let description = IntentDescription("Carries on from where you stopped.")
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        Player.shared.restoreState()
        if Player.shared.current == nil {
            Player.shared.shufflePlay(Library.shared.songs)
        } else {
            Player.shared.play()
        }
        return .result()
    }
}

struct PlayPlaylistIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play a playlist"
    static let description = IntentDescription("Plays one of your playlists by name.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Playlist name")
    var name: String

    @MainActor
    func perform() async throws -> some IntentResult {
        let wanted = name.lowercased().trimmingCharacters(in: .whitespaces)
        let lib = Library.shared
        let match = lib.playlists.first { $0.name.lowercased() == wanted }
            ?? lib.playlists.first { $0.name.lowercased().contains(wanted) }
        if let match {
            Player.shared.shuffle = false
            Player.shared.play(lib.songs(in: match))
        }
        return .result()
    }
}

struct LeithSongsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayDailyMixIntent(),
            phrases: ["Play my daily mix in \(.applicationName)", "Play \(.applicationName) daily mix"],
            shortTitle: "Daily mix",
            systemImageName: "sparkles"
        )
        AppShortcut(
            intent: ShuffleAllIntent(),
            phrases: ["Shuffle \(.applicationName)", "Shuffle my songs in \(.applicationName)"],
            shortTitle: "Shuffle all",
            systemImageName: "shuffle"
        )
        AppShortcut(
            intent: PlayFavoritesIntent(),
            phrases: ["Play my favorites in \(.applicationName)"],
            shortTitle: "Favorites",
            systemImageName: "heart.fill"
        )
        AppShortcut(
            intent: ResumeMusicIntent(),
            phrases: ["Resume \(.applicationName)", "Continue my music in \(.applicationName)"],
            shortTitle: "Resume",
            systemImageName: "play.fill"
        )
    }
}
#endif
