import Foundation
import AVFoundation
import UIKit
import SwiftUI

// MARK: - Models

struct Song: Identifiable, Codable, Hashable {
    var id: UUID
    var fileName: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var dateAdded: Date
    var playCount: Int
    var skipCount: Int
    var lastPlayed: Date?
    var favorite: Bool
    var energy: Double?
    var moodScores: [String: Double]
    var hourPlays: [Int]
    /// Average level of the whole track in dBFS, used to even out volume between songs.
    var loudness: Double?
}

struct PlayEvent: Codable, Hashable {
    var songID: UUID
    var date: Date
    var seconds: Double
}

struct Playlist: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var songIDs: [UUID]
}

struct SavedLibrary: Codable {
    var songs: [Song]
    var playlists: [Playlist]
    var history: [PlayEvent]?
    var aliases: [String: String]?
    var notSame: [String]?
}

enum SmartList: String, CaseIterable, Identifiable {
    case topMonth, recentlyAdded, neverPlayed, favorites, forgotten, lateNight, oftenSkipped
    var id: String { rawValue }
    var title: String {
        switch self {
        case .topMonth: return "Top 25 this month"
        case .recentlyAdded: return "Recently added"
        case .neverPlayed: return "Never played"
        case .favorites: return "Favorites"
        case .forgotten: return "Favorites you forgot"
        case .lateNight: return "Late night drives"
        case .oftenSkipped: return "Often skipped"
        }
    }
    var subtitle: String {
        switch self {
        case .topMonth: return "What you played most in the last 30 days"
        case .recentlyAdded: return "Added in the last 30 days"
        case .neverPlayed: return "Downloaded but not heard yet"
        case .favorites: return "Everything you hearted"
        case .forgotten: return "Hearted, not played for a month"
        case .lateNight: return "What you play after 10 pm"
        case .oftenSkipped: return "Left out of shuffles. Delete or give them another go"
        }
    }
    var icon: String {
        switch self {
        case .topMonth: return "chart.bar.fill"
        case .recentlyAdded: return "clock.fill"
        case .neverPlayed: return "circle.dashed"
        case .favorites: return "heart.fill"
        case .forgotten: return "heart.text.square.fill"
        case .lateNight: return "moon.fill"
        case .oftenSkipped: return "forward.end.fill"
        }
    }
}

struct Recap {
    var minutes: Int
    var plays: Int
    var previousMinutes: Int
    var topSongs: [(song: Song, count: Int)]
    var topArtists: [(name: String, count: Int)]
    var bestDay: String?
    var newSongs: Int
}

struct SeededRNG: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

enum Mood: String, CaseIterable, Identifiable {
    case chill, focus, feelGood, hype, lateNight
    var id: String { rawValue }
    var title: String {
        switch self {
        case .chill: return "Chill"
        case .focus: return "Focus"
        case .feelGood: return "Feel good"
        case .hype: return "Hype"
        case .lateNight: return "Late night"
        }
    }
    var icon: String {
        switch self {
        case .chill: return "leaf.fill"
        case .focus: return "brain.head.profile"
        case .feelGood: return "sun.max.fill"
        case .hype: return "flame.fill"
        case .lateNight: return "moon.stars.fill"
        }
    }
    /// Where this mood sits between the calmest (0) and the most energetic (1) songs you own.
    var target: Double {
        switch self {
        case .chill: return 0.2
        case .focus: return 0.35
        case .feelGood: return 0.65
        case .hype: return 0.95
        case .lateNight: return 0.08
        }
    }
}

// MARK: - Artwork cache

enum ArtCache {
    private static let cache = NSCache<NSString, UIImage>()
    private static var missing = Set<UUID>()

    static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("Art", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func url(_ id: UUID) -> URL { dir.appendingPathComponent(id.uuidString + ".jpg") }

    static func image(_ id: UUID) -> UIImage? {
        let key = id.uuidString as NSString
        if let img = cache.object(forKey: key) { return img }
        if missing.contains(id) { return nil }
        if let img = UIImage(contentsOfFile: url(id).path) {
            cache.setObject(img, forKey: key)
            return img
        }
        missing.insert(id)
        return nil
    }

    static func store(_ data: Data, for id: UUID) {
        guard let img = UIImage(data: data) else { return }
        let side: CGFloat = 600
        let scale = min(1, side / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            img.draw(in: CGRect(origin: .zero, size: size))
        }
        if let jpg = small.jpegData(compressionQuality: 0.85) {
            try? jpg.write(to: url(id))
        }
    }

    static func invalidate(_ id: UUID) {
        cache.removeObject(forKey: id.uuidString as NSString)
        missing.remove(id)
    }

    static func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: url(id))
        cache.removeObject(forKey: id.uuidString as NSString)
    }
}

// MARK: - Library

final class Library: ObservableObject {
    static let shared = Library()

    @Published var songs: [Song] = []
    @Published var playlists: [Playlist] = []
    @Published var busy = false
    @Published var lastImportMessage: String?
    @Published var artVersion = 0
    var history: [PlayEvent] = []
    /// Artist spellings you merged: simplified name -> the name to show. Applied to new imports too.
    var aliases: [String: String] = [:]
    /// Pairs of artists you said are different, so they aren't suggested again.
    var notSame = Set<String>()

    var pendingDates: [String: Date] = [:]
    private var scanning = false
    private var analyzing = false

    static let audioExts: Set<String> = ["mp3", "m4a", "aac", "wav", "flac", "aiff", "aif", "caf", "mp4", "m4b", "alac"]

    static var musicDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var saveURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("onda.json")
    }

    static func url(for song: Song) -> URL { musicDir.appendingPathComponent(song.fileName) }

    private init() {
        if let data = try? Data(contentsOf: Library.saveURL),
           let saved = try? JSONDecoder().decode(SavedLibrary.self, from: data) {
            songs = saved.songs
            playlists = saved.playlists
            history = saved.history ?? []
            aliases = saved.aliases ?? [:]
            notSame = Set(saved.notSame ?? [])
        }
    }

    func save() {
        let snapshot = SavedLibrary(songs: songs, playlists: playlists, history: history, aliases: aliases, notSame: Array(notSame))
        DispatchQueue.global(qos: .utility).async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: Library.saveURL, options: .atomic)
            }
        }
    }

    // MARK: Lookups

    func song(_ id: UUID) -> Song? { songs.first { $0.id == id } }

    var artists: [(name: String, songs: [Song])] {
        Dictionary(grouping: songs, by: { $0.artist })
            .map { (name: $0.key, songs: $0.value.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func songs(in playlist: Playlist) -> [Song] {
        playlist.songIDs.compactMap { song($0) }
    }

    // MARK: Editing

    private func mutate(_ id: UUID, _ change: (inout Song) -> Void) {
        guard let i = songs.firstIndex(where: { $0.id == id }) else { return }
        change(&songs[i])
        save()
    }

    func toggleFavorite(_ id: UUID) { mutate(id) { $0.favorite.toggle() } }

    func updateInfo(_ id: UUID, title: String, artist: String, album: String) {
        mutate(id) {
            $0.title = title.isEmpty ? $0.title : title
            $0.artist = artist.isEmpty ? "Unknown artist" : artist
            $0.album = album
        }
        normalizeArtists()
    }

    func delete(_ song: Song) {
        Player.shared.remove(song)
        try? FileManager.default.removeItem(at: Library.url(for: song))
        ArtCache.remove(song.id)
        songs.removeAll { $0.id == song.id }
        for i in playlists.indices { playlists[i].songIDs.removeAll { $0 == song.id } }
        save()
    }

    // MARK: Listening history

    func registerPlay(_ id: UUID, mood: Mood?) {
        let hour = Calendar.current.component(.hour, from: Date())
        if let s = song(id) {
            history.append(PlayEvent(songID: id, date: Date(), seconds: s.duration))
            if history.count > 6000 { history.removeFirst(history.count - 6000) }
        }
        mutate(id) {
            $0.playCount += 1
            $0.lastPlayed = Date()
            if $0.hourPlays.count == 24 { $0.hourPlays[hour] += 1 }
            if let mood { $0.moodScores[mood.rawValue, default: 0] += 1 }
        }
    }

    func registerSkip(_ id: UUID, mood: Mood?) {
        mutate(id) {
            $0.skipCount += 1
            if let mood { $0.moodScores[mood.rawValue, default: 0] -= 1 }
        }
    }

    // MARK: Playlists

    func createPlaylist(_ name: String) -> UUID {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = Playlist(id: UUID(), name: clean.isEmpty ? "New playlist" : clean, songIDs: [])
        playlists.append(p)
        save()
        return p.id
    }

    func deletePlaylist(_ id: UUID) {
        playlists.removeAll { $0.id == id }
        save()
    }

    func add(_ songIDs: [UUID], to playlistID: UUID) {
        guard let i = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        for id in songIDs where !playlists[i].songIDs.contains(id) { playlists[i].songIDs.append(id) }
        save()
    }

    func removeFromPlaylist(_ playlistID: UUID, at offsets: IndexSet) {
        guard let i = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        for o in offsets.sorted(by: >) where o < playlists[i].songIDs.count { playlists[i].songIDs.remove(at: o) }
        save()
    }

    func movePlaylistSongs(_ playlistID: UUID, from: IndexSet, to: Int) {
        guard let i = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        var ids = playlists[i].songIDs
        let moving = from.sorted().map { ids[$0] }
        var dest = to
        for o in from.sorted(by: >) {
            ids.remove(at: o)
            if o < to { dest -= 1 }
        }
        ids.insert(contentsOf: moving, at: max(0, min(dest, ids.count)))
        playlists[i].songIDs = ids
        save()
    }

    // MARK: Picks

    /// Position of each song between the calmest (0) and most energetic (1) in the library.
    private func energyRanks() -> [UUID: Double] {
        let known = songs.filter { $0.energy != nil }.sorted { ($0.energy ?? 0) < ($1.energy ?? 0) }
        guard known.count > 1 else { return [:] }
        var out: [UUID: Double] = [:]
        for (i, s) in known.enumerated() { out[s.id] = Double(i) / Double(known.count - 1) }
        return out
    }

    func picks(for mood: Mood, count: Int = 25) -> [Song] {
        let ranks = energyRanks()
        let scored: [(Song, Double)] = songs.map { s in
            let fit = ranks[s.id].map { 1 - abs($0 - mood.target) } ?? 0.5
            let learned = max(-4, min(8, s.moodScores[mood.rawValue] ?? 0)) * 0.2
            let liked = (s.favorite ? 0.15 : 0) + min(0.2, Double(s.playCount) * 0.01)
            let skipped = min(0.3, Double(s.skipCount) * 0.03)
            return (s, fit + learned + liked - skipped + Double.random(in: 0...0.12))
        }
        return scored.sorted { $0.1 > $1.1 }.prefix(count).map { $0.0 }
    }

    var mostPlayed: [Song] {
        songs.filter { $0.playCount > 0 }.sorted { $0.playCount > $1.playCount }
    }

    var forThisHour: [Song] {
        let h = Calendar.current.component(.hour, from: Date())
        let hours = [(h + 23) % 24, h, (h + 1) % 24]
        return songs
            .map { s in (s, hours.reduce(0) { $0 + (s.hourPlays.count == 24 ? s.hourPlays[$1] : 0) }) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
            .map { $0.0 }
    }

    var rediscover: [Song] {
        let cutoff = Date().addingTimeInterval(-30 * 86400)
        return songs
            .filter { $0.playCount > 0 && ($0.lastPlayed ?? .distantPast) < cutoff }
            .sorted { $0.playCount > $1.playCount }
    }

    // MARK: Skip learning

    static func isOftenSkipped(_ s: Song) -> Bool {
        s.skipCount >= 3 && s.skipCount > s.playCount
    }

    func forgiveSkips(_ id: UUID) { mutate(id) { $0.skipCount = 0 } }

    // MARK: Smart playlists, daily mix, recap

    func songs(for list: SmartList) -> [Song] {
        let now = Date()
        let month = now.addingTimeInterval(-30 * 86400)
        switch list {
        case .topMonth:
            var counts: [UUID: Int] = [:]
            for e in history where e.date > month { counts[e.songID, default: 0] += 1 }
            return songs.filter { counts[$0.id] != nil }
                .sorted { (counts[$0.id] ?? 0, $0.title) > (counts[$1.id] ?? 0, $1.title) }
                .prefix(25).map { $0 }
        case .recentlyAdded:
            return songs.filter { $0.dateAdded > month }.sorted { $0.dateAdded > $1.dateAdded }
        case .neverPlayed:
            return songs.filter { $0.playCount == 0 }.sorted { $0.dateAdded > $1.dateAdded }
        case .favorites:
            return songs.filter { $0.favorite }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .forgotten:
            return songs.filter { $0.favorite && ($0.lastPlayed ?? .distantPast) < month }
                .sorted { ($0.lastPlayed ?? .distantPast) < ($1.lastPlayed ?? .distantPast) }
        case .lateNight:
            var scored: [(Song, Int)] = []
            for s in songs where s.hourPlays.count == 24 {
                let n = s.hourPlays[22] + s.hourPlays[23] + s.hourPlays[0] + s.hourPlays[1] + s.hourPlays[2] + s.hourPlays[3]
                if n > 0 { scored.append((s, n)) }
            }
            return scored.sorted { $0.1 > $1.1 }.map { $0.0 }
        case .oftenSkipped:
            return songs.filter { Library.isOftenSkipped($0) }.sorted { $0.skipCount > $1.skipCount }
        }
    }

    /// Thirty songs, the same all day and new each morning: favorites and most played,
    /// recent downloads, things you haven't heard in a while, and what you play at this hour.
    func dailyMix(count: Int = 30) -> [Song] {
        let cal = Calendar.current
        let now = Date()
        let day = UInt64(cal.ordinality(of: .day, in: .era, for: now) ?? 0)
        var rng = SeededRNG(state: day &* 2654435761 &+ 17)
        let skipOn = Prefs.shared.skipLearning
        let pool = songs.filter { !(skipOn && Library.isOftenSkipped($0)) }.sorted { $0.fileName < $1.fileName }
        guard !pool.isEmpty else { return [] }
        let hour = cal.component(.hour, from: now)
        var keyed: [(Song, Double)] = []
        for s in pool {
            var w = 1.0
            w += min(3, Double(s.playCount) * 0.15)
            if s.favorite { w += 1.5 }
            if now.timeIntervalSince(s.dateAdded) < 14 * 86400 { w += 1.5 }
            if s.playCount > 0, let last = s.lastPlayed, now.timeIntervalSince(last) > 21 * 86400 { w += 1.2 }
            if s.playCount == 0 { w += 0.6 }
            if s.hourPlays.count == 24, s.hourPlays[hour] > 0 { w += 0.8 }
            w -= min(0.8, Double(s.skipCount) * 0.1)
            let u = Double.random(in: 0.0001...1, using: &rng)
            keyed.append((s, pow(u, 1 / max(0.1, w))))
        }
        return keyed.sorted { $0.1 > $1.1 }.prefix(count).map { $0.0 }
    }

    func recap(days: Int = 7) -> Recap {
        let now = Date()
        let start = now.addingTimeInterval(-Double(days) * 86400)
        let before = start.addingTimeInterval(-Double(days) * 86400)
        let recent = history.filter { $0.date > start }
        let previous = history.filter { $0.date > before && $0.date <= start }
        var songCounts: [UUID: Int] = [:]
        var artistCounts: [String: Int] = [:]
        var dayCounts: [String: Int] = [:]
        let fmt = DateFormatter()
        fmt.dateFormat = "EEEE"
        for e in recent {
            songCounts[e.songID, default: 0] += 1
            if let s = song(e.songID) { artistCounts[s.artist, default: 0] += 1 }
            dayCounts[fmt.string(from: e.date), default: 0] += 1
        }
        var topSongs: [(song: Song, count: Int)] = []
        for (id, c) in songCounts {
            if let s = song(id) { topSongs.append((song: s, count: c)) }
        }
        topSongs.sort { ($0.count, $0.song.title) > ($1.count, $1.song.title) }
        var topArtists: [(name: String, count: Int)] = artistCounts.map { (name: $0.key, count: $0.value) }
        topArtists.sort { ($0.count, $0.name) > ($1.count, $1.name) }
        let bestDay = dayCounts.max { $0.value < $1.value }?.key
        return Recap(
            minutes: Int(recent.reduce(0) { $0 + $1.seconds } / 60),
            plays: recent.count,
            previousMinutes: Int(previous.reduce(0) { $0 + $1.seconds } / 60),
            topSongs: Array(topSongs.prefix(5)),
            topArtists: Array(topArtists.prefix(3)),
            bestDay: bestDay,
            newSongs: songs.filter { $0.dateAdded > start }.count
        )
    }

    // MARK: Tidy up

    func setArtist(_ ids: Set<UUID>, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        aliases[Library.artistKey(clean)] = clean
        for i in songs.indices where ids.contains(songs[i].id) { songs[i].artist = clean }
        normalizeArtists()
        save()
        Player.shared.updateNowPlaying()
    }

    func setAlbum(_ ids: Set<UUID>, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        for i in songs.indices where ids.contains(songs[i].id) { songs[i].album = clean }
        save()
    }

    func setFavorite(_ ids: Set<UUID>, _ value: Bool) {
        for i in songs.indices where ids.contains(songs[i].id) { songs[i].favorite = value }
        save()
    }

    func deleteMany(_ ids: Set<UUID>) {
        for s in songs where ids.contains(s.id) {
            Player.shared.remove(s)
            try? FileManager.default.removeItem(at: Library.url(for: s))
            ArtCache.remove(s.id)
        }
        songs.removeAll { ids.contains($0.id) }
        for i in playlists.indices { playlists[i].songIDs.removeAll { ids.contains($0) } }
        save()
    }

    func renameArtist(_ old: String, to new: String) {
        let clean = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        aliases[Library.artistKey(old)] = clean
        aliases[Library.artistKey(clean)] = clean
        setArtist(Set(songs.filter { $0.artist == old }.map { $0.id }), to: clean)
    }

    /// A name with capitals, accents, spaces and punctuation removed: "El Grande Toto" and "ElGrandeToto" give the same key.
    static func artistKey(_ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        return String(String.UnicodeScalarView(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
    }

    private static func pairKey(_ a: String, _ b: String) -> String {
        let x = artistKey(a)
        let y = artistKey(b)
        return x < y ? x + "|" + y : y + "|" + x
    }

    private static func editDistance(_ a: String, _ b: String) -> Int {
        let x = Array(a)
        let y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var previous = Array(0...y.count)
        for i in 1...x.count {
            var row = [i] + Array(repeating: 0, count: y.count)
            for j in 1...y.count {
                let cost = x[i - 1] == y[j - 1] ? 0 : 1
                row[j] = min(previous[j] + 1, row[j - 1] + 1, previous[j - 1] + cost)
            }
            previous = row
        }
        return previous[y.count]
    }

    /// Applies the merges you chose, then merges names that differ only by capitals, spaces,
    /// accents or punctuation. Runs after every import and edit. Returns how many songs changed.
    @discardableResult
    func normalizeArtists() -> Int {
        var changed = 0
        for i in songs.indices {
            if let target = aliases[Library.artistKey(songs[i].artist)], songs[i].artist != target {
                songs[i].artist = target
                changed += 1
            }
        }
        changed += mergeArtistSpellings()
        if changed > 0 { save() }
        return changed
    }

    /// Artists whose names are close but not identical, for you to confirm: "Ktyb" and "Ktybon".
    var artistSuggestions: [(a: String, b: String)] {
        let names = Array(Set(songs.map { $0.artist })).filter { $0 != "Unknown artist" }.sorted()
        let keys = names.map { Library.artistKey($0) }
        var out: [(a: String, b: String)] = []
        guard names.count > 1 else { return out }
        for i in 0..<(names.count - 1) {
            for j in (i + 1)..<names.count {
                let x = keys[i]
                let y = keys[j]
                if x.isEmpty || y.isEmpty || x == y { continue }
                let short = x.count <= y.count ? x : y
                let long = x.count <= y.count ? y : x
                let contained = short.count >= 4 && long.contains(short)
                let close = short.count >= 5 && Library.editDistance(x, y) <= 1
                if (contained || close) && !notSame.contains(Library.pairKey(names[i], names[j])) {
                    out.append((a: names[i], b: names[j]))
                }
            }
        }
        return out
    }

    /// Moves every song by `from` to `into`, and remembers it for songs added later.
    func mergeArtists(from: String, into: String) {
        guard from != into else { return }
        for i in songs.indices where songs[i].artist == from { songs[i].artist = into }
        aliases[Library.artistKey(from)] = into
        aliases[Library.artistKey(into)] = into
        save()
        Player.shared.updateNowPlaying()
    }

    func markNotSame(_ a: String, _ b: String) {
        notSame.insert(Library.pairKey(a, b))
        save()
    }

    /// Artists written more than one way ("Drake", "drake ", "DRAKE").
    var artistSpellingGroups: [[String]] {
        var groups: [String: Set<String>] = [:]
        for s in songs {
            let key = Library.artistKey(s.artist)
            if !key.isEmpty { groups[key, default: []].insert(s.artist) }
        }
        return groups.values.filter { $0.count > 1 }.map { $0.sorted() }.sorted { $0[0] < $1[0] }
    }

    /// Rewrites each group to the spelling used by the most songs. Returns how many songs changed.
    func mergeArtistSpellings() -> Int {
        var changed = 0
        for group in artistSpellingGroups {
            let best = group.max { a, b in
                songs.filter { $0.artist == a }.count < songs.filter { $0.artist == b }.count
            } ?? group[0]
            for i in songs.indices where group.contains(songs[i].artist) && songs[i].artist != best {
                songs[i].artist = best
                changed += 1
            }
            aliases[Library.artistKey(best)] = best
        }
        if changed > 0 { save() }
        return changed
    }

    /// Songs with the same name and artist and nearly the same length.
    var duplicateGroups: [[Song]] {
        var groups: [String: [Song]] = [:]
        for s in songs {
            let key = Library.artistKey(s.title) + "|" + Library.artistKey(s.artist)
            groups[key, default: []].append(s)
        }
        var out: [[Song]] = []
        for list in groups.values where list.count > 1 {
            let sorted = list.sorted { $0.dateAdded < $1.dateAdded }
            let first = sorted[0]
            let close = sorted.filter { abs($0.duration - first.duration) < 3 }
            if close.count > 1 { out.append(close) }
        }
        return out.sorted { $0[0].title.localizedCaseInsensitiveCompare($1[0].title) == .orderedAscending }
    }

    func setArtwork(_ data: Data, for id: UUID) {
        ArtCache.store(data, for: id)
        ArtCache.invalidate(id)
        artVersion += 1
        Player.shared.updateNowPlaying()
    }

    func renamePlaylist(_ id: UUID, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let i = playlists.firstIndex(where: { $0.id == id }) else { return }
        playlists[i].name = clean
        save()
    }

    // MARK: Backup

    /// Writes playlists, favorites, play counts and history to a file. The audio files are not included.
    func exportBackup() -> URL? {
        let snapshot = SavedLibrary(songs: songs, playlists: playlists, history: history, aliases: aliases, notSame: Array(notSame))
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        guard let data = try? enc.encode(snapshot) else { return nil }
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("LeithSongs-backup-\(fmt.string(from: Date())).json")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    /// Restores from a backup file, matching songs by file name.
    func importBackup(from url: URL) -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode(SavedLibrary.self, from: data) else {
            return "That file isn't a Leith Songs backup."
        }
        var idMap: [UUID: UUID] = [:]
        var matched = 0
        for old in saved.songs {
            guard let i = songs.firstIndex(where: { $0.fileName == old.fileName }) else { continue }
            idMap[old.id] = songs[i].id
            matched += 1
            songs[i].title = old.title
            songs[i].artist = old.artist
            songs[i].album = old.album
            songs[i].dateAdded = old.dateAdded
            songs[i].favorite = songs[i].favorite || old.favorite
            if old.playCount > songs[i].playCount {
                songs[i].playCount = old.playCount
                songs[i].skipCount = old.skipCount
                songs[i].lastPlayed = old.lastPlayed
                songs[i].moodScores = old.moodScores
                if old.hourPlays.count == 24 { songs[i].hourPlays = old.hourPlays }
            }
        }
        var lists = 0
        for p in saved.playlists {
            let ids = p.songIDs.compactMap { idMap[$0] }
            if let i = playlists.firstIndex(where: { $0.name == p.name }) {
                for id in ids where !playlists[i].songIDs.contains(id) { playlists[i].songIDs.append(id) }
            } else {
                playlists.append(Playlist(id: UUID(), name: p.name, songIDs: ids))
            }
            lists += 1
        }
        let known = Set(history.map { $0.date })
        for e in saved.history ?? [] {
            if let id = idMap[e.songID], !known.contains(e.date) {
                history.append(PlayEvent(songID: id, date: e.date, seconds: e.seconds))
            }
        }
        history.sort { $0.date < $1.date }
        for (key, name) in saved.aliases ?? [:] where aliases[key] == nil { aliases[key] = name }
        notSame.formUnion(saved.notSame ?? [])
        normalizeArtists()
        save()
        let missing = saved.songs.count - matched
        return "Restored \(matched) songs and \(lists) playlists." + (missing > 0 ? " \(missing) songs in the backup aren't on this phone." : "")
    }

    // MARK: Import

    func importFiles(_ urls: [URL]) {
        busy = true
        Task.detached(priority: .userInitiated) {
            var dates: [String: Date] = [:]
            var added = 0
            var skipped = 0
            let fm = FileManager.default
            let home = Library.musicDir.standardizedFileURL.path
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if url.deletingLastPathComponent().standardizedFileURL.path == home { continue }
                guard Library.audioExts.contains(url.pathExtension.lowercased()) else { skipped += 1; continue }
                let values = try? url.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
                var dest = Library.musicDir.appendingPathComponent(url.lastPathComponent)
                if fm.fileExists(atPath: dest.path) {
                    let existing = (try? dest.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
                    if existing != nil && existing == values?.fileSize { skipped += 1; continue }
                    let stem = url.deletingPathExtension().lastPathComponent
                    dest = Library.musicDir.appendingPathComponent("\(stem) \(Int(Date().timeIntervalSince1970)).\(url.pathExtension)")
                }
                var coordError: NSError?
                var ok = false
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { readable in
                    ok = (try? fm.copyItem(at: readable, to: dest)) != nil
                }
                if ok {
                    added += 1
                    dates[dest.lastPathComponent] = values?.creationDate ?? Date()
                } else {
                    skipped += 1
                }
            }
            let finalDates = dates
            let message = skipped > 0 ? "Added \(added), skipped \(skipped)" : "Added \(added) songs"
            await MainActor.run {
                let lib = Library.shared
                lib.pendingDates.merge(finalDates) { a, _ in a }
                lib.lastImportMessage = message
                lib.busy = false
                lib.scan()
            }
        }
    }

    /// Picks up any audio file sitting in the app's folder (imported here, or dropped in through the Files app).
    func scan() {
        guard !scanning else { return }
        scanning = true
        let known = Set(songs.map { $0.fileName })
        let pending = pendingDates
        Task.detached(priority: .userInitiated) {
            let files = (try? FileManager.default.contentsOfDirectory(at: Library.musicDir, includingPropertiesForKeys: [.creationDateKey])) ?? []
            var present = Set<String>()
            for url in files where Library.audioExts.contains(url.pathExtension.lowercased()) {
                let name = url.lastPathComponent
                present.insert(name)
                if known.contains(name) { continue }
                let created = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate
                let song = await Library.makeSong(url: url, date: pending[name] ?? created ?? Date())
                await MainActor.run {
                    Library.shared.songs.append(song)
                }
            }
            let finalPresent = present
            await MainActor.run {
                let lib = Library.shared
                let gone = lib.songs.filter { !finalPresent.contains($0.fileName) }
                for s in gone {
                    Player.shared.remove(s)
                    ArtCache.remove(s.id)
                }
                if !gone.isEmpty {
                    let goneIDs = Set(gone.map { $0.id })
                    lib.songs.removeAll { goneIDs.contains($0.id) }
                    for i in lib.playlists.indices { lib.playlists[i].songIDs.removeAll { goneIDs.contains($0) } }
                }
                lib.pendingDates = [:]
                lib.scanning = false
                lib.normalizeArtists()
                lib.save()
                lib.analyzeMissing()
            }
        }
    }

    static func makeSong(url: URL, date: Date) async -> Song {
        let asset = AVURLAsset(url: url)
        let id = UUID()
        var title: String?
        var artist: String?
        var album: String?
        let seconds = (try? await asset.load(.duration))?.seconds ?? 0
        let meta = (try? await asset.load(.commonMetadata)) ?? []
        for item in meta {
            guard let key = item.commonKey else { continue }
            if key == .commonKeyTitle {
                title = try? await item.load(.stringValue)
            } else if key == .commonKeyArtist {
                artist = try? await item.load(.stringValue)
            } else if key == .commonKeyAlbumName {
                album = try? await item.load(.stringValue)
            } else if key == .commonKeyArtwork {
                if let data = try? await item.load(.dataValue) { ArtCache.store(data, for: id) }
            }
        }
        let stem = url.deletingPathExtension().lastPathComponent
        let parsed = Library.parse(fileName: stem)
        let cleanTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
        let cleanArtist = (artist?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
        return Song(
            id: id,
            fileName: url.lastPathComponent,
            title: cleanTitle ?? parsed.title,
            artist: cleanArtist ?? parsed.artist ?? "Unknown artist",
            album: album ?? "",
            duration: seconds.isFinite ? seconds : 0,
            dateAdded: date,
            playCount: 0,
            skipCount: 0,
            lastPlayed: nil,
            favorite: false,
            energy: nil,
            moodScores: [:],
            hourPlays: Array(repeating: 0, count: 24),
            loudness: nil
        )
    }

    /// "Artist - Title (Official Video)" -> artist + title.
    static func parse(fileName: String) -> (title: String, artist: String?) {
        var name = fileName.replacingOccurrences(of: "_", with: " ")
        let junk = ["official video", "official music video", "official audio", "lyrics", "lyric video", "audio", "hd", "hq", "visualizer"]
        for open in ["(", "["] {
            let close = open == "(" ? ")" : "]"
            while let start = name.range(of: open), let end = name.range(of: close, range: start.upperBound..<name.endIndex) {
                let inner = name[start.upperBound..<end.lowerBound].lowercased()
                if junk.contains(where: { inner.contains($0) }) {
                    name.removeSubrange(start.lowerBound..<end.upperBound)
                } else {
                    break
                }
            }
        }
        name = name.trimmingCharacters(in: .whitespaces)
        if let dash = name.range(of: " - ") {
            let a = name[name.startIndex..<dash.lowerBound].trimmingCharacters(in: .whitespaces)
            let t = name[dash.upperBound...].trimmingCharacters(in: .whitespaces)
            if !a.isEmpty && !t.isEmpty { return (t, a) }
        }
        return (name.isEmpty ? fileName : name, nil)
    }

    // MARK: Energy estimate

    func analyzeMissing() {
        guard !analyzing else { return }
        let todo = songs.filter { $0.energy == nil || $0.loudness == nil }.map { ($0.id, Library.url(for: $0)) }
        guard !todo.isEmpty else { return }
        analyzing = true
        Task.detached(priority: .utility) {
            for (id, url) in todo {
                let result = await Library.analyze(url: url)
                let energy = result?.energy ?? 0.5
                let loudness = result?.loudness ?? -14
                await MainActor.run {
                    let lib = Library.shared
                    if let i = lib.songs.firstIndex(where: { $0.id == id }) {
                        lib.songs[i].energy = energy
                        lib.songs[i].loudness = loudness
                    }
                }
            }
            await MainActor.run {
                Library.shared.analyzing = false
                Library.shared.save()
                Player.shared.applyLevelling()
            }
        }
    }

    /// Reads the whole track once: its average level (for volume levelling) and a rough
    /// loudness-and-punch score (for mood picks). The score is an estimate, not a measurement of mood.
    static func analyze(url: URL) async -> (energy: Double, loudness: Double)? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: 11025,
            AVNumberOfChannelsKey: 1
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }

        var frames: [Double] = []
        var sumSquares = 0.0
        var inWindow = 0
        let window = 512
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            if length < 2 { continue }
            var data = Data(count: length)
            let status = data.withUnsafeMutableBytes { raw -> OSStatus in
                guard let base = raw.baseAddress else { return -1 }
                return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
            }
            if status != 0 { continue }
            data.withUnsafeBytes { raw in
                let samples = raw.bindMemory(to: Int16.self)
                for v in samples {
                    let x = Double(v) / 32768.0
                    sumSquares += x * x
                    inWindow += 1
                    if inWindow == window {
                        frames.append((sumSquares / Double(window)).squareRoot())
                        sumSquares = 0
                        inWindow = 0
                    }
                }
            }
        }
        guard frames.count > 20 else { return nil }
        let mean = frames.reduce(0, +) / Double(frames.count)
        guard mean > 0.0001 else { return (0, -60) }
        // Level: mean power of the parts that aren't silence, in dBFS.
        let audible = frames.filter { $0 > 0.003 }
        let power = audible.isEmpty ? mean * mean : audible.reduce(0) { $0 + $1 * $1 } / Double(audible.count)
        let loudness = 10 * log10(max(power, 1e-9))
        var rise = 0.0
        for i in 1..<frames.count { rise += max(0, frames[i] - frames[i - 1]) }
        let punch = (rise / Double(frames.count - 1)) / mean
        let loud = min(1, mean / 0.3)
        return (max(0, min(1, 0.55 * loud + 0.45 * min(1, punch / 0.35))), loudness)
    }
}

func formatTime(_ t: Double) -> String {
    guard t.isFinite, t >= 0 else { return "0:00" }
    let s = Int(t.rounded())
    if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
    return String(format: "%d:%02d", s / 60, s % 60)
}
