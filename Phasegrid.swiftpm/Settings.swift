import SwiftUI

struct Settings:View {
    @ObservedObject var s:Studio
    let type:Inspector
    @Environment(\.dismiss) private var dismiss
    @State private var parameter = "level"
    private func songValue<T>(_ key:WritableKeyPath<Song,T>)->Binding<T> {
        Binding(get:{s.song[keyPath:key]},set:{ val in s.edit { $0[keyPath:key]=val } })
    }
    private func channelValue<T>(_ key:WritableKeyPath<Channel,T>)->Binding<T> {
        Binding(get:{s.track[keyPath:key]},set:{ val in s.edit { $0.tracks[s.selected][keyPath:key]=val } })
    }
    private func slider(_ label:String,_ value:Binding<Double>,_ range:ClosedRange<Double>,_ display:String)->some View {
        VStack { HStack { Text(label); Spacer(); Text(display).monospacedDigit().foregroundStyle(.secondary) }; Slider(value:value,in:range) }
    }
    var body:some View {
        NavigationStack {
            Form {
                switch type {
                case .project:
                    TextField("Project name",text:songValue(\.name))
                    Stepper("Tempo   \(Int(s.song.bpm)) BPM",value:songValue(\.bpm),in:30...300)
                    Stepper("Arrangement   \(s.song.bars) bars",value:songValue(\.bars),in:minBars...256)
                    slider("Swing",songValue(\.swing),0...0.75,"\(Int(s.song.swing*100))%")
                    slider("Master level",songValue(\.master),0...1.3,"\(Int(s.song.master*100))%")
                    Button("Import audio at playhead") { dismiss(); s.importSound=true; s.importOpen=true }
                    Button(s.recording ? "Finish recording":"Record audio") { dismiss(); Task { await s.mic() } }
                case .channel:
                    TextField("Channel name",text:channelValue(\.name))
                    Picker("Instrument",selection:channelValue(\.voice)) {
                        ForEach(Channel.instruments.indices,id:\.self) { i in Text(Channel.names[i]).tag(Channel.instruments[i]) }
                        if s.track.audio != nil { Text("Sampler").tag("sample") }
                    }
                    slider("Level",channelValue(\.volume),0...1.3,"\(Int(s.track.volume*100))%")
                    slider("Pan",channelValue(\.pan),-1...1,"\(Int(s.track.pan*100))")
                    slider("Low-pass cutoff",channelValue(\.cutoff),80...20000,"\(Int(s.track.cutoff)) Hz")
                    slider("Delay send",channelValue(\.delay),0...0.8,"\(Int(s.track.delay*100))%")
                    slider("Reverb send",channelValue(\.reverb),0...1,"\(Int(s.track.reverb*100))%")
                    Button("Edit automation") { s.inspector = .automation }
                    Button("Delete channel",role:.destructive) {
                        let i=s.selected
                        s.stop(); s.selected=0; s.clip=nil
                        s.edit { $0.tracks.remove(at:i) }; dismiss()
                    }.disabled(s.song.tracks.count<2)
                case .pattern:
                    Picker("Channel",selection:Binding(get:{s.selected},set:{s.select($0)})) {
                        ForEach(s.song.tracks.indices,id:\.self) { i in Text(s.song.tracks[i].name).tag(i) }
                    }
                    Picker("Pattern",selection:Binding(get:{s.pattern.id},set:{s.patterns[s.track.id]=$0; s.page=0; s.clip=nil; s.sync()})) {
                        ForEach(s.track.patterns) { q in Text(q.name).tag(q.id) }
                    }
                    TextField("Name",text:Binding(get:{s.pattern.name},set:{ val in let j=s.patternIndex; s.edit{$0.tracks[s.selected].patterns[j].name=val} }))
                    Stepper("Length   \(s.pattern.steps) steps",value:Binding(get:{s.pattern.steps},set:{ val in
                        let j=s.patternIndex; s.edit { $0.tracks[s.selected].patterns[j].steps=val }
                    }),in:max(1,(s.pattern.notes.map(\.s).max() ?? 0)+1)...256)
                    Button("New empty pattern") {
                        let q=Pattern(name:"Pattern \(s.track.patterns.count+1)")
                        s.edit { $0.tracks[s.selected].patterns.append(q) }; s.patterns[s.track.id]=q.id; s.page=0; s.clip=nil
                    }
                case .automation:
                    Picker("Parameter",selection:$parameter) { Text("Volume").tag("level"); Text("Filter").tag("tone") }.pickerStyle(.segmented)
                    Envelope(s:s,key:parameter)
                    Button("Clear envelope") { s.edit { $0.tracks[s.selected].automation?[parameter]=[] } }
                case .help:
                    ForEach([["Play / pause","Space"],["Rack / Piano / Mixer","1 / 2 / 3"],["Record notes","R"],["Typing piano","A W S E D F T G Y H U J K"],["Octave","Z / X"],["Duplicate clip","⌘ D"],["Copy / Paste","⌘ C / V"],["Undo / Redo","⌘ Z / ⇧ ⌘ Z"],["Open / Save","⌘ O / S"],["Resize a clip or note","Drag right edge"],["Clip options","Secondary click"]],id:\.first) { item in
                        LabeledContent(item[0],value:item[1])
                    }
                }
            }.navigationTitle(["project":"Project settings","channel":"Channel settings","pattern":"Patterns","automation":"Automation","help":"Magic Keyboard"][type.rawValue] ?? "")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
    private var minBars:Int { max(1,((s.song.tracks.flatMap(\.clips).map { $0.s+$0.len }.max() ?? 1)+15)/16) }
}

struct Envelope:View {
    @ObservedObject var s:Studio
    let key:String
    @State private var index:Int?
    var body:some View {
        let points=s.track.automation?[key] ?? [], tint=Color(channel:s.track.color)
        let totalSteps = Double(s.song.steps)
        GeometryReader { geo in
            Canvas { ctx,size in
                func loc(_ p:AutomationPoint)->CGPoint { CGPoint(x:Double(p.s)/totalSteps*size.width,y:(1-p.v)*size.height) }
                var path=Path()
                path.move(to:CGPoint(x:0,y:(1-(points.first?.v ?? 1))*size.height))
                for p in points { path.addLine(to:loc(p)) }
                path.addLine(to:CGPoint(x:size.width,y:(1-(points.last?.v ?? 1))*size.height))
                ctx.stroke(path,with:.color(tint),lineWidth:2)
                for p in points { let at=loc(p); ctx.fill(Path(ellipseIn:CGRect(x:at.x-4,y:at.y-4,width:8,height:8)),with:.color(tint)) }
            }.background(Color.desk).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0).onChanged { g in
                    let x=bounded(Int((g.location.x/geo.size.width*CGFloat(s.song.steps)/CGFloat(s.snap)).rounded())*s.snap,0,s.song.steps)
                    let v=bounded(1-Double(g.location.y/geo.size.height),0,1)
                    var list=s.track.automation?[key] ?? []
                    if index==nil {
                        s.checkpoint()
                        if let hit=list.firstIndex(where:{abs($0.s-x)<=s.snap/2}) { index=hit }
                        else { list.append(AutomationPoint(s:x,v:v)); index=list.count-1 }
                    }
                    guard let i=index,list.indices.contains(i) else { return }
                    list[i]=AutomationPoint(s:x,v:v)
                    var env=s.track.automation ?? [:]; env[key]=list; s.song.tracks[s.selected].automation=env
                }.onEnded { _ in
                    let list=s.track.automation?[key] ?? []
                    let unique=Dictionary(list.map{($0.s,$0)},uniquingKeysWith:{_ ,new in new})
                    s.song.tracks[s.selected].automation?[key]=unique.values.sorted{$0.s<$1.s}
                    index=nil; s.changed()
                })
        }.frame(height:170)
    }
}
