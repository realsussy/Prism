import SwiftUI

struct Mix: Codable, Identifiable {
    var id = UUID()
    var name: String
    var songs: [UUID] = []
    var blends: [UUID: Double] = [:]   // seconds to blend out of a song
}

struct MixSection: View {
    @Environment(Library.self) var library
    @State private var naming = false
    @State private var name = ""
    var body: some View {
        Section("Playlists") {
            ForEach(library.mixes) { m in NavigationLink(m.name) { MixView(id: m.id) } }
                .onDelete { library.mixes.remove(atOffsets: $0); library.saveMixes() }
            Button("New playlist", systemImage: "plus") { name = ""; naming = true }
        }
        .alert("New playlist", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Create") { library.mixes.append(Mix(name: name.isEmpty ? "Playlist" : name)); library.saveMixes() }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct MixView: View {
    let id: UUID
    @Environment(Library.self) var library
    @Environment(Player.self) var player
    @State private var adding = false
    var mix: Mix { library.mixes.first { $0.id == id } ?? Mix(name: "") }
    var songs: [Track] { mix.songs.compactMap { library.track($0) } }

    func change(_ edit: (inout Mix) -> Void) {
        guard let i = library.mixes.firstIndex(where: { $0.id == id }) else { return }
        edit(&library.mixes[i]); library.saveMixes()
    }
    func play(_ t: Track) {
        player.play(t, in: songs, url: { library.url($0) }, blend: { song in
            library.mixes.first { $0.id == id }?.blends[song] ?? 0
        })
    }
    var body: some View {
        List {
            ForEach(songs) { t in
                VStack(alignment: .leading) {
                    Button { play(t) } label: {
                        HStack { Art(data: t.art).frame(width: 44); Text(t.title) }
                    }.buttonStyle(.plain)
                    if t.id != songs.last?.id {
                        let seconds = mix.blends[t.id] ?? 0
                        Stepper(seconds == 0 ? "No blend" : "Blend \(Int(seconds)) s into next",
                            value: Binding(get: { seconds }, set: { v in change { $0.blends[t.id] = v } }), in: 0...12, step: 2)
                            .font(.caption)
                    }
                }
            }
            .onDelete { offsets in
                let gone = offsets.map { songs[$0].id }
                change { $0.songs.removeAll { gone.contains($0) } }
            }
            .onMove { from, to in
                var order = songs.map(\.id)
                order.move(fromOffsets: from, toOffset: to)
                change { $0.songs = order }
            }
        }
        .navigationTitle(mix.name)
        .toolbar {
            Button("Add songs", systemImage: "plus") { adding = true }
            EditButton()
        }
        .sheet(isPresented: $adding) {
            List(library.tracks) { t in
                Button {
                    change { if let i = $0.songs.firstIndex(of: t.id) { $0.songs.remove(at: i) } else { $0.songs.append(t.id) } }
                } label: {
                    HStack { Text(t.title); Spacer(); if mix.songs.contains(t.id) { Image(systemName: "checkmark") } }
                }.foregroundStyle(.primary)
            }.presentationDragIndicator(.visible)
        }
    }
}
