import SwiftUI
import UniformTypeIdentifiers

// MARK: - Car mode

struct CarModeView: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @State private var showPicker = false

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            ZStack {
                Color.black.ignoresSafeArea()
                if wide {
                    // Wide layout for a mirrored car screen: song on the left, controls on the right.
                    VStack(spacing: 10) {
                        topBar(wide: true)
                        HStack(alignment: .center, spacing: 22) {
                            VStack(spacing: 10) {
                                Spacer(minLength: 0)
                                nowPlaying(artSize: max(80, min(170, geo.size.height * 0.36)), titleSize: 28)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity)
                            VStack(spacing: 12) {
                                Spacer(minLength: 0)
                                controls(height: max(72, min(110, geo.size.height * 0.26)))
                                upNextCard(compact: true)
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                } else {
                    VStack(spacing: 18) {
                        topBar(wide: false)
                        Spacer(minLength: 0)
                        nowPlaying(artSize: 132, titleSize: 34)
                        Spacer(minLength: 0)
                        controls(height: 130)
                        upNextCard(compact: false)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                }
            }
        }
        .sheet(isPresented: $showPicker) { NextPickerView(replace: true) }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            Rotation.allow(.allButUpsideDown)
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            Rotation.allow(.portrait, turnTo: .portrait)
        }
    }

    private func topBar(wide: Bool) -> some View {
        let side: CGFloat = wide ? 46 : 56
        return HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.title3.weight(.bold)).frame(width: side, height: side)
                    .background(Theme.card, in: Circle())
            }
            Button {
                Rotation.allow(.allButUpsideDown, turnTo: wide ? .portrait : .landscapeRight)
            } label: {
                Image(systemName: wide ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate")
                    .font(.title3.weight(.bold)).frame(width: side, height: side)
                    .background(Theme.card, in: Circle())
            }
            Spacer()
            Label(player.outputName, systemImage: player.onBluetooth ? "car.fill" : "iphone")
                .font(.headline)
                .foregroundStyle(player.onBluetooth ? Theme.accent : Color.secondary)
                .lineLimit(1)
            Spacer()
            RoutePicker().frame(width: side, height: side).background(Theme.card, in: Circle())
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private func nowPlaying(artSize: CGFloat, titleSize: CGFloat) -> some View {
        if let song = player.current {
            ArtView(song: song, size: artSize)
                .shadow(color: .black.opacity(0.6), radius: 16, y: 8)
            VStack(spacing: 6) {
                Text(song.title)
                    .font(.system(size: titleSize, weight: .heavy))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                Text(song.artist)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            GeometryReader { bar in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.card)
                    Capsule().fill(Theme.accent)
                        .frame(width: bar.size.width * CGFloat(player.duration > 0 ? min(1, player.time / player.duration) : 0))
                }
            }
            .frame(height: 8)
            HStack {
                Text(formatTime(player.time))
                Spacer()
                Text(formatTime(player.duration))
            }
            .font(.headline.monospacedDigit())
            .foregroundStyle(.secondary)
        } else {
            Text("Nothing playing").font(.title.weight(.bold))
            Button {
                player.shufflePlay(lib.songs)
            } label: {
                Label("Shuffle everything", systemImage: "shuffle").font(.title3.weight(.bold)).padding(.horizontal, 26).padding(.vertical, 18)
                    .background(Theme.accent, in: Capsule()).foregroundStyle(.black)
            }
            .disabled(lib.songs.isEmpty)
        }
    }

    private func controls(height: CGFloat) -> some View {
        HStack(spacing: 14) {
            carButton("backward.fill", height: height) { player.previous() }
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: height * 0.5, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: height * 0.26, style: .continuous))
            }
            carButton("forward.fill", height: height) { player.next() }
        }
    }

    private func upNextCard(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            HStack(spacing: 12) {
                if let next = player.upNext {
                    ArtView(song: next, size: compact ? 42 : 54)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("UP NEXT").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
                    if let next = player.upNext {
                        Text(next.title).font((compact ? Font.headline : Font.title3).weight(.bold)).foregroundStyle(.white).lineLimit(1)
                        Text(next.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        Text("Nothing queued").font(.title3.weight(.bold)).foregroundStyle(.white)
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Button { player.randomNext() } label: {
                    Label("Random", systemImage: "dice.fill")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: compact ? 44 : 54)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                Button { showPicker = true } label: {
                    Label("Choose", systemImage: "list.bullet")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: compact ? 44 : 54)
                        .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .buttonStyle(.plain)
            .disabled(lib.songs.count < 2 || player.current == nil)
        }
        .padding(compact ? 12 : 16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func carButton(_ icon: String, height: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: height * 0.3, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: max(70, height * 0.74), height: height)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: height * 0.26, style: .continuous))
        }
    }
}

/// Choose which song plays after the current one.
struct NextPickerView: View {
    /// True from car mode: the chosen song takes the place of the one that was next.
    var replace = false
    @EnvironmentObject var lib: Library
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let songs = lib.songs
            .filter { q.isEmpty || $0.title.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        NavigationStack {
            List {
                if q.isEmpty, !player.upcoming.isEmpty {
                    Section("Already queued") {
                        ForEach(Array(player.upcoming.prefix(5))) { song in
                            row(song)
                        }
                    }
                }
                Section(q.isEmpty ? "All songs" : "Results") {
                    ForEach(songs) { song in
                        row(song)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search songs")
            .navigationTitle("Play next")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } } }
        }
    }

    private func row(_ song: Song) -> some View {
        Button {
            if replace {
                player.replaceNext(with: song)
            } else {
                player.playNext(song)
            }
            dismiss()
        } label: {
            SongRow(song: song).padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var player: Player
    @ObservedObject private var prefs = Prefs.shared
    @Environment(\.dismiss) private var dismiss
    @State private var backupURL: URL?
    @State private var showRestore = false
    @State private var message: String?

    private var sleepLabel: String {
        if player.sleepAtTrackEnd { return "End of this song" }
        if let until = player.sleepUntil {
            let mins = max(1, Int((until.timeIntervalSinceNow / 60).rounded(.up)))
            return "\(mins) min left"
        }
        return "Off"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Sound") {
                    NavigationLink {
                        EqualizerView()
                    } label: {
                        HStack {
                            Label("Equalizer", systemImage: "slider.vertical.3")
                            Spacer()
                            Text(prefs.eqOn ? prefs.eqPreset : "Off").foregroundStyle(.secondary)
                        }
                    }
                    Toggle(isOn: $prefs.levelling) {
                        Label("Even out volume", systemImage: "speaker.wave.2.fill")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("Crossfade", systemImage: "arrow.left.arrow.right")
                            Spacer()
                            Text(prefs.crossfade < 0.5 ? "Off" : "\(Int(prefs.crossfade)) s").foregroundStyle(.secondary)
                        }
                        Slider(value: $prefs.crossfade, in: 0...12, step: 1)
                    }
                    Picker(selection: $prefs.speed) {
                        Text("0.75x").tag(0.75)
                        Text("Normal").tag(1.0)
                        Text("1.25x").tag(1.25)
                        Text("1.5x").tag(1.5)
                    } label: {
                        Label("Speed", systemImage: "speedometer")
                    }
                }

                Section {
                    Menu {
                        Button("15 minutes") { player.setSleep(minutes: 15) }
                        Button("30 minutes") { player.setSleep(minutes: 30) }
                        Button("45 minutes") { player.setSleep(minutes: 45) }
                        Button("1 hour") { player.setSleep(minutes: 60) }
                        Button("End of this song") { player.sleepAfterThisSong() }
                        Button("Off") { player.setSleep(minutes: nil) }
                    } label: {
                        HStack {
                            Label("Sleep timer", systemImage: "moon.zzz.fill")
                            Spacer()
                            Text(sleepLabel).foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Toggle(isOn: $prefs.pauseOnDisconnect) {
                        Label("Pause when Bluetooth disconnects", systemImage: "pause.circle")
                    }
                    Toggle(isOn: $prefs.autoResume) {
                        Label("Resume when it reconnects", systemImage: "play.circle")
                    }
                } header: {
                    Text("Car and Bluetooth")
                } footer: {
                    Text("Music stops when the car or speaker drops or you switch away from it, so it never carries on through the phone speaker, and picks up again when Bluetooth comes back. To make it start even when the app is fully closed, add an automation in the Shortcuts app: Automation, +, Bluetooth, choose your car, Run Immediately, then the action Resume music from Leith Songs.")
                }

                Section {
                    Toggle(isOn: $prefs.skipLearning) {
                        Label("Leave out songs I keep skipping", systemImage: "forward.end")
                    }
                } footer: {
                    Text("A song skipped three times or more, and more often than it was played, stays out of shuffles and the daily mix. Playing it yourself still works.")
                }

                Section("Library") {
                    NavigationLink { TidyView() } label: { Label("Tidy up songs", systemImage: "wand.and.stars") }
                    NavigationLink { MergeArtistsView() } label: {
                        HStack {
                            Label("Merge artist names", systemImage: "arrow.triangle.merge")
                            Spacer()
                            Text("\(lib.artistSuggestions.count)").foregroundStyle(.secondary)
                        }
                    }
                    NavigationLink { DuplicatesView() } label: {
                        HStack {
                            Label("Find duplicates", systemImage: "doc.on.doc")
                            Spacer()
                            Text("\(lib.duplicateGroups.count)").foregroundStyle(.secondary)
                        }
                    }
                    NavigationLink { RecapView() } label: { Label("Weekly recap", systemImage: "chart.line.uptrend.xyaxis") }
                }

                Section {
                    Button {
                        backupURL = lib.exportBackup()
                        if backupURL == nil { message = "Couldn't create the backup file." }
                    } label: {
                        Label("Create backup file", systemImage: "square.and.arrow.up.on.square")
                    }
                    if let url = backupURL {
                        ShareLink(item: url) {
                            Label("Save or share \(url.lastPathComponent)", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button { showRestore = true } label: {
                        Label("Restore from backup", systemImage: "arrow.counterclockwise")
                    }
                } header: {
                    Text("Backup")
                } footer: {
                    Text("Saves playlists, favorites, play counts and history. The audio files themselves are not in the backup.")
                }

                Section {
                    Text("Siri and the Shortcuts app can run: Daily mix, Shuffle all, Favorites, Resume music, and Play a playlist. The Home Screen and Lock Screen widget is in the widget gallery under Leith Songs.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Shortcuts")
                }
            }
            .navigationTitle("Sound and settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .fileImporter(isPresented: $showRestore, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result { message = lib.importBackup(from: url) }
            }
            .alert("Backup", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
    }
}

struct EqualizerView: View {
    @ObservedObject private var prefs = Prefs.shared

    var body: some View {
        Form {
            Section {
                Toggle("Equalizer", isOn: $prefs.eqOn)
            }
            Section("Presets") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Prefs.presets, id: \.name) { preset in
                            Button { prefs.usePreset(preset.name) } label: {
                                Text(preset.name)
                                    .font(.footnote.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(prefs.eqPreset == preset.name ? Theme.accent : Theme.card, in: Capsule())
                                    .foregroundStyle(prefs.eqPreset == preset.name ? Color.black : Color.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Section {
                ForEach(0..<5, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(Prefs.eqLabels[i]).font(.subheadline.weight(.medium))
                            Text(Prefs.eqFrequencies[i] >= 1000 ? "\(Int(Prefs.eqFrequencies[i] / 1000)) kHz" : "\(Int(Prefs.eqFrequencies[i])) Hz")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%+.1f dB", prefs.eqGains[i])).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { prefs.eqGains[i] },
                                set: { value in
                                    var gains = prefs.eqGains
                                    gains[i] = (value * 2).rounded() / 2
                                    if gains != prefs.eqGains {
                                        prefs.eqGains = gains
                                        prefs.eqPreset = "Custom"
                                    }
                                }
                            ),
                            in: -12...12
                        )
                    }
                }
            } header: {
                Text("Bands")
            } footer: {
                Text("When you boost a band, the overall level is lowered by the same amount so the sound stays clean. Turn the car volume up a little to compensate.")
            }
            .disabled(!prefs.eqOn)
        }
        .navigationTitle("Equalizer")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Tidy up

struct TidyView: View {
    @EnvironmentObject var lib: Library
    @State private var selected = Set<UUID>()
    @State private var query = ""
    @State private var askArtist = false
    @State private var askAlbum = false
    @State private var confirmDelete = false
    @State private var text = ""
    @State private var note: String?

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let songs = lib.songs
            .filter { q.isEmpty || $0.title.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q) }
            .sorted { ($0.artist.lowercased(), $0.title.lowercased()) < ($1.artist.lowercased(), $1.title.lowercased()) }
        let spellings = lib.artistSpellingGroups
        VStack(spacing: 0) {
            if !spellings.isEmpty {
                Button {
                    let n = lib.mergeArtistSpellings()
                    note = "Fixed the artist name on \(n) songs."
                } label: {
                    HStack {
                        Image(systemName: "arrow.triangle.merge")
                        Text("\(spellings.count) artists are written more than one way. Tap to merge them.")
                            .font(.footnote.weight(.semibold))
                            .multilineTextAlignment(.leading)
                        Spacer()
                    }
                    .padding(12)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            List(songs, selection: $selected) { song in
                SongRow(song: song).listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(.active))
        }
        .background(Theme.bg.ignoresSafeArea())
        .searchable(text: $query, prompt: "Search songs")
        .navigationTitle(selected.isEmpty ? "Tidy up" : "\(selected.count) selected")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(selected.count == songs.count && !songs.isEmpty ? "None" : "All") {
                    selected = selected.count == songs.count ? [] : Set(songs.map { $0.id })
                }
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button { text = ""; askArtist = true } label: { Label("Artist", systemImage: "music.mic") }
                Spacer()
                Button { text = ""; askAlbum = true } label: { Label("Album", systemImage: "square.stack") }
                Spacer()
                Menu {
                    Button("Add to favorites") { lib.setFavorite(selected, true) }
                    Button("Remove from favorites") { lib.setFavorite(selected, false) }
                    if !lib.playlists.isEmpty {
                        Divider()
                        ForEach(lib.playlists) { p in
                            Button("Add to \(p.name)") { lib.add(Array(selected), to: p.id) }
                        }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
                Spacer()
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
            }
        }
        .alert("Set artist for \(selected.count) songs", isPresented: $askArtist) {
            TextField("Artist", text: $text)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                lib.setArtist(selected, to: text)
                selected = []
            }
        }
        .alert("Set album for \(selected.count) songs", isPresented: $askAlbum) {
            TextField("Album", text: $text)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                lib.setAlbum(selected, to: text)
                selected = []
            }
        }
        .confirmationDialog("Delete \(selected.count) songs from this app?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                lib.deleteMany(selected)
                selected = []
            }
        }
        .alert("Done", isPresented: Binding(get: { note != nil }, set: { if !$0 { note = nil } })) {
            Button("OK") { note = nil }
        } message: {
            Text(note ?? "")
        }
    }
}

struct DuplicatesView: View {
    @EnvironmentObject var lib: Library

    var body: some View {
        let groups = lib.duplicateGroups
        Group {
            if groups.isEmpty {
                ContentUnavailableView("No duplicates", systemImage: "checkmark.circle", description: Text("No two songs share the same name, artist and length."))
            } else {
                List {
                    Section {
                        Button(role: .destructive) {
                            var extra = Set<UUID>()
                            for g in groups { for s in g.dropFirst() { extra.insert(s.id) } }
                            lib.deleteMany(extra)
                        } label: {
                            Label("Keep the oldest copy of each, delete the rest", systemImage: "trash")
                        }
                    }
                    ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                        Section("\(group[0].title) · \(group.count) copies") {
                            ForEach(group) { song in
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(song.fileName).font(.subheadline).lineLimit(1)
                                        Text("Added \(song.dateAdded.formatted(.dateTime.day().month(.abbreviated).year())) · \(song.playCount) plays · \(formatTime(song.duration))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button(role: .destructive) { lib.delete(song) } label: { Image(systemName: "trash") }
                                        .buttonStyle(.borderless)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Duplicates")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Recap

struct RecapView: View {
    @EnvironmentObject var lib: Library

    var body: some View {
        let r = lib.recap()
        let change = r.minutes - r.previousMinutes
        List {
            Section {
                HStack(spacing: 10) {
                    StatTile(value: r.minutes >= 120 ? String(format: "%.1f h", Double(r.minutes) / 60) : "\(r.minutes) min", label: "listened")
                    StatTile(value: "\(r.plays)", label: "plays")
                    StatTile(value: "\(r.newSongs)", label: "new songs")
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                if r.plays == 0 {
                    Text("Nothing played in the last 7 days yet. This fills in as you listen.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        if r.previousMinutes > 0 {
                            Label(change >= 0 ? "\(change) min more than the week before" : "\(-change) min less than the week before",
                                  systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                        }
                        if let day = r.bestDay {
                            Label("You listened most on \(day)", systemImage: "calendar")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            if !r.topSongs.isEmpty {
                Section("Top songs this week") {
                    let songs = r.topSongs.map { $0.song }
                    let counts = Dictionary(uniqueKeysWithValues: r.topSongs.map { ($0.song.id, $0.count) })
                    SongRows(songs: songs, detail: { "\(counts[$0.id] ?? 0) plays" })
                }
            }
            if !r.topArtists.isEmpty {
                Section("Top artists this week") {
                    ForEach(r.topArtists, id: \.name) { a in
                        HStack {
                            Text(a.name).font(.body.weight(.medium))
                            Spacer()
                            Text("\(a.count) plays").font(.caption).foregroundStyle(.secondary)
                        }
                        .listRowBackground(Color.clear)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("Last 7 days")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Smart playlists and daily mix

struct SmartListView: View {
    let kind: SmartList
    @EnvironmentObject var lib: Library

    var body: some View {
        let songs = lib.songs(for: kind)
        List {
            Section {
                Text(kind.subtitle).font(.footnote).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                PlayButtons(songs: songs)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if songs.isEmpty {
                Text("Nothing here yet.").foregroundStyle(.secondary).listRowBackground(Color.clear)
            }
            SongRows(songs: songs, detail: { song in
                switch kind {
                case .oftenSkipped: return "\(song.skipCount) skips"
                case .topMonth, .lateNight: return song.playCount > 0 ? "\(song.playCount) plays" : nil
                default: return nil
                }
            })
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct DailyMixView: View {
    @EnvironmentObject var lib: Library
    @State private var songs: [Song] = []

    var body: some View {
        List {
            Section {
                Text("Thirty songs for today: your favorites and most played, recent downloads, things you haven't heard in a while and what you usually play at this hour. It changes every day.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                PlayButtons(songs: songs)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if songs.isEmpty {
                Text("Add some songs first.").foregroundStyle(.secondary).listRowBackground(Color.clear)
            }
            SongRows(songs: songs)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.bg.ignoresSafeArea())
        .navigationTitle("Daily mix")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if songs.isEmpty { songs = lib.dailyMix() }
        }
    }
}

// MARK: - Merge artists

struct MergeArtistsView: View {
    @EnvironmentObject var lib: Library

    private func count(_ name: String) -> Int { lib.songs.filter { $0.artist == name }.count }

    var body: some View {
        let pairs = lib.artistSuggestions
        Group {
            if pairs.isEmpty {
                ContentUnavailableView("Nothing to merge", systemImage: "checkmark.circle",
                                       description: Text("Names that differ only by capitals, spaces or accents are merged for you. Close matches show up here to confirm."))
            } else {
                List {
                    Section {
                        Text("These look like the same artist written two ways. Pick the name to keep, or say they are different. Your choice also applies to songs you add later.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(pairs.enumerated()), id: \.offset) { _, pair in
                        Section {
                            Button { lib.mergeArtists(from: pair.b, into: pair.a) } label: {
                                Label("Keep \"\(pair.a)\" (\(count(pair.a)) songs)", systemImage: "checkmark.circle")
                            }
                            Button { lib.mergeArtists(from: pair.a, into: pair.b) } label: {
                                Label("Keep \"\(pair.b)\" (\(count(pair.b)) songs)", systemImage: "checkmark.circle")
                            }
                            Button(role: .destructive) { lib.markNotSame(pair.a, pair.b) } label: {
                                Label("Not the same artist", systemImage: "xmark.circle")
                            }
                        } header: {
                            Text("\(pair.a)  /  \(pair.b)")
                        }
                    }
                }
            }
        }
        .navigationTitle("Merge artist names")
        .navigationBarTitleDisplayMode(.inline)
    }
}
