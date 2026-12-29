import Foundation
import AVFoundation
import UIKit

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
}

struct Playlist: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var songIDs: [UUID]
}

struct SavedLibrary: Codable {
    var songs: [Song]
    var playlists: [Playlist]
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
        }
    }

    func save() {
        let snapshot = SavedLibrary(songs: songs, playlists: playlists)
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
            hourPlays: Array(repeating: 0, count: 24)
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
        let todo = songs.filter { $0.energy == nil }.map { ($0.id, Library.url(for: $0)) }
        guard !todo.isEmpty else { return }
        analyzing = true
        Task.detached(priority: .utility) {
            for (id, url) in todo {
                let value = await Library.estimateEnergy(url: url) ?? -1
                await MainActor.run {
                    let lib = Library.shared
                    if let i = lib.songs.firstIndex(where: { $0.id == id }) {
                        lib.songs[i].energy = value < 0 ? 0.5 : value
                    }
                }
            }
            await MainActor.run {
                Library.shared.analyzing = false
                Library.shared.save()
            }
        }
    }

    /// Rough loudness-and-punch estimate from 45 seconds of the track. An estimate, not a measurement of mood.
    static func estimateEnergy(url: URL) async -> Double? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
        let total = (try? await asset.load(.duration))?.seconds ?? 0
        if total.isFinite && total > 20 {
            let start = total * 0.3
            let length = min(45, total - start)
            reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                           duration: CMTime(seconds: length, preferredTimescale: 600))
        }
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
        guard mean > 0.0001 else { return 0 }
        var rise = 0.0
        for i in 1..<frames.count { rise += max(0, frames[i] - frames[i - 1]) }
        let punch = (rise / Double(frames.count - 1)) / mean
        let loud = min(1, mean / 0.3)
        return max(0, min(1, 0.55 * loud + 0.45 * min(1, punch / 0.35)))
    }
}

func formatTime(_ t: Double) -> String {
    guard t.isFinite, t >= 0 else { return "0:00" }
    let s = Int(t.rounded())
    if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
    return String(format: "%d:%02d", s / 60, s % 60)
}
