import Foundation
import AVFoundation
import MediaPlayer
import UIKit

enum RepeatMode: Int {
    case off, all, one
}

final class Player: ObservableObject {
    static let shared = Player()

    @Published var current: Song?
    @Published var isPlaying = false
    @Published var time: Double = 0
    @Published var duration: Double = 0
    @Published var queue: [Song] = []
    @Published var index = 0
    @Published var shuffle = false
    @Published var repeatMode: RepeatMode = .off

    /// Set while the queue comes from a mood pick, so plays and skips teach that mood.
    var mood: Mood?

    private let av = AVPlayer()
    private var counted = false
    private var timeObserver: Any?
    private var observers: [NSObjectProtocol] = []

    private init() {
        timeObserver = av.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { t in
            Player.shared.tick(t.seconds)
        }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { _ in
            Player.shared.trackEnded()
        })
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            if type == .began {
                Player.shared.pause()
            } else if let opt = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt,
                      AVAudioSession.InterruptionOptions(rawValue: opt).contains(.shouldResume) {
                Player.shared.play()
            }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
            if reason == .oldDeviceUnavailable { Player.shared.pause() }
        })
        setupRemoteCommands()
    }

    // MARK: Queue

    func play(_ songs: [Song], startAt start: Int = 0, mood: Mood? = nil) {
        guard !songs.isEmpty else { return }
        self.mood = mood
        let first = songs[max(0, min(start, songs.count - 1))]
        if shuffle {
            var rest = songs.filter { $0.id != first.id }
            rest.shuffle()
            queue = [first] + rest
            index = 0
        } else {
            queue = songs
            index = max(0, min(start, songs.count - 1))
        }
        load()
    }

    func shufflePlay(_ songs: [Song], mood: Mood? = nil) {
        guard !songs.isEmpty else { return }
        shuffle = true
        self.mood = mood
        queue = songs.shuffled()
        index = 0
        load()
    }

    func playNext(_ song: Song) {
        if queue.isEmpty {
            play([song])
            return
        }
        queue.removeAll { $0.id == song.id && $0.id != current?.id }
        if let i = queue.firstIndex(where: { $0.id == current?.id }) { index = i }
        queue.insert(song, at: min(index + 1, queue.count))
    }

    func jump(to i: Int) {
        guard queue.indices.contains(i) else { return }
        index = i
        load()
    }

    func remove(_ song: Song) {
        let wasCurrent = current?.id == song.id
        queue.removeAll { $0.id == song.id }
        if wasCurrent {
            if queue.isEmpty {
                stop()
            } else {
                index = min(index, queue.count - 1)
                load()
            }
        } else if let c = current, let i = queue.firstIndex(where: { $0.id == c.id }) {
            index = i
        }
    }

    func toggleShuffle() {
        shuffle.toggle()
        guard let c = current, !queue.isEmpty else { return }
        if shuffle {
            var rest = queue.filter { $0.id != c.id }
            rest.shuffle()
            queue = [c] + rest
            index = 0
        }
    }

    func cycleRepeat() {
        repeatMode = RepeatMode(rawValue: (repeatMode.rawValue + 1) % 3) ?? .off
    }

    // MARK: Transport

    private func load() {
        guard queue.indices.contains(index) else { return }
        let song = queue[index]
        current = song
        counted = false
        time = 0
        duration = song.duration
        av.replaceCurrentItem(with: AVPlayerItem(url: Library.url(for: song)))
        play()
    }

    func play() {
        guard current != nil else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        av.play()
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        av.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func toggle() {
        if isPlaying { pause() } else { play() }
    }

    func stop() {
        av.pause()
        av.replaceCurrentItem(with: nil)
        current = nil
        isPlaying = false
        queue = []
        index = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func seek(to seconds: Double) {
        time = seconds
        av.seek(to: CMTime(seconds: seconds, preferredTimescale: 600)) { _ in
            DispatchQueue.main.async { Player.shared.updateNowPlaying() }
        }
    }

    func next(byUser: Bool = true) {
        guard !queue.isEmpty else { return }
        if byUser, !counted, let c = current, duration > 0, time < duration * 0.3 {
            Library.shared.registerSkip(c.id, mood: mood)
        }
        if index + 1 < queue.count {
            index += 1
            load()
        } else if repeatMode == .all || byUser {
            index = 0
            load()
        } else {
            pause()
            seek(to: 0)
        }
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if time > 3 || index == 0 {
            seek(to: 0)
        } else {
            index -= 1
            load()
        }
    }

    private func tick(_ seconds: Double) {
        guard seconds.isFinite else { return }
        time = seconds
        if let d = av.currentItem?.duration.seconds, d.isFinite, d > 0 { duration = d }
        if !counted, let c = current, duration > 0, time > duration * 0.5 {
            counted = true
            Library.shared.registerPlay(c.id, mood: mood)
        }
    }

    private func trackEnded() {
        if !counted, let c = current {
            counted = true
            Library.shared.registerPlay(c.id, mood: mood)
        }
        if repeatMode == .one {
            counted = false
            av.seek(to: .zero)
            av.play()
            updateNowPlaying()
        } else {
            next(byUser: false)
        }
    }

    // MARK: Lock screen and car controls

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { _ in Player.shared.play(); return .success }
        c.pauseCommand.addTarget { _ in Player.shared.pause(); return .success }
        c.togglePlayPauseCommand.addTarget { _ in Player.shared.toggle(); return .success }
        c.nextTrackCommand.addTarget { _ in Player.shared.next(); return .success }
        c.previousTrackCommand.addTarget { _ in Player.shared.previous(); return .success }
        c.changePlaybackPositionCommand.addTarget { event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Player.shared.seek(to: e.positionTime)
            return .success
        }
    }

    func updateNowPlaying() {
        guard let song = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPMediaItemPropertyAlbumTitle: song.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: av.currentTime().seconds.isFinite ? av.currentTime().seconds : 0,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let img = ArtCache.image(song.id) {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
