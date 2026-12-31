import SwiftUI

@main struct PrismApp: App {
    @State private var library = Library()
    @State private var player = Player()
    @State private var youtube = YouTube()
    var body: some Scene { WindowGroup { Root().environment(library).environment(player).environment(youtube).tint(.pink) } }
}

struct Root: View {
    @Environment(Player.self) var player
    @State private var open = false
    @State private var query = ""
    var body: some View {
        TabView {
            Tab("Home", systemImage: "house") { Songs(query: "") }
            Tab(role: .search) {
                Songs(query: query, isSearch: true).searchable(text: $query, prompt: "Songs and YouTube")
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            HStack {
                Button { open = true } label: {
                    Text(player.current?.title ?? "Not playing").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("Play or pause", systemImage: player.playing ? "pause.fill" : "play.fill") { player.toggle() }.labelStyle(.iconOnly)
            }.padding(.horizontal).buttonStyle(.plain)
        }
        .sheet(isPresented: $open) { NowPlaying() }
    }
}

struct Art: View {
    let data: Data?
    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) { Image(uiImage: image).resizable() }
            else { Image(systemName: "music.note").resizable().scaledToFit().padding(12).foregroundStyle(.secondary) }
        }.aspectRatio(1, contentMode: .fit).clipShape(.rect(cornerRadius: 12))
    }
}

struct Songs: View {
    let query: String
    var isSearch = false
    @Environment(YouTube.self) var yt
    @State private var results: [Video] = []
    @State private var playing: Playing?
    @State private var settings = false
    @Environment(Library.self) var library
    @Environment(Player.self) var player
    @State private var importing = false
    @State private var editing: Track?
    var shown: [Track] { library.tracks.filter { query.isEmpty || "\($0.title) \($0.artist) \($0.album)".localizedCaseInsensitiveContains(query) } }
    var body: some View {
        NavigationStack {
            List {
                if !isSearch { MixSection(); YouTubeSection() }
                Section("On this iPhone") {
                ForEach(shown) { t in
                Button { player.play(t, in: shown) { library.url($0) } } label: {
                    HStack {
                        Art(data: t.art).frame(width: 50)
                        VStack(alignment: .leading) { Text(t.title); Text(t.artist).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                .foregroundStyle(.primary)
                .swipeActions {
                    Button("Delete", role: .destructive) { library.delete(t) }
                    Button("Fix info") { editing = t }
                }
                }
                }
                if isSearch && !results.isEmpty {
                    Section("YouTube") { VideoRows(videos: results, playing: $playing) }
                }
                if isSearch && !yt.message.isEmpty { Text(yt.message).foregroundStyle(.red) }
            }
            .onSubmit(of: .search) { Task { results = await yt.search(query) } }
            .onChange(of: query) { results = [] }
            .sheet(item: $playing) { Watch(list: $0.list, index: $0.index) }
            .sheet(isPresented: $settings) { Settings() }
            .navigationTitle(isSearch ? "Search" : "Home")
            .toolbar {
                Button("Settings", systemImage: "gear") { settings = true }
                Button("Import", systemImage: "plus") { importing = true }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.audio], allowsMultipleSelection: true) { r in
                if let urls = try? r.get() { Task { await library.add(urls) } }
            }
            .sheet(item: $editing) { Editor(track: $0) }
        }
    }
}

struct Editor: View {
    @State var track: Track
    @Environment(Library.self) var library
    @Environment(\.dismiss) var dismiss
    var body: some View {
        Form {
            TextField("Title", text: $track.title)
            TextField("Artist", text: $track.artist)
            Button("Save and search again") {
                if let i = library.tracks.firstIndex(where: { $0.id == track.id }) {
                    track.art = nil; track.album = ""
                    library.tracks[i] = track; library.save()
                    Task { await library.lookup(track.id) }
                }
                dismiss()
            }
        }
    }
}

struct NowPlaying: View {
    @Environment(Library.self) var library
    @Environment(Player.self) var player
    @State private var showLyrics = false
    var body: some View {
        let t = library.track(player.current?.id)
        VStack(spacing: 20) {
            if showLyrics, let t { Lyrics(track: t) } else { Spacer(); Art(data: t?.art).padding(); Spacer() }
            Text(t?.title ?? "Not playing").font(.title2.bold())
            Text([t?.artist, t?.album, t?.info].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Slider(value: Binding(get: { player.time }, set: { player.seek($0) }), in: 0...max(player.duration, 1))
            GlassEffectContainer {
                HStack(spacing: 16) {
                    button("Shuffle", "shuffle") { player.shuffle() }
                    button("Previous", "backward.fill") { player.skip(-1) }
                    button("Play or pause", player.playing ? "pause.fill" : "play.fill") { player.toggle() }
                    button("Next", "forward.fill") { player.skip(1) }
                    button("Lyrics", "quote.bubble") { showLyrics.toggle() }
                }
            }
        }
        .padding()
        .presentationDragIndicator(.visible)
    }
    func button(_ name: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 28, height: 32) }.buttonStyle(.glass).accessibilityLabel(name)
    }
}

struct Lyrics: View {
    let track: Track
    @Environment(Player.self) var player
    var lines: [(Double, String)] {
        (track.synced ?? "").split(separator: "\n").compactMap { line in
            let p = line.dropFirst().split(separator: "]", maxSplits: 1, omittingEmptySubsequences: false)
            let c = p.first?.split(separator: ":") ?? []
            guard p.count == 2, c.count == 2, let m = Double(c[0]), let s = Double(c[1]) else { return nil }
            return (m * 60 + s, p[1].trimmingCharacters(in: .whitespaces))
        }
    }
    var body: some View {
        let all = lines
        let now = all.lastIndex { $0.0 <= player.time }
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if all.isEmpty { Text(track.plain ?? "No lyrics found") }
                    ForEach(all.indices, id: \.self) { i in
                        Text(all[i].1).font(.title3.bold()).opacity(i == now ? 1 : 0.35).id(i)
                            .onTapGesture { player.seek(all[i].0) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: now) { _, n in if let n { withAnimation { proxy.scrollTo(n, anchor: .center) } } }
        }
    }
}
