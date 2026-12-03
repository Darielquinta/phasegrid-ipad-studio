import SwiftUI
import UniformTypeIdentifiers

@main
struct PhasegridApp: App {
    @StateObject private var studio = Studio()
    var body: some Scene {
        WindowGroup { Desk(s:studio).preferredColorScheme(.dark).tint(.apricot) }
    }
}

extension Color {
    static let desk = Color(red:0.075,green:0.087,blue:0.101)
    static let surface = Color(red:0.114,green:0.13,blue:0.15)
    static let chrome = Color(red:0.15,green:0.17,blue:0.20)
    static let apricot = Color(red:1,green:0.60,blue:0.37)
    init(channel hex:String) {
        let n = UInt32(hex.trimmingCharacters(in:CharacterSet(charactersIn:"#")),radix:16) ?? 0xeeeeee
        self.init(red:Double(n>>16&255)/255,green:Double(n>>8&255)/255,blue:Double(n&255)/255)
    }
}

struct Desk: View {
    @ObservedObject var s: Studio
    @FocusState private var focused: Bool
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        GeometryReader { geo in
            VStack(spacing:2) {
                Transport(s:s)
                HStack(spacing:2) {
                    if s.browser && geo.size.width>720 { Library(s:s).frame(width:geo.size.width>1100 ? 175 : 145) }
                    VStack(spacing:3) {
                        Playlist(s:s)
                        HStack(spacing:3) {
                            Editor(s:s)
                            if geo.size.width>1000 && s.tab != .mixer { Mixer(s:s).frame(width:min(330,geo.size.width*0.25)) }
                        }.frame(height:max(155,min(geo.size.height*0.32,320)))
                    }
                }
                HStack {
                    Circle().fill(s.recording ? .red : .green).frame(width:6,height:6)
                    Text(s.recording ? "Recording audio" : s.status)
                    Spacer()
                    Text("44.1 kHz   ·   4/4")
                    Button { s.inspector = .help } label: { Image(systemName:"keyboard") }.accessibilityLabel("Keyboard shortcuts")
                }.font(.caption2).foregroundStyle(.secondary).padding(.horizontal,12).frame(height:24).background(Color.surface)
            }
        }
        .background(Color.desk).buttonStyle(.plain)
        .focusable().focusEffectDisabled().focused($focused)
        .onAppear { focused = true }
        .onChange(of:s.inspector) { _,val in if val == nil { focused = true } }
        .onChange(of:scenePhase) { _,phase in if phase == .background { s.stop(rewind:false); s.saveNow() } }
        .onKeyPress(phases:[.down,.up]) { key in
            guard s.inspector == nil, !s.importOpen, !s.exportOpen else { return .ignored }
            let k = key.characters.lowercased()
            if key.modifiers.contains(.command) {
                guard key.phase == .down else { return .ignored }
                switch k {
                case "d": s.paste(duplicate:true)
                case "c": s.copyClip()
                case "v": s.paste()
                case "z": s.history(key.modifiers.contains(.shift))
                case "s": s.export("phasegrid")
                case "o": s.importSound = false; s.importOpen = true
                case "+","=": s.zoom = min(4,s.zoom*1.25)
                case "-": s.zoom = max(0.6,s.zoom/1.25)
                default: return .ignored
                }
                return .handled
            }
            if "awsedftgyhujk".contains(k), k.count == 1 {
                s.key(k,down:key.phase == .down); return .handled
            }
            guard key.phase == .down else { return .ignored }
            switch k {
            case " ": s.toggle()
            case "r": s.armed.toggle()
            case "z": s.octave = max(0,s.octave-1)
            case "x": s.octave = min(8,s.octave+1)
            case "1": s.tab = .rack
            case "2": s.tab = .piano
            case "3": s.tab = .mixer
            case "\u{8}","\u{7f}": s.cut()
            default: return .ignored
            }
            return .handled
        }
        .sheet(item:$s.inspector) { type in Settings(s:s,type:type).presentationDragIndicator(.visible) }
        .fileImporter(isPresented:$s.importOpen,allowedContentTypes:s.importSound ? [.audio,.data] : [.data],allowsMultipleSelection:false) { result in
            if case .success(let urls) = result, let url = urls.first { s.open(url) }
            if case .failure(let e) = result { s.problem = e.localizedDescription }
            focused = true
        }
        .fileExporter(isPresented:$s.exportOpen,document:s.exportFile,contentType:s.exportType,defaultFilename:s.exportName) { result in
            if case .failure(let e) = result { s.problem = e.localizedDescription }; focused = true
        }
        .alert("Phasegrid",isPresented:Binding(get:{ s.problem != nil },set:{ if !$0 { s.problem = nil } })) {
            Button("OK") { s.problem = nil }
        } message: { Text(s.problem ?? "") }
    }
}

struct Transport: View {
    @ObservedObject var s: Studio
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:"waveform").font(.title3.bold()).foregroundStyle(.black).frame(width:34,height:32).background(Color.apricot,in:RoundedRectangle(cornerRadius:7))
            ViewThatFits { Text("phasegrid").font(.title2.bold()); EmptyView() }
            Menu {
                Button("Project settings") { s.inspector = .project }
                Button("Open project or MIDI") { s.importSound = false; s.importOpen = true }
                Button("Save project") { s.export("phasegrid") }
                Button("New project") { do { try s.load(.blank()) } catch { s.problem = error.localizedDescription } }
                Button("Load After Hours") { do { try s.load(Song.demo()) } catch { s.problem = error.localizedDescription } }
                Divider()
                Button("Undo") { s.history(false) }.disabled(!s.canUndo)
                Button("Redo") { s.history(true) }.disabled(!s.canRedo)
            } label: { HStack { Text(s.song.name).lineLimit(1); Image(systemName:"chevron.down").font(.caption2) } }.frame(maxWidth:160)
            Button(s.patternMode ? "PAT" : "SONG") { s.stop(); s.patternMode.toggle(); s.sync() }
                .font(.caption2.bold()).foregroundStyle(Color.apricot).padding(6).background(Color.apricot.opacity(0.12),in:RoundedRectangle(cornerRadius:4))
            HStack(spacing:2) {
                Button { s.toggle() } label:{ Image(systemName:s.playing ? "pause.fill":"play.fill").frame(width:32,height:30) }
                Button { s.stop() } label:{ Image(systemName:"stop.fill").frame(width:32,height:30) }
                Button { s.armed.toggle() } label:{ Image(systemName:s.armed ? "record.circle.fill":"circle.fill").foregroundStyle(.red).frame(width:32,height:30) }
            }.background(Color.chrome,in:RoundedRectangle(cornerRadius:4))
            Button { s.inspector = .project } label:{ Text("\(Int(s.song.bpm))").bold() + Text(" BPM").font(.caption2) }
            Text(String(format:"%02d:%02d:%02d",s.cursor/16+1,(s.cursor%16)/4+1,s.cursor%4+1))
                .font(.system(.title3,design:.monospaced)).padding(5).background(Color.desk,in:RoundedRectangle(cornerRadius:4))
            Spacer(minLength:0)
            Button { s.metro.toggle(); s.sync() } label:{ Image(systemName:"metronome").foregroundStyle(s.metro ? Color.apricot : .secondary) }
            Button { s.edit { $0.loop.toggle() } } label:{ Image(systemName:"repeat").foregroundStyle(s.song.loop ? Color.apricot : .secondary) }
            Menu {
                Button("Stereo WAV") { s.export("wav") }
                Button("MIDI arrangement") { s.export("mid") }
                Button("Editable project") { s.export("phasegrid") }
            } label:{ Label("Export",systemImage:"square.and.arrow.up").foregroundStyle(.black).font(.caption.bold()).padding(8).background(Color.apricot,in:RoundedRectangle(cornerRadius:5)) }.disabled(s.busy)
        }.font(.subheadline).padding(.horizontal,12).frame(height:50).background(Color.surface)
    }
}

struct Library: View {
    @ObservedObject var s: Studio
    @State private var query = ""
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Label("Browser",systemImage:"sidebar.left").font(.headline)
            TextField("Search sounds",text:$query).textFieldStyle(.roundedBorder).font(.caption)
            Text("SOUND LIBRARY").font(.caption2.bold()).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment:.leading,spacing:3) {
                    ForEach(Channel.instruments.indices,id:\.self) { i in
                        if query.isEmpty || Channel.names[i].localizedCaseInsensitiveContains(query) {
                            Button { s.add(Channel.instruments[i]); s.audition(60) } label:{
                                HStack { Image(systemName:i<6 ? "waveform" : "pianokeys"); Text(Channel.names[i]); Spacer(); Image(systemName:"plus").font(.caption2) }
                                    .padding(.vertical,6).contentShape(Rectangle())
                            }.hoverEffect(.highlight)
                        }
                    }
                }
            }
            Divider()
            Button { s.importSound = true; s.importOpen = true } label:{ Label("Import audio",systemImage:"square.and.arrow.down") }
            Button { Task { await s.mic() } } label:{ Label(s.recording ? "Finish recording":"Record audio",systemImage:"mic.fill") }
        }.font(.caption).padding(12).frame(maxHeight:.infinity).background(Color.surface)
    }
}
