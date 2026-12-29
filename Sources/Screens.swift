import SwiftUI
import PhotosUI

// MARK: - Songs

enum SortKey: String, CaseIterable, Identifiable {
    case title = "Name (A to Z)"
    case artist = "Artist"
    case newest = "Newest download"
    case oldest = "Oldest download"
    case mostPlayed = "Most played"
    case leastPlayed = "Least played"
    case recent = "Recently played"
    case longest = "Longest"
    case shortest = "Shortest"
    var id: String { rawValue }
}

enum SongFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case favorites = "Favorites"
    case unplayed = "Never played"
    case week = "New this week"
    case month = "New this month"
    case short = "Under 3 min"
    case long = "Over 5 min"
    var id: String { rawValue }
}

struct SongsView: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var ui: UIState
    @AppStorage("sortKey") private var sortRaw = SortKey.newest.rawValue
    @State private var filter: SongFilter = .all
    @State private var artistFilter: String?
    @State private var query = ""

    private var sort: SortKey { SortKey(rawValue: sortRaw) ?? .newest }

    private var visible: [Song] {
        var list = lib.songs
        let now = Date()
        switch filter {
        case .all: break
        case .favorites: list = list.filter { $0.favorite }
        case .unplayed: list = list.filter { $0.playCount == 0 }
        case .week: list = list.filter { now.timeIntervalSince($0.dateAdded) < 7 * 86400 }
        case .month: list = list.filter { now.timeIntervalSince($0.dateAdded) < 30 * 86400 }
        case .short: list = list.filter { $0.duration < 180 }
        case .long: list = list.filter { $0.duration > 300 }
        }
        if let artistFilter { list = list.filter { $0.artist == artistFilter } }
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            list = list.filter {
                $0.title.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q) || $0.album.localizedCaseInsensitiveContains(q)
            }
        }
        switch sort {
        case .title: list.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .artist: list.sort { ($0.artist.lowercased(), $0.title.lowercased()) < ($1.artist.lowercased(), $1.title.lowercased()) }
        case .newest: list.sort { $0.dateAdded > $1.dateAdded }
        case .oldest: list.sort { $0.dateAdded < $1.dateAdded }
        case .mostPlayed: list.sort { $0.playCount > $1.playCount }
        case .leastPlayed: list.sort { $0.playCount < $1.playCount }
        case .recent: list.sort { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
        case .longest: list.sort { $0.duration > $1.duration }
        case .shortest: list.sort { $0.duration < $1.duration }
        }
        return list
    }

    private func detail(_ s: Song) -> String? {
        switch sort {
        case .newest, .oldest: return s.dateAdded.formatted(.dateTime.day().month(.abbreviated))
        case .mostPlayed, .leastPlayed: return "\(s.playCount) plays"
        case .recent: return s.lastPlayed.map { $0.formatted(.relative(presentation: .named)) }
        default: return nil
        }
    }

    var body: some View {
        let songs = visible
        Group {
            if lib.songs.isEmpty {
                ContentUnavailableView {
                    Label("No songs yet", systemImage: "music.note")
                } description: {
                    Text("Add audio files from your Downloads folder. They are copied into the app and play with no internet.")
                } actions: {
                    Button("Add songs") { ui.showImporter = true }.buttonStyle(.borderedProminent).foregroundStyle(.black)
                }
            } else {
                List {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(SongFilter.allCases) { f in
                                    Button { filter = f } label: {
                                        Text(f.rawValue)
                                            .font(.footnote.weight(.semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(filter == f ? Theme.accent : Theme.card, in: Capsule())
                                            .foregroundStyle(filter == f ? Color.black : Color.white)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)

                        HStack {
                            Text("\(songs.count) songs").font(.footnote).foregroundStyle(.secondary)
                            if let artistFilter {
                                Button { self.artistFilter = nil } label: {
                                    Label(artistFilter, systemImage: "xmark.circle.fill").font(.footnote).lineLimit(1)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Theme.accent)
                            }
                            Spacer()
                            Button { player.shufflePlay(songs) } label: { Label("Shuffle", systemImage: "shuffle").font(.footnote.weight(.semibold)) }
                                .buttonStyle(.plain)
                                .foregroundStyle(Theme.accent)
                                .disabled(songs.isEmpty)
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                    SongRows(songs: songs, detail: detail)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .searchable(text: $query, prompt: "Search name, artist or album")
            }
        }
        .navigationTitle("Songs")
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                Button { ui.showCar = true } label: { Image(systemName: "car.fill") }
                if lib.busy { ProgressView() }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { ui.showSettings = true } label: { Image(systemName: "slider.horizontal.3") }
                Menu {
                    Picker("Sort by", selection: $sortRaw) {
                        ForEach(SortKey.allCases) { k in Text(k.rawValue).tag(k.rawValue) }
                    }
                    Menu("Only one artist") {
                        Button("All artists") { artistFilter = nil }
                        ForEach(lib.artists, id: \.name) { a in
                            Button("\(a.name) (\(a.songs.count))") { artistFilter = a.name }
                        }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
                Button { ui.showImporter = true } label: { Image(systemName: "plus") }
            }
        }
    }
}

// MARK: - Artists

struct ArtistsView: View {
    @EnvironmentObject var lib: Library
    @State private var query = ""

    var body: some View {
        let all = lib.artists
        let shown = query.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(query) }
        Group {
            if all.isEmpty {
                ContentUnavailableView("No artists yet", systemImage: "music.mic", description: Text("Artists appear here once you add songs."))
            } else {
                List {
                    ForEach(shown, id: \.name) { a in
                        NavigationLink {
                            ArtistDetailView(artist: a.name)
                        } label: {
                            HStack(spacing: 12) {
                                if let first = a.songs.first {
                                    ArtView(song: first, size: 50).clipShape(Circle())
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(a.name).font(.body.weight(.medium)).lineLimit(1)
                                    Text(a.songs.count == 1 ? "1 song" : "\(a.songs.count) songs").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .searchable(text: $query, prompt: "Search artists")
            }
        }
        .navigationTitle("Artists")
    }
}

struct ArtistDetailView: View {
    let artist: String
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss
    @State private var askRename = false
    @State private var newName = ""

    var body: some View {
        let songs = lib.songs.filter { $0.artist == artist }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        List {
            Section {
                PlayButtons(songs: songs)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            SongRows(songs: songs, detail: { $0.playCount > 0 ? "\($0.playCount) plays" : nil })
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(artist)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newName = artist
                    askRename = true
                } label: { Image(systemName: "pencil") }
            }
        }
        .alert("Rename artist", isPresented: $askRename) {
            TextField("Artist", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                lib.renameArtist(artist, to: newName)
                dismiss()
            }
        } message: {
            Text("Changes the artist on all \(songs.count) songs.")
        }
    }
}

// MARK: - Playlists

struct PlaylistsView: View {
    @EnvironmentObject var lib: Library
    @State private var showNew = false
    @State private var newName = ""

    var body: some View {
        List {
            Section("Made for you") {
                NavigationLink {
                    DailyMixView()
                } label: {
                    smartRow(icon: "sparkles", title: "Daily mix", subtitle: "Thirty songs, new every day")
                }
                .listRowBackground(Color.clear)
                ForEach(SmartList.allCases) { kind in
                    NavigationLink {
                        SmartListView(kind: kind)
                    } label: {
                        smartRow(icon: kind.icon, title: kind.title, subtitle: "\(lib.songs(for: kind).count) songs")
                    }
                    .listRowBackground(Color.clear)
                }
            }
            Section("Your playlists") {
                if lib.playlists.isEmpty {
                    Button { showNew = true } label: {
                        Label("New playlist", systemImage: "plus.circle.fill")
                    }
                    .listRowBackground(Color.clear)
                }
                ForEach(lib.playlists) { p in
                    NavigationLink {
                        PlaylistDetailView(playlistID: p.id)
                    } label: {
                        HStack(spacing: 12) {
                            PlaylistArt(id: p.id, size: 50)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(p.name).font(.body.weight(.medium))
                                Text(p.songIDs.count == 1 ? "1 song" : "\(p.songIDs.count) songs").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                }
                .onDelete { offsets in
                    let ids = offsets.map { lib.playlists[$0].id }
                    ids.forEach { lib.deletePlaylist($0) }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle("Playlists")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showNew = true } label: { Image(systemName: "plus") }
            }
        }
        .alert("New playlist", isPresented: $showNew) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) { newName = "" }
            Button("Create") {
                _ = lib.createPlaylist(newName)
                newName = ""
            }
        }
    }

    private func smartRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card)
                Image(systemName: icon).foregroundStyle(Theme.accent)
            }
            .frame(width: 50, height: 50)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct PlaylistArt: View {
    let id: UUID
    let size: CGFloat
    @EnvironmentObject var lib: Library

    var body: some View {
        let _ = lib.artVersion
        Group {
            if let img = ArtCache.image(id) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    Theme.card
                    Image(systemName: "music.note.list").foregroundStyle(Theme.accent)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
    }
}

struct PlaylistDetailView: View {
    let playlistID: UUID
    @EnvironmentObject var lib: Library
    @EnvironmentObject var player: Player
    @State private var showPicker = false
    @State private var photo: PhotosPickerItem?
    @State private var askRename = false
    @State private var newName = ""

    var body: some View {
        let playlist = lib.playlists.first(where: { $0.id == playlistID })
        let songs = playlist.map { lib.songs(in: $0) } ?? []
        List {
            Section {
                PlayButtons(songs: songs)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if songs.isEmpty {
                Text("This playlist is empty. Tap + to add songs.")
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            ForEach(Array(songs.enumerated()), id: \.element.id) { i, song in
                Button { player.play(songs, startAt: i) } label: { SongRow(song: song) }
                    .buttonStyle(.plain)
                    .songMenu(song)
                    .listRowBackground(Color.clear)
            }
            .onDelete { lib.removeFromPlaylist(playlistID, at: $0) }
            .onMove { lib.movePlaylistSongs(playlistID, from: $0, to: $1) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(playlist?.name ?? "Playlist")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Button {
                        newName = playlist?.name ?? ""
                        askRename = true
                    } label: { Label("Rename", systemImage: "pencil") }
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label("Choose cover from Photos", systemImage: "photo")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                EditButton()
                Button { showPicker = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showPicker) {
            SongPickerView(playlistID: playlistID)
        }
        .alert("Rename playlist", isPresented: $askRename) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { lib.renamePlaylist(playlistID, to: newName) }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            let id = playlistID
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    await MainActor.run { Library.shared.setArtwork(data, for: id) }
                }
            }
        }
    }
}

struct SongPickerView: View {
    let playlistID: UUID
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss
    @State private var selected = Set<UUID>()
    @State private var query = ""

    var body: some View {
        let already = Set(lib.playlists.first(where: { $0.id == playlistID })?.songIDs ?? [])
        let songs = lib.songs
            .filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.artist.localizedCaseInsensitiveContains(query) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        NavigationStack {
            List(songs) { song in
                Button {
                    if selected.contains(song.id) { selected.remove(song.id) } else { selected.insert(song.id) }
                } label: {
                    HStack {
                        SongRow(song: song)
                        Image(systemName: already.contains(song.id) ? "checkmark.circle.fill" : (selected.contains(song.id) ? "checkmark.circle.fill" : "circle"))
                            .foregroundStyle(already.contains(song.id) ? Color.secondary : Theme.accent)
                    }
                }
                .buttonStyle(.plain)
                .disabled(already.contains(song.id))
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .searchable(text: $query, prompt: "Search songs")
            .navigationTitle("Add songs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add \(selected.count)") {
                        lib.add(Array(selected), to: playlistID)
                        dismiss()
                    }
                    .disabled(selected.isEmpty)
                }
            }
        }
    }
}

// MARK: - For you

struct ForYouView: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var player: Player
    @State private var selectedMood: Mood?

    private var totalPlays: Int { lib.songs.reduce(0) { $0 + $1.playCount } }
    private var totalSeconds: Double { lib.songs.reduce(0) { $0 + Double($1.playCount) * $1.duration } }

    var body: some View {
        let top = Array(lib.mostPlayed.prefix(10))
        let hour = Array(lib.forThisHour.prefix(8))
        let old = Array(lib.rediscover.prefix(8))
        List {
            Section {
                NavigationLink {
                    DailyMixView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles").font(.title2).foregroundStyle(Theme.accent).frame(width: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Daily mix").font(.headline)
                            Text("Thirty songs picked for today").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .listRowBackground(Theme.card)
                NavigationLink {
                    RecapView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "chart.line.uptrend.xyaxis").font(.title2).foregroundStyle(Theme.accent).frame(width: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Weekly recap").font(.headline)
                            Text("Your last 7 days of listening").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .listRowBackground(Theme.card)
            }
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("What mood are you in?").font(.title3.weight(.bold))
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(Mood.allCases) { mood in
                            Button {
                                selectedMood = mood
                            } label: {
                                HStack {
                                    Image(systemName: mood.icon).foregroundStyle(Theme.accent)
                                    Text(mood.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                    Spacer()
                                }
                                .padding(14)
                                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("Picks start from an estimate of how energetic each song sounds, then follow what you finish and what you skip in each mood.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            Section {
                HStack(spacing: 10) {
                    StatTile(value: "\(lib.songs.count)", label: "songs")
                    StatTile(value: "\(totalPlays)", label: "plays")
                    StatTile(value: totalSeconds >= 3600 ? String(format: "%.1f h", totalSeconds / 3600) : "\(Int(totalSeconds / 60)) min", label: "listened")
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            if !top.isEmpty {
                Section("Your most played") {
                    SongRows(songs: top, detail: { "\($0.playCount) plays" })
                }
            }
            if !hour.isEmpty {
                Section("You often play these around now") {
                    SongRows(songs: hour)
                }
            }
            if !old.isEmpty {
                Section("Not played in a while") {
                    SongRows(songs: old)
                }
            }
            if top.isEmpty {
                Section {
                    Text("Your most played songs and listening habits show up here after you have listened for a bit.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle("For you")
        .navigationDestination(item: $selectedMood) { mood in MoodView(mood: mood) }
    }
}

struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.weight(.bold)).foregroundStyle(Theme.accent).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct MoodView: View {
    let mood: Mood
    @EnvironmentObject var lib: Library
    @State private var picks: [Song] = []

    var body: some View {
        List {
            Section {
                PlayButtons(songs: picks, mood: mood)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if picks.isEmpty {
                Text("Add some songs first.").foregroundStyle(.secondary).listRowBackground(Color.clear)
            }
            SongRows(songs: picks, mood: mood)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(mood.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { picks = lib.picks(for: mood) } label: { Image(systemName: "arrow.clockwise") }
            }
        }
        .onAppear {
            if picks.isEmpty { picks = lib.picks(for: mood) }
        }
    }
}
