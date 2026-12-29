import SwiftUI
import WebKit

/// Holds the web page for the Online tab so it survives switching tabs.
final class WebModel: NSObject, ObservableObject, WKNavigationDelegate {
    let view: WKWebView
    @Published var canGoBack = false
    @Published var loading = false
    @Published var problem: String?
    @Published var hasPage = false

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        view = WKWebView(frame: .zero, configuration: config)
        super.init()
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.isOpaque = false
        view.backgroundColor = .black
    }

    func load(_ url: URL) {
        problem = nil
        hasPage = true
        view.load(URLRequest(url: url))
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = true
        problem = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        canGoBack = webView.canGoBack
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    private func failed(_ error: Error) {
        loading = false
        canGoBack = view.canGoBack
        if (error as NSError).code == NSURLErrorCancelled { return }
        problem = error.localizedDescription
    }
}

struct WebContainer: UIViewRepresentable {
    let model: WebModel
    func makeUIView(context: Context) -> WKWebView { model.view }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct OnlineView: View {
    @EnvironmentObject var player: Player
    @StateObject private var web = WebModel()
    @State private var query = ""
    @FocusState private var typing: Bool

    private var cleanQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Song or artist", text: $query)
                        .focused($typing)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .onSubmit { searchYouTube() }
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack(spacing: 10) {
                    Button { searchYouTube() } label: {
                        Label("YouTube", systemImage: "play.rectangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(.black)
                    }
                    Button { openSpotify() } label: {
                        Label("Open in Spotify", systemImage: "arrow.up.forward.app.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(.white)
                    }
                }
                .buttonStyle(.plain)
                .disabled(cleanQuery.isEmpty)
                .opacity(cleanQuery.isEmpty ? 0.5 : 1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if web.hasPage {
                HStack(spacing: 18) {
                    Button { web.view.goBack() } label: { Image(systemName: "chevron.backward") }
                        .disabled(!web.canGoBack)
                    Button { web.view.reload() } label: { Image(systemName: "arrow.clockwise") }
                    if web.loading { ProgressView().controlSize(.small) }
                    Spacer()
                    Text("Playing from YouTube").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
                if let problem = web.problem {
                    ContentUnavailableView {
                        Label("Can't reach YouTube", systemImage: "wifi.slash")
                    } description: {
                        Text(problem)
                    } actions: {
                        Button("Try again") { web.view.reload() }
                    }
                } else {
                    WebContainer(model: web)
                }
            } else {
                ContentUnavailableView {
                    Label("Search online", systemImage: "globe")
                } description: {
                    Text("Needs an internet connection. YouTube plays here in its own player, so it has YouTube's ads and stops when the phone locks unless you have YouTube Premium. Spotify opens the song in the Spotify app. Your own songs, the equalizer and the queue are not used for online playback.")
                }
            }
        }
        .navigationTitle("Online")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func searchYouTube() {
        let q = cleanQuery
        guard !q.isEmpty else { return }
        typing = false
        var parts = URLComponents(string: "https://m.youtube.com/results")
        parts?.queryItems = [URLQueryItem(name: "search_query", value: q)]
        guard let url = parts?.url else { return }
        // Two things playing at once would be noise: stop the local player first.
        player.pause()
        web.load(url)
    }

    private func openSpotify() {
        let q = cleanQuery
        guard !q.isEmpty else { return }
        typing = false
        let encoded = q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? q
        guard let app = URL(string: "spotify:search:\(encoded)"),
              let site = URL(string: "https://open.spotify.com/search/\(encoded)") else { return }
        player.pause()
        UIApplication.shared.open(app, options: [:]) { opened in
            if !opened { UIApplication.shared.open(site) }
        }
    }
}
