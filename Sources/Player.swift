import Foundation
import AVFoundation
import MediaPlayer
import UIKit
import SwiftUI
import WidgetKit

// MARK: - Settings

final class Prefs: ObservableObject {
    static let shared = Prefs()
    private static let d = UserDefaults.standard

    static let eqFrequencies: [Float] = [60, 250, 1000, 4000, 12000]
    static let eqLabels = ["Bass", "Low mid", "Mid", "Presence", "Treble"]
    static let presets: [(name: String, gains: [Double])] = [
        ("Flat", [0, 0, 0, 0, 0]),
        ("Bass boost", [6, 3.5, 0, 0, 1]),
        ("Vocal", [-2, 0, 3, 3.5, 1]),
        ("Treble", [0, 0, 0, 3, 5]),
        ("Car", [5, 2, 0, 2, 4]),
        ("Late night", [-3, -1, 1, 2, 0])
    ]

    @Published var eqOn: Bool { didSet { Prefs.d.set(eqOn, forKey: "eqOn"); Player.shared.applyEQ() } }
    @Published var eqGains: [Double] { didSet { Prefs.d.set(eqGains, forKey: "eqGains"); Player.shared.applyEQ() } }
    @Published var eqPreset: String { didSet { Prefs.d.set(eqPreset, forKey: "eqPreset") } }
    @Published var levelling: Bool { didSet { Prefs.d.set(levelling, forKey: "levelling"); Player.shared.applyLevelling() } }
    @Published var crossfade: Double { didSet { Prefs.d.set(crossfade, forKey: "crossfade") } }
    @Published var speed: Double { didSet { Prefs.d.set(speed, forKey: "speed"); Player.shared.applySpeed() } }
    @Published var autoResume: Bool { didSet { Prefs.d.set(autoResume, forKey: "autoResume") } }
    @Published var pauseOnDisconnect: Bool { didSet { Prefs.d.set(pauseOnDisconnect, forKey: "pauseOnDisconnect") } }
    @Published var skipLearning: Bool { didSet { Prefs.d.set(skipLearning, forKey: "skipLearning") } }

    private init() {
        let d = Prefs.d
        eqOn = d.object(forKey: "eqOn") as? Bool ?? false
        let gains = d.array(forKey: "eqGains") as? [Double] ?? []
        eqGains = gains.count == 5 ? gains : [0, 0, 0, 0, 0]
        eqPreset = d.string(forKey: "eqPreset") ?? "Flat"
        levelling = d.object(forKey: "levelling") as? Bool ?? true
        crossfade = d.object(forKey: "crossfade") as? Double ?? 0
        speed = d.object(forKey: "speed") as? Double ?? 1
        autoResume = d.object(forKey: "autoResume") as? Bool ?? true
        pauseOnDisconnect = d.object(forKey: "pauseOnDisconnect") as? Bool ?? true
        skipLearning = d.object(forKey: "skipLearning") as? Bool ?? true
    }

    func usePreset(_ name: String) {
        guard let p = Prefs.presets.first(where: { $0.name == name }) else { return }
        eqPreset = name
        eqGains = p.gains
        if name != "Flat" { eqOn = true }
    }
}

enum RepeatMode: Int {
    case off, all, one
}

/// One of the two players. Two are needed so one song can fade out while the next fades in.
final class Deck {
    let node = AVAudioPlayerNode()
    var file: AVAudioFile?
    var startFrame: AVAudioFramePosition = 0
    var lastFrame: AVAudioFramePosition = 0
    var token = 0
    var scheduled = false
    var gain: Float = 1
    var fade: Float = 1

    func applyVolume() { node.volume = max(0, min(1, gain * fade)) }
}

// MARK: - Player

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
    @Published var sleepUntil: Date?
    @Published var sleepAtTrackEnd = false
    @Published var outputName = "iPhone"
    @Published var onBluetooth = false

    /// Set while the queue comes from a mood pick, so plays and skips teach that mood.
    var mood: Mood?

    /// Songs skipped or swapped out since the current queue started. They stay out of this
    /// queue and out of random picks until you start a new queue or pick them yourself.
    private(set) var rejected = Set<UUID>()

    /// Cover sent to the lock screen and the car for songs that have no artwork of their own.
    static let defaultArt: UIImage = {
        let size = CGSize(width: 600, height: 600)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let colors = [UIColor(red: 1.0, green: 0.64, blue: 0.27, alpha: 1).cgColor,
                          UIColor(red: 1.0, green: 0.42, blue: 0.42, alpha: 1).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
            let config = UIImage.SymbolConfiguration(pointSize: 260, weight: .semibold)
            if let note = UIImage(systemName: "music.note", withConfiguration: config)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                let origin = CGPoint(x: (size.width - note.size.width) / 2, y: (size.height - note.size.height) / 2)
                note.draw(at: origin)
            }
        }
    }()

    private let engine = AVAudioEngine()
    private let mix = AVAudioMixerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 5)
    private let pitch = AVAudioUnitTimePitch()
    /// Makeup gain for volume levelling, followed by a limiter so raised songs can't distort.
    private let preamp = AVAudioUnitEQ(numberOfBands: 1)
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect,
        componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple,
        componentFlags: 0,
        componentFlagsMask: 0))
    private var prequeued: (index: Int, song: Song, file: AVAudioFile)?
    private var prequeueTried = false
    private var lastWidgetState = ""
    private let decks = [Deck(), Deck()]
    private var active = 0

    private var counted = false
    private var livePos: Double = 0
    private var liveDur: Double = 0
    private var tickCount = 0
    private var fading = false
    private var fadeStart = Date()
    private var fadeLength: Double = 0
    private var resumeOnBluetooth = false
    private var tickTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    private static let bluetoothPorts: [AVAudioSession.Port] = [.bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .carAudio]

    private init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)
        engine.attach(mix)
        engine.attach(eq)
        engine.attach(pitch)
        engine.attach(preamp)
        engine.attach(limiter)
        for d in decks { engine.attach(d.node) }
        engine.connect(mix, to: eq, format: format)
        engine.connect(eq, to: preamp, format: format)
        engine.connect(preamp, to: limiter, format: format)
        engine.connect(limiter, to: pitch, format: format)
        engine.connect(pitch, to: engine.mainMixerNode, format: format)
        preamp.bands.first?.bypass = true
        preamp.globalGain = Prefs.shared.levelling ? Player.makeup : 0
        for d in decks { engine.connect(d.node, to: mix, format: format) }
        applyEQ()
        applySpeed()

        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in Player.shared.tick() }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer

        let nc = NotificationCenter.default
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
            Player.shared.routeChanged(note)
        })
        observers.append(nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { _ in
            Player.shared.engineReset()
        })
        setupRemoteCommands()
        refreshRoute()
    }

    // MARK: Sound settings

    func applyEQ() {
        let prefs = Prefs.shared
        var top = 0.0
        for (i, band) in eq.bands.enumerated() where i < Prefs.eqFrequencies.count {
            band.filterType = i == 0 ? .lowShelf : (i == Prefs.eqFrequencies.count - 1 ? .highShelf : .parametric)
            band.frequency = Prefs.eqFrequencies[i]
            band.bandwidth = 1.2
            let g = i < prefs.eqGains.count ? prefs.eqGains[i] : 0
            band.gain = Float(g)
            band.bypass = false
            top = max(top, g)
        }
        // Pull the whole signal down by the biggest boost so a boosted band can't distort.
        eq.globalGain = Float(-top)
        eq.bypass = !prefs.eqOn
    }

    func applySpeed() {
        let s = Prefs.shared.speed
        pitch.rate = Float(s)
        pitch.bypass = abs(s - 1) < 0.01
        updateNowPlaying()
    }

    /// Extra level added after the per-song adjustment, so quiet songs can be raised, not only loud ones lowered.
    private static let makeup: Float = 6

    func applyLevelling() {
        preamp.globalGain = Prefs.shared.levelling ? Player.makeup : 0
        guard let song = current else { return }
        let fresh = Library.shared.song(song.id) ?? song
        decks[active].gain = levelGain(fresh)
        decks[active].applyVolume()
    }

    /// Every song is brought to the same average level: loud ones down by up to 12 dB,
    /// quiet ones up by up to 6 dB. The limiter after the makeup gain catches any peaks.
    private func levelGain(_ song: Song) -> Float {
        guard Prefs.shared.levelling else { return 1 }
        let change = song.loudness.map { max(-12, min(Double(Player.makeup), -14 - $0)) } ?? 0
        return Float(pow(10, (change - Double(Player.makeup)) / 20))
    }

    // MARK: Queue

    func play(_ songs: [Song], startAt start: Int = 0, mood: Mood? = nil) {
        guard !songs.isEmpty else { return }
        self.mood = mood
        rejected.removeAll()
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
        var pool = songs
        if Prefs.shared.skipLearning {
            let kept = songs.filter { !Library.isOftenSkipped($0) }
            if !kept.isEmpty { pool = kept }
        }
        guard !pool.isEmpty else { return }
        shuffle = true
        self.mood = mood
        rejected.removeAll()
        queue = pool.shuffled()
        index = 0
        load()
    }

    var upNext: Song? {
        if repeatMode == .one { return current }
        if index + 1 < queue.count { return queue[index + 1] }
        if repeatMode == .all, let first = queue.first { return first }
        return nil
    }

    var upcoming: [Song] {
        index + 1 < queue.count ? Array(queue[(index + 1)...]) : []
    }

    /// Puts a song right after the current one.
    func playNext(_ song: Song) {
        if queue.isEmpty || current == nil {
            play([song])
            return
        }
        finishFade()
        invalidatePrequeue()
        queue.removeAll { $0.id == song.id && $0.id != current?.id }
        if let i = queue.firstIndex(where: { $0.id == current?.id }) { index = i }
        if song.id == current?.id { return }
        queue.insert(song, at: min(index + 1, queue.count))
        saveState()
    }

    /// Swaps the song that was going to play next for another one. The song that was
    /// swapped out leaves the queue and doesn't come back on its own.
    func replaceNext(with song: Song) {
        guard current != nil, !queue.isEmpty else {
            play([song])
            return
        }
        if song.id == current?.id { return }
        finishFade()
        invalidatePrequeue()
        if let i = queue.firstIndex(where: { $0.id == current?.id }) { index = i }
        if index + 1 < queue.count, queue[index + 1].id != song.id {
            rejected.insert(queue[index + 1].id)
            queue.remove(at: index + 1)
        }
        rejected.remove(song.id)
        queue.removeAll { $0.id == song.id }
        if let i = queue.firstIndex(where: { $0.id == current?.id }) { index = i }
        queue.insert(song, at: min(index + 1, queue.count))
        saveState()
    }

    /// Picks a different next song at random from the whole library.
    func randomNext() {
        let skipOn = Prefs.shared.skipLearning
        let currentID = current?.id
        let nextID = upNext?.id
        var pool = Library.shared.songs.filter {
            $0.id != currentID && $0.id != nextID && !rejected.contains($0.id) && !(skipOn && Library.isOftenSkipped($0))
        }
        if pool.isEmpty {
            pool = Library.shared.songs.filter { $0.id != currentID && $0.id != nextID }
        }
        guard let pick = pool.randomElement() else { return }
        replaceNext(with: pick)
    }

    func moveUpcoming(from: IndexSet, to: Int) {
        guard index < queue.count else { return }
        finishFade()
        invalidatePrequeue()
        var up = upcoming
        up.move(fromOffsets: from, toOffset: to)
        queue = Array(queue[...index]) + up
        saveState()
    }

    func removeUpcoming(at offsets: IndexSet) {
        guard index < queue.count else { return }
        finishFade()
        invalidatePrequeue()
        var up = upcoming
        up.remove(atOffsets: offsets)
        queue = Array(queue[...index]) + up
        saveState()
    }

    func jumpToUpcoming(_ offset: Int) {
        let i = index + 1 + offset
        guard queue.indices.contains(i) else { return }
        index = i
        load()
    }

    func remove(_ song: Song) {
        let wasCurrent = current?.id == song.id
        finishFade()
        if !wasCurrent { invalidatePrequeue() }
        queue.removeAll { $0.id == song.id }
        if wasCurrent {
            if queue.isEmpty {
                stop()
            } else {
                index = min(index, queue.count - 1)
                load(autoplay: isPlaying)
            }
        } else if let c = current, let i = queue.firstIndex(where: { $0.id == c.id }) {
            index = i
        }
    }

    func toggleShuffle() {
        shuffle.toggle()
        guard let c = current, !queue.isEmpty, shuffle else { return }
        finishFade()
        invalidatePrequeue()
        var rest = queue.filter { $0.id != c.id }
        rest.shuffle()
        queue = [c] + rest
        index = 0
    }

    func cycleRepeat() {
        repeatMode = RepeatMode(rawValue: (repeatMode.rawValue + 1) % 3) ?? .off
        invalidatePrequeue()
    }

    // MARK: Engine plumbing

    private func startEngine() -> Bool {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        if engine.isRunning { return true }
        engine.prepare()
        do {
            try engine.start()
            return true
        } catch {
            return false
        }
    }

    private func halt(_ d: Deck) {
        d.token += 1
        d.node.stop()
        d.scheduled = false
        if d === decks[active] {
            prequeued = nil
            prequeueTried = false
        }
    }

    /// The next song may already be lined up behind the current one for a gapless join.
    /// If the queue changes, drop it by re-queuing the current song from where it is.
    private func invalidatePrequeue() {
        guard prequeued != nil else { return }
        if isPlaying {
            seek(to: livePos)
        } else {
            prequeued = nil
            prequeueTried = false
        }
    }

    /// Lines the next song up on the same player so it starts on the exact sample the current one ends.
    private func prequeueNext() {
        prequeueTried = true
        var target: Int?
        if index + 1 < queue.count {
            target = index + 1
        } else if repeatMode == .all, queue.count > 1 {
            target = 0
        }
        let d = decks[active]
        guard let nextIndex = target, let currentFile = d.file, d.scheduled else { return }
        let song = queue[nextIndex]
        guard let file = try? AVAudioFile(forReading: Library.url(for: song)), file.length > 0,
              file.processingFormat == currentFile.processingFormat else { return }
        let token = d.token
        d.node.scheduleSegment(file, startingFrame: 0, frameCount: AVAudioFrameCount(file.length), at: nil, completionCallbackType: .dataPlayedBack) { _ in
            DispatchQueue.main.async { Player.shared.deckFinished(d, token: token) }
        }
        prequeued = (nextIndex, song, file)
    }

    private func framePosition(_ d: Deck) -> AVAudioFramePosition {
        if d.node.isPlaying, let render = d.node.lastRenderTime, let pt = d.node.playerTime(forNodeTime: render) {
            d.lastFrame = max(max(0, d.startFrame), d.startFrame + pt.sampleTime)
        }
        return d.lastFrame
    }

    /// Opens the song on a deck and queues it from the given second. False if the file can't be read.
    private func prepare(_ d: Deck, song: Song, at seconds: Double) -> Bool {
        guard let file = try? AVAudioFile(forReading: Library.url(for: song)), file.length > 0 else { return false }
        halt(d)
        engine.disconnectNodeOutput(d.node)
        engine.connect(d.node, to: mix, format: file.processingFormat)
        d.file = file
        let frame = AVAudioFramePosition(max(0, seconds) * file.processingFormat.sampleRate)
        d.startFrame = max(0, min(frame, file.length - 1))
        d.lastFrame = d.startFrame
        d.gain = levelGain(Library.shared.song(song.id) ?? song)
        d.applyVolume()
        return schedule(d)
    }

    @discardableResult
    private func schedule(_ d: Deck) -> Bool {
        guard let file = d.file else { return false }
        let remaining = file.length - d.startFrame
        guard remaining > 0 else { return false }
        let token = d.token
        d.node.scheduleSegment(file, startingFrame: d.startFrame, frameCount: AVAudioFrameCount(remaining), at: nil, completionCallbackType: .dataPlayedBack) { _ in
            DispatchQueue.main.async { Player.shared.deckFinished(d, token: token) }
        }
        d.scheduled = true
        return true
    }

    private func deckFinished(_ d: Deck, token: Int) {
        guard d.token == token, d === decks[active], isPlaying else { return }
        if let pre = prequeued, queue.indices.contains(pre.index), queue[pre.index].id == pre.song.id {
            // Gapless handover: the next song is already playing on this deck.
            prequeued = nil
            prequeueTried = false
            if !counted, let c = current {
                Library.shared.registerPlay(c.id, mood: mood)
            }
            if let old = d.file { d.startFrame -= old.length }
            d.file = pre.file
            index = pre.index
            current = pre.song
            counted = false
            d.gain = levelGain(Library.shared.song(pre.song.id) ?? pre.song)
            d.applyVolume()
            time = 0
            livePos = 0
            duration = Double(pre.file.length) / pre.file.processingFormat.sampleRate
            liveDur = duration
            updateNowPlaying()
            saveState()
            return
        }
        d.scheduled = false
        trackEnded()
    }

    private func engineReset() {
        let was = isPlaying
        finishFade()
        let d = decks[active]
        let pos = max(0, d.lastFrame)
        halt(d)
        d.startFrame = pos
        if was {
            if schedule(d), startEngine() {
                d.node.play()
            } else {
                isPlaying = false
            }
        }
        refreshRoute()
        updateNowPlaying()
    }

    // MARK: Transport

    private func load(startAt seconds: Double = 0, autoplay: Bool = true, attempts: Int = 0) {
        guard queue.indices.contains(index) else { return }
        finishFade()
        let song = queue[index]
        let d = decks[active]
        current = song
        counted = false
        time = seconds
        livePos = seconds
        duration = song.duration
        liveDur = song.duration
        guard prepare(d, song: song, at: seconds) else {
            if attempts < queue.count, queue.count > 1 {
                index = (index + 1) % queue.count
                load(autoplay: autoplay, attempts: attempts + 1)
            } else {
                stop()
            }
            return
        }
        if let file = d.file {
            let dur = Double(file.length) / file.processingFormat.sampleRate
            duration = dur
            liveDur = dur
        }
        if autoplay {
            startPlayback()
        } else {
            halt(d)
            updateNowPlaying()
        }
        saveState()
    }

    private func startPlayback() {
        guard startEngine() else {
            isPlaying = false
            return
        }
        decks[active].node.play()
        isPlaying = true
        updateNowPlaying()
    }

    func play() {
        guard let song = current, !isPlaying else { return }
        let d = decks[active]
        if d.file == nil {
            guard prepare(d, song: song, at: time) else {
                next(byUser: false)
                return
            }
        } else if !d.scheduled {
            guard schedule(d) else {
                next(byUser: false)
                return
            }
        }
        startPlayback()
    }

    func pause() {
        guard isPlaying else { return }
        finishFade()
        let d = decks[active]
        let pos = framePosition(d)
        halt(d)
        d.startFrame = pos
        d.lastFrame = pos
        engine.pause()
        isPlaying = false
        if let file = d.file {
            time = Double(pos) / file.processingFormat.sampleRate
            livePos = time
        }
        resumeOnBluetooth = onBluetooth
        updateNowPlaying()
        saveState()
    }

    func toggle() {
        if isPlaying { pause() } else { play() }
    }

    func stop() {
        finishFade()
        for d in decks {
            halt(d)
            d.file = nil
        }
        engine.pause()
        current = nil
        isPlaying = false
        queue = []
        index = 0
        time = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        lastWidgetState = ""
        if SharedState.write(title: "", artist: "", playing: false) { WidgetCenter.shared.reloadAllTimelines() }
        saveState()
    }

    func seek(to seconds: Double) {
        finishFade()
        let d = decks[active]
        time = seconds
        livePos = seconds
        guard let file = d.file else { return }
        let frame = AVAudioFramePosition(max(0, seconds) * file.processingFormat.sampleRate)
        halt(d)
        d.startFrame = max(0, min(frame, file.length - 1))
        d.lastFrame = d.startFrame
        if isPlaying {
            if schedule(d), startEngine() {
                d.node.play()
            } else {
                isPlaying = false
            }
        }
        updateNowPlaying()
    }

    func next(byUser: Bool = true) {
        guard !queue.isEmpty else { return }
        if byUser, !counted, let c = current, liveDur > 0, livePos < liveDur * 0.5 {
            if livePos < liveDur * 0.3 { Library.shared.registerSkip(c.id, mood: mood) }
            // A skipped song leaves this queue, so it can't come round again until you pick it.
            if queue.count > 1, let i = queue.firstIndex(where: { $0.id == c.id }) {
                finishFade()
                rejected.insert(c.id)
                queue.remove(at: i)
                index = i < queue.count ? i : 0
                load()
                return
            }
        }
        if index + 1 < queue.count {
            index += 1
            load()
        } else if repeatMode == .all || byUser {
            index = 0
            load()
        } else {
            index = 0
            load(autoplay: false)
            isPlaying = false
            engine.pause()
            updateNowPlaying()
        }
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if livePos > 3 || index == 0 {
            seek(to: 0)
        } else {
            index -= 1
            load()
        }
    }

    private func trackEnded() {
        if !counted, let c = current {
            counted = true
            Library.shared.registerPlay(c.id, mood: mood)
        }
        if sleepAtTrackEnd {
            sleepAtTrackEnd = false
            let d = decks[active]
            halt(d)
            d.startFrame = 0
            d.lastFrame = 0
            engine.pause()
            isPlaying = false
            time = 0
            livePos = 0
            updateNowPlaying()
            return
        }
        if repeatMode == .one {
            counted = false
            seek(to: 0)
        } else {
            next(byUser: false)
        }
    }

    // MARK: Tick: position, play counting, sleep timer, crossfade

    private func tick() {
        guard isPlaying else { return }
        tickCount += 1
        let d = decks[active]
        if let file = d.file {
            let rate = file.processingFormat.sampleRate
            livePos = Double(framePosition(d)) / rate
            liveDur = Double(file.length) / rate
            if tickCount % 5 == 0 || abs(livePos - time) > 1.5 {
                time = min(livePos, liveDur)
                if abs(duration - liveDur) > 0.05 { duration = liveDur }
            }
        }
        if !counted, let c = current, liveDur > 0, livePos > liveDur * 0.5 {
            counted = true
            Library.shared.registerPlay(c.id, mood: mood)
        }
        if let until = sleepUntil, Date() >= until {
            sleepUntil = nil
            pause()
            return
        }
        if fading {
            let p = fadeLength > 0 ? min(1, Date().timeIntervalSince(fadeStart) / fadeLength) : 1
            decks[active].fade = Float(sin(p * Double.pi / 2))
            decks[1 - active].fade = Float(cos(p * Double.pi / 2))
            decks[active].applyVolume()
            decks[1 - active].applyVolume()
            if p >= 1 { finishFade() }
        } else {
            let fade = Prefs.shared.crossfade
            let speed = max(0.5, Prefs.shared.speed)
            if fade > 0.5, prequeued == nil, repeatMode != .one, !sleepAtTrackEnd, liveDur > fade * 3, livePos > fade,
               (liveDur - livePos) / speed <= fade {
                startFade(length: fade)
            } else if fade <= 0.5, prequeued == nil, !prequeueTried, repeatMode != .one, !sleepAtTrackEnd,
                      liveDur > 8, liveDur - livePos < 6 {
                prequeueNext()
            }
        }
        if tickCount % 50 == 0 { saveState() }
    }

    private func startFade(length: Double) {
        var target: Int?
        if index + 1 < queue.count {
            target = index + 1
        } else if repeatMode == .all, queue.count > 1 {
            target = 0
        }
        guard let nextIndex = target else { return }
        let song = queue[nextIndex]
        let incoming = decks[1 - active]
        incoming.fade = 0
        guard prepare(incoming, song: song, at: 0), engine.isRunning else {
            incoming.fade = 1
            halt(incoming)
            incoming.file = nil
            return
        }
        incoming.applyVolume()
        incoming.node.play()
        if !counted, let c = current {
            Library.shared.registerPlay(c.id, mood: mood)
        }
        active = 1 - active
        index = nextIndex
        current = song
        counted = false
        time = 0
        livePos = 0
        if let file = incoming.file {
            duration = Double(file.length) / file.processingFormat.sampleRate
            liveDur = duration
        }
        fading = true
        fadeStart = Date()
        fadeLength = length
        updateNowPlaying()
        saveState()
    }

    /// Ends a crossfade at once: the outgoing song stops and the current one is at full level.
    private func finishFade() {
        guard fading else { return }
        fading = false
        let old = decks[1 - active]
        halt(old)
        old.file = nil
        old.fade = 1
        decks[active].fade = 1
        decks[active].applyVolume()
    }

    // MARK: Sleep timer

    func setSleep(minutes: Int?) {
        sleepAtTrackEnd = false
        sleepUntil = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
    }

    func sleepAfterThisSong() {
        sleepUntil = nil
        sleepAtTrackEnd = true
        invalidatePrequeue()
    }

    // MARK: Bluetooth and routes

    private func isBluetooth(_ route: AVAudioSessionRouteDescription?) -> Bool {
        guard let route else { return false }
        return route.outputs.contains { Player.bluetoothPorts.contains($0.portType) }
    }

    private func refreshRoute() {
        let route = AVAudioSession.sharedInstance().currentRoute
        outputName = route.outputs.first?.portName ?? "iPhone"
        onBluetooth = isBluetooth(route)
    }

    private func routeChanged(_ note: Notification) {
        let previous = note.userInfo?[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription
        let wasBluetooth = isBluetooth(previous)
        let wasPlaying = isPlaying
        refreshRoute()
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        switch reason {
        case .oldDeviceUnavailable:
            // Bluetooth dropped or switched away, or headphones were unplugged: never carry on through the phone speaker.
            if wasPlaying, !wasBluetooth || Prefs.shared.pauseOnDisconnect {
                pause()
                resumeOnBluetooth = wasBluetooth
            }
        case .newDeviceAvailable:
            if onBluetooth, !isPlaying, current != nil, Prefs.shared.autoResume, resumeOnBluetooth {
                resumeOnBluetooth = false
                play()
            }
        default:
            break
        }
    }

    // MARK: Remember where we were

    func saveState() {
        let d = UserDefaults.standard
        d.set(queue.map { $0.id.uuidString }, forKey: "state.queue")
        d.set(index, forKey: "state.index")
        d.set(isPlaying ? livePos : time, forKey: "state.time")
    }

    /// Called at launch: brings back the last queue and position, paused.
    func restoreState() {
        guard current == nil else { return }
        let d = UserDefaults.standard
        let ids = (d.stringArray(forKey: "state.queue") ?? []).compactMap { UUID(uuidString: $0) }
        let songs = ids.compactMap { Library.shared.song($0) }
        guard !songs.isEmpty, songs.count == ids.count else { return }
        let i = d.integer(forKey: "state.index")
        guard songs.indices.contains(i) else { return }
        queue = songs
        index = i
        current = songs[i]
        duration = songs[i].duration
        liveDur = duration
        let t = d.double(forKey: "state.time")
        time = t < max(0, duration - 3) ? t : 0
        livePos = time
        updateNowPlaying()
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
        let fresh = Library.shared.song(song.id) ?? song
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: fresh.title,
            MPMediaItemPropertyArtist: fresh.artist,
            MPMediaItemPropertyAlbumTitle: fresh.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: isPlaying ? livePos : time,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Prefs.shared.speed : 0.0
        ]
        let img = ArtCache.image(song.id) ?? Player.defaultArt
        info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        publishWidgetState(title: fresh.title, artist: fresh.artist)
    }

    private func publishWidgetState(title: String, artist: String) {
        let key = "\(title)|\(artist)|\(isPlaying)"
        guard key != lastWidgetState else { return }
        lastWidgetState = key
        if SharedState.write(title: title, artist: artist, playing: isPlaying) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
