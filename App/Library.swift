import SwiftUI
import AVFoundation

struct Track: Codable, Identifiable {
    var id = UUID()
    var file: String
    var title: String
    var artist = ""
    var album = ""
    var info = ""
    var art: Data?
    var synced: String?
    var plain: String?
}

private struct ITunes: Decodable {
    struct Song: Decodable {
        let artistName: String?, collectionName: String?, artworkUrl100: String?, primaryGenreName: String?, releaseDate: String?
    }
    let results: [Song]
}
private struct Lyric: Decodable { let syncedLyrics: String?, plainLyrics: String? }

@MainActor @Observable final class Library {
    var tracks: [Track] = []
    var mixes: [Mix] = []
    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var index: URL { docs.appendingPathComponent("library.json") }

    private var mixFile: URL { docs.appendingPathComponent("mixes.json") }
    func saveMixes() { try? JSONEncoder().encode(mixes).write(to: mixFile, options: .atomic) }

    init() {
        if let d = try? Data(contentsOf: mixFile), let m = try? JSONDecoder().decode([Mix].self, from: d) { mixes = m }
        if let d = try? Data(contentsOf: index), let t = try? JSONDecoder().decode([Track].self, from: d) { tracks = t }
    }
    func save() { try? JSONEncoder().encode(tracks).write(to: index, options: .atomic) }
    func track(_ id: UUID?) -> Track? { tracks.first { $0.id == id } }
    func url(_ t: Track) -> URL { docs.appendingPathComponent(t.file) }

    func add(_ urls: [URL]) async {
        for source in urls {
            let access = source.startAccessingSecurityScopedResource()
            defer { if access { source.stopAccessingSecurityScopedResource() } }
            let name = UUID().uuidString + "." + source.pathExtension
            guard (try? FileManager.default.copyItem(at: source, to: docs.appendingPathComponent(name))) != nil else { continue }
            var t = Track(file: name, title: source.deletingPathExtension().lastPathComponent)
            let parts = t.title.components(separatedBy: " - ")
            if parts.count > 1 { t.artist = parts[0]; t.title = parts.dropFirst().joined(separator: " - ") }
            let meta = (try? await AVURLAsset(url: url(t)).load(.commonMetadata)) ?? []
            for item in meta {
                switch item.commonKey {
                case .commonKeyTitle?: t.title = (try? await item.load(.stringValue)) ?? t.title
                case .commonKeyArtist?: t.artist = (try? await item.load(.stringValue)) ?? t.artist
                case .commonKeyAlbumName?: t.album = (try? await item.load(.stringValue)) ?? ""
                case .commonKeyArtwork?: t.art = try? await item.load(.dataValue)
                default: break
                }
            }
            tracks.append(t); save()
            await lookup(t.id)
        }
    }

    private func get<T: Decodable>(_ base: String, _ query: [String: String]) async -> T? {
        var c = URLComponents(string: base)!
        c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let (data, _) = try? await URLSession.shared.data(from: c.url!) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    func lookup(_ id: UUID) async {
        guard var t = track(id) else { return }
        let found: ITunes? = await get("https://itunes.apple.com/search", ["term": "\(t.artist) \(t.title)", "entity": "song", "limit": "1"])
        if let s = found?.results.first {
            if t.artist.isEmpty { t.artist = s.artistName ?? "" }
            if t.album.isEmpty { t.album = s.collectionName ?? "" }
            t.info = [s.primaryGenreName, s.releaseDate.map { String($0.prefix(4)) }].compactMap { $0 }.joined(separator: " · ")
            if t.art == nil, let a = s.artworkUrl100, let u = URL(string: a.replacingOccurrences(of: "100x100", with: "600x600")) {
                t.art = try? await URLSession.shared.data(from: u).0
            }
        }
        let lyrics: [Lyric]? = await get("https://lrclib.net/api/search", ["track_name": t.title, "artist_name": t.artist])
        let best = lyrics?.first { $0.syncedLyrics != nil } ?? lyrics?.first
        t.synced = best?.syncedLyrics
        t.plain = best?.plainLyrics
        if let i = tracks.firstIndex(where: { $0.id == id }) { tracks[i] = t; save() }
    }

    func delete(_ t: Track) {
        try? FileManager.default.removeItem(at: url(t))
        tracks.removeAll { $0.id == t.id }; save()
    }
}
