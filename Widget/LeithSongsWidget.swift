import WidgetKit
import SwiftUI
import AppIntents

struct NowEntry: TimelineEntry {
    let date: Date
    let title: String
    let artist: String
    let playing: Bool
    let known: Bool
}

struct NowProvider: TimelineProvider {
    private func current() -> NowEntry {
        if let s = SharedState.read(), !s.title.isEmpty {
            return NowEntry(date: Date(), title: s.title, artist: s.artist, playing: s.playing, known: true)
        }
        return NowEntry(date: Date(), title: "Leith Songs", artist: "Tap play to start", playing: false, known: false)
    }

    func placeholder(in context: Context) -> NowEntry {
        NowEntry(date: Date(), title: "Song name", artist: "Artist", playing: true, known: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (NowEntry) -> Void) {
        completion(current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowEntry>) -> Void) {
        completion(Timeline(entries: [current()], policy: .never))
    }
}

struct NowWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NowEntry

    private let accent = Color(red: 1.0, green: 0.64, blue: 0.27)

    private var playIcon: String {
        entry.known ? (entry.playing ? "pause.fill" : "play.fill") : "playpause.fill"
    }

    var body: some View {
        switch family {
        case .accessoryRectangular:
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.title).font(.headline).lineLimit(1)
                    Text(entry.artist).font(.caption).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button(intent: TogglePlaybackIntent()) { Image(systemName: playIcon).font(.title3) }
                    .buttonStyle(.plain)
                Button(intent: NextTrackIntent()) { Image(systemName: "forward.fill").font(.body) }
                    .buttonStyle(.plain)
            }
        case .systemMedium:
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Image(systemName: "waveform").font(.title3).foregroundStyle(accent)
                    Spacer(minLength: 0)
                    Text(entry.title).font(.headline).foregroundStyle(.white).lineLimit(2)
                    Text(entry.artist).font(.subheadline).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    control("backward.fill", PreviousTrackIntent(), big: false)
                    control(playIcon, TogglePlaybackIntent(), big: true)
                    control("forward.fill", NextTrackIntent(), big: false)
                }
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "waveform").font(.title3).foregroundStyle(accent)
                Text(entry.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
                Text(entry.artist).font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    control(playIcon, TogglePlaybackIntent(), big: true)
                    control("forward.fill", NextTrackIntent(), big: false)
                }
            }
        }
    }

    private func control<I: AppIntent>(_ icon: String, _ intent: I, big: Bool) -> some View {
        Button(intent: intent) {
            Image(systemName: icon)
                .font(.system(size: big ? 20 : 15, weight: .bold))
                .foregroundStyle(big ? Color.black : Color.white)
                .frame(width: big ? 48 : 38, height: big ? 48 : 38)
                .background(big ? accent : Color.white.opacity(0.14), in: Circle())
        }
        .buttonStyle(.plain)
    }
}

struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LeithSongsNowPlaying", provider: NowProvider()) { entry in
            NowWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    Color(red: 0.05, green: 0.06, blue: 0.11)
                }
        }
        .configurationDisplayName("Leith Songs")
        .description("Play, pause and skip from your Home Screen or Lock Screen.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

@main
struct LeithSongsWidgets: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
    }
}
