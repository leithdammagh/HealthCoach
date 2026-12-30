import SwiftUI
import UniformTypeIdentifiers
import AVKit
import PhotosUI

enum Theme {
    static let bg = Color(red: 0.05, green: 0.06, blue: 0.11)
    static let card = Color(red: 0.10, green: 0.12, blue: 0.19)
    static let accent = Color(red: 1.0, green: 0.64, blue: 0.27)
    static let accent2 = Color(red: 1.0, green: 0.42, blue: 0.42)
}

/// Sheets that any row can open.
final class UIState: ObservableObject {
    @Published var editing: Song?
    @Published var addingToPlaylist: Song?
    @Published var showImporter = false
    @Published var showPlayer = false
    @Published var showSettings = false
    @Published var showCar = false
}

/// Lets car mode turn sideways while the rest of the app stays upright.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientations: UIInterfaceOrientationMask = .portrait

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        AppDelegate.orientations
    }
}

enum Rotation {
    /// Sets which ways the screen may turn, and optionally turns it now.
    static func allow(_ mask: UIInterfaceOrientationMask, turnTo: UIInterfaceOrientationMask? = nil) {
        AppDelegate.orientations = mask
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        var controller = scene.keyWindow?.rootViewController
        while let current = controller {
            current.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = current.presentedViewController
        }
        if let turnTo {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: turnTo)) { _ in }
        }
    }
}

@main
struct OndaApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var library = Library.shared
    @StateObject private var player = Player.shared
    @StateObject private var ui = UIState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(ui)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { library.scan() }
                }
                .onAppear {
                    library.scan()
                    player.restoreState()
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var ui: UIState

    var body: some View {
        TabView {
            tab { SongsView() }
                .tabItem { Label("Songs", systemImage: "music.note.list") }
            tab { ArtistsView() }
                .tabItem { Label("Artists", systemImage: "music.mic") }
            tab { PlaylistsView() }
                .tabItem { Label("Playlists", systemImage: "rectangle.stack.fill") }
            tab { ForYouView() }
                .tabItem { Label("For you", systemImage: "sparkles") }
            tab { OnlineView() }
                .tabItem { Label("Online", systemImage: "globe") }
        }
        .fileImporter(isPresented: $ui.showImporter, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { lib.importFiles(urls) }
        }
        .sheet(isPresented: $ui.showPlayer) { NowPlayingView() }
        .sheet(isPresented: $ui.showSettings) { SettingsView() }
        .fullScreenCover(isPresented: $ui.showCar) { CarModeView() }
        .sheet(item: $ui.editing) { song in EditSongView(song: song) }
        .sheet(item: $ui.addingToPlaylist) { song in AddToPlaylistView(song: song) }
        .onOpenURL { url in lib.importFiles([url]) }
    }

    private func tab<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        NavigationStack {
            content()
                .background(Theme.bg.ignoresSafeArea())
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if player.current != nil {
                MiniPlayer()
            }
        }
    }
}

// MARK: - Shared pieces

struct ArtView: View {
    let song: Song
    let size: CGFloat
    @EnvironmentObject var lib: Library

    var body: some View {
        let _ = lib.artVersion
        Group {
            if let img = ArtCache.image(song.id) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Theme.accent.opacity(0.85), Theme.accent2.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.4, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.18, style: .continuous))
    }
}

struct SongRow: View {
    let song: Song
    var detail: String? = nil
    @EnvironmentObject var player: Player

    var body: some View {
        HStack(spacing: 12) {
            ArtView(song: song, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .foregroundStyle(player.current?.id == song.id ? Theme.accent : Color.primary)
                Text("\(song.artist) · \(formatTime(song.duration))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            if song.favorite {
                Image(systemName: "heart.fill").font(.caption).foregroundStyle(Theme.accent2)
            }
        }
        .contentShape(Rectangle())
    }
}

struct SongMenu: ViewModifier {
    let song: Song
    @EnvironmentObject var lib: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var ui: UIState
    @State private var confirmDelete = false

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button { player.playNext(song) } label: { Label("Play next", systemImage: "text.insert") }
                Button { lib.toggleFavorite(song.id) } label: {
                    Label(song.favorite ? "Remove from favorites" : "Add to favorites", systemImage: song.favorite ? "heart.slash" : "heart")
                }
                Button { ui.addingToPlaylist = song } label: { Label("Add to playlist", systemImage: "text.badge.plus") }
                Button { ui.editing = song } label: { Label("Edit name and artist", systemImage: "pencil") }
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete from phone", systemImage: "trash") }
            }
            .confirmationDialog("Delete \"\(song.title)\" from this app?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { lib.delete(song) }
            }
    }
}

extension View {
    func songMenu(_ song: Song) -> some View { modifier(SongMenu(song: song)) }
}

/// Rows for a list of songs. Tapping one plays the whole list from that song.
struct SongRows: View {
    let songs: [Song]
    var detail: ((Song) -> String?)? = nil
    var mood: Mood? = nil
    @EnvironmentObject var lib: Library
    @EnvironmentObject var player: Player

    var body: some View {
        ForEach(Array(songs.enumerated()), id: \.element.id) { i, song in
            Button {
                player.play(songs, startAt: i, mood: mood)
            } label: {
                SongRow(song: song, detail: detail?(song))
            }
            .buttonStyle(.plain)
            .songMenu(song)
            .swipeActions(edge: .leading) {
                Button { lib.toggleFavorite(song.id) } label: { Image(systemName: song.favorite ? "heart.slash" : "heart") }
                    .tint(Theme.accent2)
            }
            .listRowBackground(Color.clear)
        }
    }
}

struct PlayButtons: View {
    let songs: [Song]
    var mood: Mood? = nil
    @EnvironmentObject var player: Player

    var body: some View {
        HStack(spacing: 12) {
            Button {
                player.shuffle = false
                player.play(songs, mood: mood)
            } label: {
                Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(.black)
            Button {
                player.shufflePlay(songs, mood: mood)
            } label: {
                Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .disabled(songs.isEmpty)
    }
}

struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(Theme.accent)
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

// MARK: - Mini player

struct MiniPlayer: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var ui: UIState

    var body: some View {
        if let song = player.current {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    Rectangle()
                        .fill(Theme.accent)
                        .frame(width: geo.size.width * CGFloat(player.duration > 0 ? min(1, player.time / player.duration) : 0))
                }
                .frame(height: 2)
                HStack(spacing: 12) {
                    ArtView(song: song, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button { player.toggle() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title2).frame(width: 40, height: 40)
                    }
                    Button { player.next() } label: {
                        Image(systemName: "forward.fill").font(.title3).frame(width: 40, height: 40)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .background(Theme.card)
            .contentShape(Rectangle())
            .onTapGesture { ui.showPlayer = true }
        }
    }
}

// MARK: - Now playing

struct NowPlayingView: View {
    @EnvironmentObject var lib: Library
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @State private var dragging = false
    @State private var dragValue: Double = 0
    @State private var showQueue = false
    @State private var showSettings = false
    @EnvironmentObject var ui: UIState

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.card, Theme.bg], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            if let song = player.current {
                let fav = lib.song(song.id)?.favorite ?? false
                VStack(spacing: 22) {
                    HStack {
                        Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title3.weight(.semibold)) }
                        Spacer()
                        if let mood = player.mood {
                            Label(mood.title, systemImage: mood.icon).font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                        }
                        Spacer()
                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { ui.showCar = true }
                        } label: { Image(systemName: "car.fill").font(.title3) }
                        Button { showSettings = true } label: { Image(systemName: "slider.horizontal.3").font(.title3) }
                            .padding(.horizontal, 10)
                        RoutePicker().frame(width: 30, height: 30)
                    }
                    .foregroundStyle(.white)
                    Spacer(minLength: 0)
                    ArtView(song: song, size: 290)
                        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                        .scaleEffect(player.isPlaying ? 1 : 0.92)
                        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: player.isPlaying)
                    Spacer(minLength: 0)
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(song.title).font(.title2.weight(.bold)).lineLimit(2)
                            Text(song.artist).font(.body).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Button { lib.toggleFavorite(song.id) } label: {
                            Image(systemName: fav ? "heart.fill" : "heart").font(.title2).foregroundStyle(fav ? Theme.accent2 : .white)
                        }
                    }
                    VStack(spacing: 4) {
                        Slider(
                            value: Binding(get: { dragging ? dragValue : player.time }, set: { dragValue = $0 }),
                            in: 0...max(player.duration, 1),
                            onEditingChanged: { editing in
                                if editing { dragValue = player.time }
                                dragging = editing
                                if !editing { player.seek(to: dragValue) }
                            }
                        )
                        HStack {
                            Text(formatTime(dragging ? dragValue : player.time))
                            Spacer()
                            Text(formatTime(player.duration))
                        }
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                    HStack {
                        Button { player.toggleShuffle() } label: {
                            Image(systemName: "shuffle").font(.title3).foregroundStyle(player.shuffle ? Theme.accent : .white.opacity(0.7))
                        }
                        Spacer()
                        Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 30)) }
                        Spacer()
                        Button { player.toggle() } label: {
                            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 76)).foregroundStyle(Theme.accent)
                        }
                        Spacer()
                        Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 30)) }
                        Spacer()
                        Button { player.cycleRepeat() } label: {
                            Image(systemName: player.repeatMode == .one ? "repeat.1" : "repeat").font(.title3)
                                .foregroundStyle(player.repeatMode == .off ? .white.opacity(0.7) : Theme.accent)
                        }
                    }
                    .foregroundStyle(.white)
                    Button { showQueue = true } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "list.bullet")
                            if let next = player.upNext {
                                Text("Next: \(next.title)").lineLimit(1)
                            } else {
                                Text("Nothing queued next")
                            }
                            if player.sleepUntil != nil || player.sleepAtTrackEnd {
                                Image(systemName: "moon.zzz.fill").foregroundStyle(Theme.accent)
                            }
                        }
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.08), in: Capsule())
                    }
                    .foregroundStyle(.white.opacity(0.85))
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 18)
            } else {
                Text("Nothing playing").foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showQueue) { QueueView() }
        .background(
            Color.clear.sheet(isPresented: $showSettings) { SettingsView() }
        )
    }
}

struct QueueView: View {
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @State private var showPicker = false

    var body: some View {
        NavigationStack {
            List {
                if let song = player.current {
                    Section("Now playing") {
                        SongRow(song: song).listRowBackground(Theme.card)
                    }
                }
                Section {
                    if player.upcoming.isEmpty {
                        Text("Nothing queued. Tap + to choose what plays next.")
                            .foregroundStyle(.secondary)
                            .listRowBackground(Color.clear)
                    }
                    ForEach(Array(player.upcoming.enumerated()), id: \.element.id) { i, song in
                        Button { player.jumpToUpcoming(i) } label: { SongRow(song: song) }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                    }
                    .onMove { player.moveUpcoming(from: $0, to: $1) }
                    .onDelete { player.removeUpcoming(at: $0) }
                } header: {
                    Text("Up next")
                } footer: {
                    Text("Swipe a song left to remove it. Tap Edit to drag songs into a new order.")
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showPicker = true } label: { Image(systemName: "plus") }
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showPicker) { NextPickerView() }
        }
    }
}

// MARK: - Sheets

struct EditSongView: View {
    let song: Song
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""
    @State private var photo: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        ArtView(song: song, size: 64)
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label("Choose cover from Photos", systemImage: "photo")
                        }
                    }
                }
                Section("Name") { TextField("Song name", text: $title) }
                Section("Artist") { TextField("Artist", text: $artist) }
                Section("Album") { TextField("Album (optional)", text: $album) }
                Section {
                    Text("File: \(song.fileName)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Edit song")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        lib.updateInfo(song.id, title: title.trimmingCharacters(in: .whitespaces), artist: artist.trimmingCharacters(in: .whitespaces), album: album.trimmingCharacters(in: .whitespaces))
                        dismiss()
                    }
                }
            }
            .onAppear {
                title = song.title
                artist = song.artist
                album = song.album
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                let id = song.id
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        await MainActor.run { Library.shared.setArtwork(data, for: id) }
                    }
                }
            }
        }
    }
}

struct AddToPlaylistView: View {
    let song: Song
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section("New playlist") {
                    HStack {
                        TextField("Playlist name", text: $newName)
                        Button("Create") {
                            let id = lib.createPlaylist(newName)
                            lib.add([song.id], to: id)
                            dismiss()
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section("Your playlists") {
                    if lib.playlists.isEmpty {
                        Text("No playlists yet").foregroundStyle(.secondary)
                    }
                    ForEach(lib.playlists) { p in
                        Button {
                            lib.add([song.id], to: p.id)
                            dismiss()
                        } label: {
                            HStack {
                                Text(p.name)
                                Spacer()
                                if p.songIDs.contains(song.id) { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
            .navigationTitle("Add to playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } } }
        }
    }
}
