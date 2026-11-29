// Finds the songs (four stems each, plus an optional stereo mix) that the toys can play.
import Foundation
import Observation

struct Song: Identifiable, Hashable {
    let id: String
    let artist: String
    let title: String
    let folder: URL
    let beats: [Double]

    static let stemNames = ["vocals", "drums", "bass", "other"]
    static let stemLabels = ["vocals": "Vocals", "drums": "Drums", "bass": "Bass", "other": "Band"]

    func stem(_ name: String) -> URL { folder.appendingPathComponent("\(name).m4a") }
    var mix: URL? {
        let url = folder.appendingPathComponent("mix.m4a")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    var cover: URL? {
        let url = folder.appendingPathComponent("cover.jpg")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func == (a: Song, b: Song) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

@Observable
final class MediaStore {
    private(set) var songs: [Song] = []

    static var roots: [URL] {
        let fm = FileManager.default
        var list: [URL] = []
        #if os(iOS)
        list.append(fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Media"))
        #else
        list.append(fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Helix/Media"))
        list.append(fm.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/Claude/Projects/Helix/Media"))
        #endif
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("Media") { list.append(bundled) }
        return list
    }

    static func file(_ relative: String) -> URL? {
        for root in roots {
            let url = root.appendingPathComponent(relative)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }

    func reload() {
        let fm = FileManager.default
        var found: [String: Song] = [:]
        for root in Self.roots {
            let base = root.appendingPathComponent("Songs")
            guard let folders = try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) else { continue }
            for folder in folders {
                let id = folder.lastPathComponent
                guard found[id] == nil, Song.stemNames.allSatisfy({ fm.fileExists(atPath: folder.appendingPathComponent("\($0).m4a").path) }) else { continue }
                var artist = ""
                var title = id
                if let data = try? Data(contentsOf: folder.appendingPathComponent("meta.json")),
                   let meta = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    artist = meta["artist"] as? String ?? ""
                    title = meta["title"] as? String ?? id
                }
                var beats: [Double] = []
                if let data = try? Data(contentsOf: folder.appendingPathComponent("beats.json")),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    beats = (json["beats"] as? [NSNumber])?.map(\.doubleValue) ?? []
                }
                found[id] = Song(id: id, artist: artist, title: title, folder: folder, beats: beats)
            }
        }
        songs = found.values.sorted { ($0.artist, $0.title) < ($1.artist, $1.title) }
    }
}
