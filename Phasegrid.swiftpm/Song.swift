import Foundation

struct Note: Codable, Equatable {
    var s: Int
    var p: Int
    var d: Int
    var v: Double
}

struct Pattern: Codable, Identifiable {
    var id = UUID().uuidString
    var name: String
    var steps = 16
    var notes = [Note]()
    var audioClip: Bool?
}

struct Clip: Codable, Identifiable {
    var id = UUID().uuidString
    var pid: String
    var s: Int
    var len: Int
    var offset = 0
}

struct AutomationPoint: Codable, Equatable {
    var s: Int
    var v: Double
}

struct Channel: Codable, Identifiable {
    var id = UUID().uuidString
    var name: String
    var voice: String
    var color: String
    var volume = 0.72
    var pan = 0.0
    var mute = false
    var solo = false
    var cutoff = 16000.0
    var delay = 0.0
    var reverb = 0.0
    var patterns = [Pattern(name: "Pattern 01")]
    var clips = [Clip]()
    var automation: [String: [AutomationPoint]]?
    var audio: String?

    static let instruments = ["kick", "snare", "hat", "clap", "perc", "openhat",
                              "bass", "acid", "keys", "chord", "lead", "pluck", "pad"]
    static let names = ["Kick", "Snare", "Closed hat", "Hand clap", "Rimshot", "Open hat",
                        "Sub bass", "Acid bass", "Electric keys", "Glass chords", "Pulse lead", "Soft pluck", "Air pad"]
    static let palette = ["#f19a6e", "#e0aa67", "#dbc776", "#9acb86", "#71c4bb", "#8faee4", "#b098d8", "#dc96af"]
    var drum: Bool { Self.instruments.prefix(6).contains(voice) }
}

struct Song: Codable {
    var version = 1
    var name = "Untitled"
    var bpm = 124.0
    var swing = 0.0
    var bars = 16
    var master = 0.8
    var loop = true
    var tracks: [Channel]
    var steps: Int { bars * 16 }
    var stepSeconds: Double { 15 / bpm }

    static func blank() -> Song {
        var t = Channel(name: "Kick", voice: "kick", color: Channel.palette[0])
        t.clips = [Clip(pid: t.patterns[0].id, s: 0, len: 16)]
        return Song(tracks: [t])
    }

    static func demo() throws -> Song {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "AfterHours", withExtension: "json", subdirectory: "Resources")
                ?? bundle.url(forResource: "AfterHours", withExtension: "json") else {
            throw StudioError("The demo song is missing.")
        }
        return try read(Data(contentsOf: url))
    }

    static func read(_ data: Data) throws -> Song {
        let p = try JSONDecoder().decode(Song.self, from: data)
        guard p.version == 1, (1...256).contains(p.bars), (30...300).contains(p.bpm),
              (0...0.75).contains(p.swing), (0...1.3).contains(p.master), (1...64).contains(p.tracks.count),
              Set(p.tracks.map(\.id)).count == p.tracks.count else { throw StudioError("Invalid project settings.") }
        for t in p.tracks {
            let ids = Set(t.patterns.map(\.id))
            guard !ids.isEmpty, ids.count == t.patterns.count, Set(t.clips.map(\.id)).count == t.clips.count,
                  Channel.instruments.contains(t.voice) || (t.voice == "sample" && t.audio != nil),
                  (0...1.3).contains(t.volume), (-1...1).contains(t.pan), (80...20000).contains(t.cutoff),
                  (0...1).contains(t.reverb), (0...0.8).contains(t.delay) else { throw StudioError("Invalid channel.") }
            for q in t.patterns {
                guard (1...256).contains(q.steps), q.notes.allSatisfy({
                    (0..<q.steps).contains($0.s) && (0...127).contains($0.p) &&
                    (1...256).contains($0.d) && (0...1).contains($0.v)
                }) else { throw StudioError("Invalid piano-roll notes.") }
            }
            guard t.clips.allSatisfy({ ids.contains($0.pid) && (0..<p.steps).contains($0.s) &&
                (1...(p.steps - $0.s)).contains($0.len) && (0...65535).contains($0.offset) })
            else { throw StudioError("A clip is outside the arrangement.") }
            for points in (t.automation ?? [:]).values {
                guard points.allSatisfy({ (0...4096).contains($0.s) && (0...1).contains($0.v) }),
                      zip(points, points.dropFirst()).allSatisfy({ $0.0.s < $0.1.s })
                else { throw StudioError("Invalid automation envelope.") }
            }
        }
        return p
    }

    func events(step: Int, patterns: [String:String]?, seeking: Bool = false,
                emit: (Int, Note, Int, Double) -> Void) {
        for (i,t) in tracks.enumerated() {
            if let choices = patterns {
                let q = t.patterns.first { $0.id == choices[t.id] } ?? t.patterns[0]
                let at = step % q.steps
                if q.audioClip == true && (at == 0 || seeking) {
                    emit(i, Note(s: 0, p: 60, d: 1, v: 1), q.steps - at, Double(at)*stepSeconds)
                }
                for n in q.notes where n.s == at { emit(i, n, min(n.d, q.steps-at), 0) }
            } else {
                for c in t.clips where c.s <= step && step < c.s + c.len {
                    guard let q = t.patterns.first(where: { $0.id == c.pid }) else { continue }
                    let offset = step - c.s + c.offset, remaining = c.s + c.len - step
                    if q.audioClip == true && (step == c.s || seeking) {
                        emit(i, Note(s: 0, p: 60, d: 1, v: 1), remaining, Double(offset)*stepSeconds)
                    }
                    for n in q.notes where n.s == offset % q.steps { emit(i, n, min(n.d, remaining), 0) }
                }
            }
        }
    }
}

struct StudioError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func bounded<T: Comparable>(_ value: T, _ low: T, _ high: T) -> T {
    min(high, max(low, value))
}
