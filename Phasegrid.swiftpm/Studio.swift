import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

enum EditorTab: String, CaseIterable { case rack = "Channel rack", piano = "Piano roll", mixer = "Mixer" }
enum Inspector: String, Identifiable { case project, channel, pattern, automation, help; var id: String { rawValue } }
struct ExportFile: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var bytes: Data
    init(_ bytes:Data) { self.bytes = bytes }
    init(configuration:ReadConfiguration) throws { bytes = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:bytes) }
}

@MainActor
final class Studio: ObservableObject {
    @Published var song: Song
    @Published var selected = 0
    @Published var clip: String?
    @Published var patterns = [String:String]()
    @Published var tab = EditorTab.rack
    @Published var inspector: Inspector?
    @Published var cursor = 0
    @Published var playing = false
    @Published var patternMode = false
    @Published var armed = false
    @Published var metro = false
    @Published var meters = [Float]()
    @Published var snap = 4
    @Published var zoom = 1.0
    @Published var browser = true
    @Published var page = 0
    @Published var octave = 4
    @Published var recording = false
    @Published var typing = true
    @Published var status = "Ready"
    @Published var problem: String?
    @Published var importOpen = false
    @Published var importSound = false
    @Published var exportOpen = false
    @Published var exportName = ""
    @Published var exportType = UTType.data
    @Published var exportFile = ExportFile(Data())
    @Published var busy = false
    private let audio: StudioAudio
    private var samples = [String:Sample]()
    private var held = [String:(String,String,Int,Int,Date)]()
    private var undoList = [Song](), redoList = [Song]()
    private var clipboard: (String,Clip,Pattern)?
    private var autoSave: Task<Void,Never>?
    private var recorder: AVAudioRecorder?
    private var recordStart = 0
    private var positionAnchor = Date()
    private var anchorStep = 0
    var track: Channel { song.tracks[selected] }
    var patternIndex: Int { track.patterns.firstIndex { $0.id == patterns[track.id] } ?? 0 }
    var pattern: Pattern { track.patterns[patternIndex] }
    var selectedClip: Clip? { track.clips.first { $0.id == clip } }
    var canUndo: Bool { !undoList.isEmpty }
    var canRedo: Bool { !redoList.isEmpty }

    static func sessionURL() throws -> URL {
        try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:true)
            .appendingPathComponent("CurrentSession.phasegrid")
    }

    init() {
        var initial = (try? Song.demo()) ?? Song.blank(), decoded = [String:Sample]()
        var loadError: String?
        do {
            let url = try Self.sessionURL()
            if FileManager.default.fileExists(atPath:url.path) {
                let restored = try Song.read(Data(contentsOf:url))
                decoded = try StudioAudio.embedded(restored)
                initial = restored
            }
        } catch { loadError = error.localizedDescription }
        song = initial
        samples = decoded
        audio = StudioAudio(song:initial)
        audio.report = { [weak self] s,run,levels in
            guard let self else { return }
            if self.playing { self.cursor = s; if !run { self.playing = false } }
            self.meters = levels
        }
        audio.error = { [weak self] message in self?.playing = false; self?.problem = message }
        problem = loadError
        sync()
    }

    func sync() { audio.update(song,samples:samples,patterns:patternMode ? patterns : nil,click:metro) }
    func checkpoint() { undoList.append(song); if undoList.count>60 { undoList.removeFirst() }; redoList.removeAll() }
    func edit(_ change:(inout Song)->Void) { checkpoint(); var draft = song; change(&draft); song = draft; changed() }
    func changed() {
        sync()
        autoSave?.cancel()
        status = "Saving…"
        autoSave = Task { [weak self] in
            try? await Task.sleep(nanoseconds:300_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }
    func saveNow() {
        do { try JSONEncoder().encode(song).write(to:Self.sessionURL(),options:.atomic); status = "Saved locally" }
        catch { status = "Save failed"; problem = error.localizedDescription }
    }
    func load(_ p:Song) throws {
        let assets = try StudioAudio.embedded(p)
        checkpoint()
        stop()
        song = p; samples = assets; selected = 0; clip = nil; patterns = [:]; page = 0
        changed()
    }
    func history(_ redo:Bool) {
        guard let target = redo ? redoList.last : undoList.last else { return }
        do {
            let assets = try StudioAudio.embedded(target)
            if redo { redoList.removeLast(); undoList.append(song) } else { undoList.removeLast(); redoList.append(song) }
            stop(); song = target; samples = assets; selected = min(selected,song.tracks.count-1); clip = nil; changed()
        } catch { problem = error.localizedDescription }
    }
    func select(_ i:Int, _ c:Clip? = nil) {
        selected = i; clip = c?.id
        if let c { patterns[track.id] = c.pid }
        page = min(page,(pattern.steps-1)/16)
    }
    func toggle() {
        if playing { stop(rewind:false) }
        else { positionAnchor = Date(); anchorStep = cursor; playing = true; sync(); audio.start(at:cursor) }
    }
    func stop(rewind:Bool = true) { audio.stop(); playing = false; if rewind { cursor = 0 }; meters = [] }
    func seek(_ s:Int) {
        cursor = bounded(s,0,song.steps-1)
        if playing { anchorStep = cursor; positionAnchor = Date(); audio.start(at:cursor) }
    }
    func add(_ voice:String) {
        guard song.tracks.count<64, let i = Channel.instruments.firstIndex(of:voice) else { return }
        let t = Channel(name:Channel.names[i],voice:voice,color:Channel.palette[song.tracks.count%8])
        edit { $0.tracks.append(t) }; select(song.tracks.count-1)
    }
    func put(_ s:Int) {
        let start = bounded(s,0,song.steps-1)
        let c = Clip(pid:pattern.id,s:start,len:min(pattern.steps,song.steps-start))
        edit { $0.tracks[selected].clips.append(c) }; clip = c.id
    }
    func editClip(_ id:String, _ f:(inout Clip)->Void) {
        guard let i = track.clips.firstIndex(where:{ $0.id == id }) else { return }
        edit { f(&$0.tracks[selected].clips[i]) }
    }
    func cut() { if let clip { edit { $0.tracks[selected].clips.removeAll { $0.id == clip } }; self.clip = nil } }
    func copyClip() { if let c = selectedClip { clipboard = (track.id,c,pattern); status = "Clip copied" } }
    func paste(duplicate:Bool = false) {
        if duplicate { copyClip() }
        guard let (source,c,q) = clipboard, !duplicate || selectedClip != nil else { return }
        guard q.audioClip != true || source == track.id else { return }
        let s = duplicate ? c.s+c.len : cursor, end = s+c.len
        guard end<=4096 else { return }
        var new = c; new.id = UUID().uuidString; new.s = s
        checkpoint()
        if !track.patterns.contains(where:{ $0.id == q.id }) { song.tracks[selected].patterns.append(q) }
        song.bars = max(song.bars,(end+15)/16)
        song.tracks[selected].clips.append(new); select(selected,new); changed()
    }
    func split(_ id:String, at s:Int) {
        guard let c = track.clips.first(where:{$0.id==id}), s>c.s, s<c.s+c.len else { return }
        var right = c; right.id = UUID().uuidString; right.s = s; right.len = c.s+c.len-s; right.offset += s-c.s
        edit { p in
            if let i = p.tracks[selected].clips.firstIndex(where:{$0.id==id}) { p.tracks[selected].clips[i].len = s-c.s }
            p.tracks[selected].clips.append(right)
        }
        clip = right.id
    }
    func toggleStep(_ i:Int, _ s:Int) {
        select(i); let j = patternIndex
        guard s<pattern.steps else { return }
        if pattern.notes.contains(where:{$0.s==s}) {
            edit { $0.tracks[i].patterns[j].notes.removeAll { $0.s==s } }
        } else {
            let pitch = pattern.notes.first?.p ?? 60
            edit { $0.tracks[i].patterns[j].notes.append(Note(s:s,p:pitch,d:1,v:0.82)) }
            audio.noteOn(i,pitch,nil)
        }
    }
    func audition(_ p:Int) { audio.noteOn(selected,p,nil) }
    func key(_ k:String, down:Bool) {
        let keys = ["a","w","s","e","d","f","t","g","y","h","u","j","k"]
        guard typing, let semitone = keys.firstIndex(of:k) else { return }
        if down {
            guard held[k]==nil else { return }
            let p = (octave+1)*12+semitone
            var q = pattern
            let elapsed = max(0,Date().timeIntervalSince(positionAnchor))
            let at = (anchorStep+Int((elapsed/song.stepSeconds).rounded()))%song.steps
            var step = at%q.steps
            if playing && armed && !patternMode {
                if let c = track.clips.first(where:{ at >= $0.s && at < $0.s+$0.len }),
                   let match = track.patterns.first(where:{$0.id==c.pid}) { q=match; step=(at-c.s+c.offset)%q.steps }
                else { put(at/16*16); step=(at%16)%q.steps }
            }
            held[k] = (track.id,q.id,p,armed && playing ? step : -1,Date())
            audio.noteOn(selected,p,k)
        } else if let (tid,pid,p,s,time) = held.removeValue(forKey:k) {
            audio.noteOff(k)
            guard s>=0, let i = song.tracks.firstIndex(where:{$0.id==tid}),
                  let j = song.tracks[i].patterns.firstIndex(where:{$0.id==pid}) else { return }
            let len = bounded(Int((Date().timeIntervalSince(time)/song.stepSeconds).rounded()),1,song.tracks[i].patterns[j].steps-s)
            edit { $0.tracks[i].patterns[j].notes.append(Note(s:s,p:p,d:len,v:0.85)) }
        }
    }

    func addAudio(_ url:URL, at start:Int) throws {
        guard song.tracks.count<64 else { throw StudioError("The project has 64 channels.") }
        let sample = try StudioAudio.decode(url)
        let len = max(1,Int(ceil(Double(sample.left.count)/sample.rate/song.stepSeconds)))
        guard start+len<=4096 else { throw StudioError("Audio exceeds the arrangement length limit.") }
        let name = url.deletingPathExtension().lastPathComponent
        let q = Pattern(name:name,steps:min(len,256),audioClip:true)
        var t = Channel(name:name,voice:"sample",color:Channel.palette[song.tracks.count%8])
        t.audio = "data:audio/\(url.pathExtension);base64," + (try Data(contentsOf:url)).base64EncodedString()
        t.patterns = [q]; t.clips = [Clip(pid:q.id,s:start,len:len)]
        samples[t.id] = sample
        edit { $0.bars = max($0.bars,(start+len+15)/16); $0.tracks.append(t) }
        select(song.tracks.count-1,t.clips[0])
    }
    func open(_ url:URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            if importSound { try addAudio(url,at:cursor) }
            else if ["mid","midi"].contains(url.pathExtension.lowercased()) { try load(MIDIFile.read(url)) }
            else { try load(Song.read(Data(contentsOf:url))) }
        } catch { problem = error.localizedDescription }
    }
    func mic() async {
        do {
            if let r = recorder {
                r.stop(); recorder = nil; recording = false
                defer { try? FileManager.default.removeItem(at:r.url); try? AVAudioSession.sharedInstance().setCategory(.playback) }
                try addAudio(r.url,at:recordStart); return
            }
            guard await AVAudioApplication.requestRecordPermission() else { throw StudioError("Allow microphone access in Settings to record.") }
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord,options:[.defaultToSpeaker]); try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Take \(UUID().uuidString.prefix(6)).m4a")
            let rec = try AVAudioRecorder(url:url,settings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:44100,AVNumberOfChannelsKey:1])
            guard rec.record() else { throw StudioError("Audio input could not start.") }
            recordStart = cursor; recorder = rec; recording = true
        } catch { problem = error.localizedDescription }
    }
    func export(_ ext:String) {
        guard !busy else { return }
        let p=song, assets=samples
        busy = true; status = "Exporting…"
        Task {
            do {
                let data = try await Task.detached(priority:.userInitiated) {
                    if ext == "phasegrid" { return try JSONEncoder().encode(p) }
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+"."+ext)
                    defer { try? FileManager.default.removeItem(at:url) }
                    if ext == "wav" { try StudioAudio.wav(p,samples:assets,to:url) }
                    else { try MIDIFile.write(p,to:url) }
                    return try Data(contentsOf:url)
                }.value
                exportFile = ExportFile(data); exportType = UTType(filenameExtension:ext) ?? .data
                exportName = p.name+"."+ext; exportOpen = true; status = "Ready"
            } catch { problem = error.localizedDescription; status = "Export failed" }
            busy = false
        }
    }
}
