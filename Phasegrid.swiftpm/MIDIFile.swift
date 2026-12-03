import Foundation
import AudioToolbox

enum MIDIFile {
    static func read(_ url: URL) throws -> Song {
        var seq: MusicSequence?
        guard NewMusicSequence(&seq) == noErr, let seq else { throw StudioError("Cannot read MIDI.") }
        defer { DisposeMusicSequence(seq) }
        guard MusicSequenceFileLoad(seq,url as CFURL,.midiType,MusicSequenceLoadFlags(rawValue:0)) == noErr else { throw StudioError("Invalid MIDI file.") }
        var count: UInt32 = 0
        MusicSequenceGetTrackCount(seq,&count)
        var song = Song(tracks:[])
        song.name = url.deletingPathExtension().lastPathComponent
        var tempoTrack: MusicTrack?
        MusicSequenceGetTempoTrack(seq,&tempoTrack)
        if let tempoTrack {
            var foundTempo = false
            each(tempoTrack) { _, type, data in
                if !foundTempo && type == kMusicEventType_ExtendedTempo {
                    song.bpm = bounded(data.load(as:ExtendedTempoEvent.self).bpm,30,300)
                    foundTempo = true
                }
            }
        }
        var end = 16
        for index in 0..<count {
            var track: MusicTrack?
            MusicSequenceGetIndTrack(seq,index,&track)
            guard let track else { continue }
            var groups = [String:[Note]]()
            each(track) { time,type,data in
                guard type == kMusicEventType_MIDINoteMessage else { return }
                let msg = data.load(as:MIDINoteMessage.self)
                var begin = MusicTimeStamp(0), finish = MusicTimeStamp(0)
                MusicSequenceGetSecondsForBeats(seq,time,&begin)
                MusicSequenceGetSecondsForBeats(seq,time+Double(msg.duration),&finish)
                let s = Int((begin/song.stepSeconds).rounded()), d = bounded(Int(((finish-begin)/song.stepSeconds).rounded()),1,256)
                let kind = msg.channel == 9 ? ([36:"kick",35:"kick",38:"snare",40:"snare",39:"clap",42:"hat",46:"openhat"][Int(msg.note)] ?? "perc") : "keys"
                groups[kind,default:[]].append(Note(s:s,p:Int(msg.note),d:d,v:Double(msg.velocity)/127))
            }
            for kind in groups.keys.sorted() {
                guard let notes = groups[kind] else { continue }
                let label = Channel.names[Channel.instruments.firstIndex(of:kind) ?? 0]
                var t = Channel(name:label,voice:kind,color:Channel.palette[song.tracks.count%8])
                t.patterns = []
                let phrases = Dictionary(grouping:notes) { $0.s/64 }
                for base in phrases.keys.sorted() {
                    let start = base*64
                    let local = phrases[base]!.map { Note(s:$0.s-start,p:$0.p,d:min($0.d,256-($0.s-start)),v:$0.v) }
                    let length = local.map { $0.s+$0.d }.max() ?? 1
                    let q = Pattern(name:label + " \(base+1)",steps:length,notes:local)
                    t.patterns.append(q)
                    t.clips.append(Clip(pid:q.id,s:start,len:length))
                    end = max(end,start+length)
                }
                song.tracks.append(t)
            }
        }
        guard !song.tracks.isEmpty, song.tracks.count<=64, end<=4096 else { throw StudioError("MIDI must contain notes within 64 channels and 256 bars.") }
        song.bars = (end+15)/16
        return song
    }

    private static func each(_ track: MusicTrack, _ body: (MusicTimeStamp,MusicEventType,UnsafeRawPointer)->Void) {
        var iter: MusicEventIterator?
        guard NewMusicEventIterator(track,&iter) == noErr, let iter else { return }
        defer { DisposeMusicEventIterator(iter) }
        var has = DarwinBoolean(false)
        MusicEventIteratorHasCurrentEvent(iter,&has)
        while has.boolValue {
            var time: MusicTimeStamp = 0, type: MusicEventType = 0, size: UInt32 = 0
            var raw: UnsafeRawPointer?
            if MusicEventIteratorGetEventInfo(iter,&time,&type,&raw,&size) == noErr, let raw { body(time,type,raw) }
            MusicEventIteratorNextEvent(iter)
            MusicEventIteratorHasCurrentEvent(iter,&has)
        }
    }

    static func write(_ song:Song, to url:URL) throws {
        var ptr:MusicSequence?
        guard NewMusicSequence(&ptr) == noErr, let seq = ptr else { throw StudioError("Cannot create MIDI sequence.") }
        defer { DisposeMusicSequence(seq) }
        var tempo:MusicTrack?
        MusicSequenceGetTempoTrack(seq,&tempo)
        if let tempo { MusicTrackNewExtendedTempoEvent(tempo,0,song.bpm) }
        var tracks = [Int:MusicTrack]()
        let solo = song.tracks.contains { $0.solo }
        for (i,t) in song.tracks.enumerated() where !t.mute && (!solo || t.solo) && t.voice != "sample" {
            var dest:MusicTrack?
            MusicSequenceNewTrack(seq,&dest)
            if let dest { tracks[i] = dest }
        }
        for s in 0..<song.steps {
            song.events(step:s,patterns:nil) { i,n,d,_ in
                guard let dest = tracks[i] else { return }
                let t = song.tracks[i], ch = t.drum ? 9 : (i%15 < 9 ? i%15 : i%15+1)
                let pitch = ["kick":36,"snare":38,"clap":39,"hat":42,"openhat":46,"perc":37][t.voice] ?? n.p
                var msg = MIDINoteMessage(channel:UInt8(ch),note:UInt8(pitch),velocity:UInt8(bounded(Int(n.v*127),1,127)),releaseVelocity:0,duration:Float(d)/4)
                MusicTrackNewMIDINoteEvent(dest,(Double(s)+(s%2 == 1 ? song.swing*0.5 : 0))/4,&msg)
            }
        }
        guard MusicSequenceFileCreate(seq,url as CFURL,.midiType,.eraseFile,480) == noErr else { throw StudioError("MIDI export failed.") }
    }
}
