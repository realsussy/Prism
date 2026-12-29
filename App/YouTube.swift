import SwiftUI
import WebKit
import CryptoKit
import AuthenticationServices

struct Video: Identifiable, Hashable { let id: String; let title: String; let channel: String }
struct Playlist: Identifiable, Hashable { let id: String; let title: String }

private func keychain(_ value: String? = nil, delete: Bool = false) -> String? {
    var q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrAccount: "google-refresh"]
    if delete || value != nil { SecItemDelete(q as CFDictionary) }
    if let value { q[kSecValueData] = Data(value.utf8); SecItemAdd(q as CFDictionary, nil); return value }
    q[kSecReturnData] = true
    var out: AnyObject?
    guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
    return String(data: d, encoding: .utf8)
}

@MainActor @Observable final class YouTube {
    var signedIn = keychain() != nil
    var message = ""
    private var token: String?
    private var expiry = Date.distantPast
    private var clientID: String { (UserDefaults.standard.string(forKey: "clientID") ?? "").trimmingCharacters(in: .whitespaces) }
    private var key: String { (UserDefaults.standard.string(forKey: "apiKey") ?? "").trimmingCharacters(in: .whitespaces) }
    private var scheme: String { clientID.split(separator: ".").reversed().joined(separator: ".") }

    private func exchange(_ fields: [String: String]) async -> [String: Any] {
        var r = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        r.httpMethod = "POST"
        var c = URLComponents()
        c.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        r.httpBody = Data((c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        guard let (d, _) = try? await URLSession.shared.data(for: r),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        if let t = j["access_token"] as? String {
            token = t; expiry = .now + Double((j["expires_in"] as? Int ?? 3600) - 60)
        }
        return j
    }

    func signIn(_ web: WebAuthenticationSession) async {
        guard clientID.hasSuffix(".apps.googleusercontent.com") else { message = "Add your iOS client ID in settings."; return }
        let verifier = UUID().uuidString + UUID().uuidString
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let redirect = scheme + ":/oauth2redirect"
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = ["client_id": clientID, "redirect_uri": redirect, "response_type": "code",
            "scope": "https://www.googleapis.com/auth/youtube.readonly", "code_challenge": challenge,
            "code_challenge_method": "S256"].map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let back = try? await web.authenticate(using: c.url!, callbackURLScheme: scheme),
              let code = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value
        else { message = "Sign-in cancelled."; return }
        let j = await exchange(["client_id": clientID, "code": code, "code_verifier": verifier, "redirect_uri": redirect, "grant_type": "authorization_code"])
        if let refresh = j["refresh_token"] as? String { _ = keychain(refresh); signedIn = true; message = "" }
        else { message = "Sign-in failed." }
    }

    func signOut() { _ = keychain(delete: true); token = nil; signedIn = false }

    private func items(_ path: String, _ query: [String: String], pages: Int) async -> [[String: Any]] {
        if signedIn, token == nil || expiry < .now, let refresh = keychain() {
            let j = await exchange(["client_id": clientID, "refresh_token": refresh, "grant_type": "refresh_token"])
            if j["error"] as? String == "invalid_grant" { signOut(); message = "Please sign in again."; return [] }
        }
        var all: [[String: Any]] = []
        var page = ""
        for _ in 0..<pages {
            var q = query
            q["part"] = "snippet"; q["maxResults"] = "50"
            if !page.isEmpty { q["pageToken"] = page }
            if !signedIn { q["key"] = key }
            var c = URLComponents(string: "https://www.googleapis.com/youtube/v3/" + path)!
            c.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) }
            var r = URLRequest(url: c.url!)
            if signedIn, let token { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
            guard let (d, _) = try? await URLSession.shared.data(for: r),
                  let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { message = "No connection."; break }
            if let e = j["error"] as? [String: Any] { message = e["message"] as? String ?? "YouTube error"; break }
            message = ""
            all += j["items"] as? [[String: Any]] ?? []
            guard let next = j["nextPageToken"] as? String else { break }
            page = next
        }
        return all
    }

    private func video(_ item: [String: Any]) -> Video? {
        guard let s = item["snippet"] as? [String: Any], let title = s["title"] as? String else { return nil }
        let id = (s["resourceId"] as? [String: Any])?["videoId"] as? String
            ?? (item["id"] as? [String: Any])?["videoId"] as? String ?? item["id"] as? String
        guard let id else { return nil }
        let clean = title.replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&amp;", with: "&")
        return Video(id: id, title: clean, channel: s["videoOwnerChannelTitle"] as? String ?? s["channelTitle"] as? String ?? "")
    }
    func search(_ text: String) async -> [Video] { await items("search", ["q": text, "type": "video", "videoEmbeddable": "true"], pages: 1).compactMap(video) }
    func liked() async -> [Video] { await items("videos", ["myRating": "like"], pages: 10).compactMap(video) }
    func videos(in p: Playlist) async -> [Video] { await items("playlistItems", ["playlistId": p.id], pages: 10).compactMap(video) }
    func playlists() async -> [Playlist] {
        await items("playlists", ["mine": "true"], pages: 5).compactMap {
            guard let id = $0["id"] as? String, let t = ($0["snippet"] as? [String: Any])?["title"] as? String else { return nil }
            return Playlist(id: id, title: t)
        }
    }
}

struct Embed: UIViewRepresentable {
    let id: String
    let ended: () -> Void
    final class Coordinator: NSObject, WKScriptMessageHandler {
        var ended: () -> Void = {}
        var loaded = ""
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { ended() }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        c.userContentController.add(context.coordinator, name: "ended")
        return WKWebView(frame: .zero, configuration: c)
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.ended = ended
        guard context.coordinator.loaded != id else { return }
        context.coordinator.loaded = id
        view.loadHTMLString("""
        <meta name="viewport" content="width=device-width,initial-scale=1"><body style="margin:0;background:#000"><div id="p"></div>
        <script src="https://www.youtube.com/iframe_api"></script><script>
        function onYouTubeIframeAPIReady(){new YT.Player('p',{width:'100%',height:'100%',videoId:'\(id)',
        playerVars:{playsinline:1,autoplay:1,origin:'https://com.example.prism'},
        events:{onStateChange:e=>{if(e.data===0)webkit.messageHandlers.ended.postMessage(1)}}})}
        </script><style>iframe{width:100vw;height:100vh}</style>
        """, baseURL: URL(string: "https://com.example.prism"))
    }
}

struct Watch: View {
    let list: [Video]
    @State var index: Int
    var body: some View {
        VStack(spacing: 16) {
            Embed(id: list[index].id) { if index + 1 < list.count { index += 1 } }.aspectRatio(16/9, contentMode: .fit)
            Text(list[index].title).font(.headline).multilineTextAlignment(.center)
            Text(list[index].channel).foregroundStyle(.secondary)
            HStack {
                Button("Previous", systemImage: "backward.fill") { index -= 1 }.disabled(index == 0)
                Button("Next", systemImage: "forward.fill") { index += 1 }.disabled(index == list.count - 1)
            }.buttonStyle(.glass)
            Spacer()
        }.padding(.top, 24).presentationDragIndicator(.visible)
    }
}

struct Playing: Identifiable { let id = UUID(); let list: [Video]; let index: Int }

struct VideoRows: View {
    let videos: [Video]
    @Binding var playing: Playing?
    @Environment(Player.self) var player
    var body: some View {
        ForEach(Array(videos.enumerated()), id: \.offset) { i, v in
            Button { player.pause(); playing = Playing(list: videos, index: i) } label: {
                VStack(alignment: .leading) { Text(v.title); Text(v.channel).font(.caption).foregroundStyle(.secondary) }
            }.foregroundStyle(.primary)
        }
    }
}

struct Remote: View {
    let title: String
    let load: () async -> [Video]
    @State private var videos: [Video] = []
    @State private var playing: Playing?
    var body: some View {
        List { VideoRows(videos: videos, playing: $playing) }
            .navigationTitle(title).task { videos = await load() }
            .sheet(item: $playing) { Watch(list: $0.list, index: $0.index) }
    }
}

struct YouTubeSection: View {
    @Environment(YouTube.self) var yt
    @Environment(\.webAuthenticationSession) var web
    @State private var lists: [Playlist] = []
    var body: some View {
        Section("YouTube") {
            if !yt.message.isEmpty { Text(yt.message).font(.caption).foregroundStyle(.red) }
            if yt.signedIn {
                NavigationLink("Liked videos") { Remote(title: "Liked") { await yt.liked() } }
                ForEach(lists) { p in NavigationLink(p.title) { Remote(title: p.title) { await yt.videos(in: p) } } }
            } else {
                Button("Sign in with Google") { Task { await yt.signIn(web) } }
            }
        }
        .task(id: yt.signedIn) { lists = yt.signedIn ? await yt.playlists() : [] }
    }
}

struct Settings: View {
    @Environment(YouTube.self) var yt
    @AppStorage("apiKey") var apiKey = ""
    @AppStorage("clientID") var clientID = ""
    var body: some View {
        Form {
            SecureField("YouTube API key", text: $apiKey)
            TextField("Google iOS client ID", text: $clientID).textInputAutocapitalization(.never).autocorrectionDisabled()
            if yt.signedIn { Button("Sign out", role: .destructive) { yt.signOut() } }
        }
    }
}
