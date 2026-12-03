import SwiftUI

struct Editor: View {
    @ObservedObject var s: Studio
    var body: some View {
        VStack(spacing:0) {
            HStack {
                ForEach(EditorTab.allCases,id:\.self) { t in
                    Button(t.rawValue) { s.tab=t }.foregroundStyle(t==s.tab ? Color.apricot : Color.secondary)
                }
                Spacer()
                Button { s.inspector = .pattern } label:{ Image(systemName:"slider.horizontal.3") }
            }.font(.caption.bold()).padding(.horizontal,10).frame(height:33).background(Color.chrome)
            switch s.tab {
            case .rack: rack
            case .piano: Piano(s:s)
            case .mixer: Mixer(s:s)
            }
        }.background(Color.surface)
    }
    private var rack:some View {
        ScrollView {
            VStack(spacing:4) {
                HStack {
                    Button(s.pattern.name + " ▾") { s.inspector = .pattern }
                    Spacer()
                    Button("‹") { s.page=max(0,s.page-1) }
                    Text("\(s.page*16+1) – \(s.page*16+16)").monospacedDigit()
                    Button("›") { s.page=min(15,s.page+1) }
                }.font(.caption2).foregroundStyle(.secondary)
                ForEach(s.song.tracks.indices,id:\.self) { i in
                    let t=s.song.tracks[i], q=t.patterns.first { $0.id==s.patterns[t.id] } ?? t.patterns[0]
                    HStack(spacing:2) {
                        Button { s.select(i); s.inspector = .channel } label:{
                            Text(t.name).font(.system(size:10,weight:.medium)).lineLimit(1).frame(width:80,height:21,alignment:.leading)
                        }
                        .padding(.leading,5).background(Color.chrome,in:RoundedRectangle(cornerRadius:3))
                        ForEach(0..<16,id:\.self) { b in
                            let at=b+s.page*16, on=q.notes.contains { $0.s==at }
                            Button { s.toggleStep(i,at) } label:{
                                RoundedRectangle(cornerRadius:3)
                                    .fill(on ? Color(channel:t.color) : (b/4)%2==0 ? Color.gray.opacity(0.32) : Color.gray.opacity(0.48))
                                    .frame(height:19)
                                    .overlay { if s.playing && s.cursor%q.steps==at { RoundedRectangle(cornerRadius:3).stroke(.white,lineWidth:1) } }
                            }.disabled(at>=q.steps).opacity(at>=q.steps ? 0.2 : 1)
                                .padding(.leading,b%4==0 ? 2 : 0)
                                .accessibilityLabel("\(t.name) step \(at+1)")
                        }
                    }
                }
            }.padding(8)
        }
    }
}

struct Piano: View {
    @ObservedObject var s:Studio
    @State private var selection:Int?
    let cell:CGFloat = 18, row:CGFloat = 17
    var body:some View {
        VStack(spacing:0) {
            HStack {
                Button(s.track.name+" ▾") { s.inspector = .channel }
                Button(s.pattern.name+" ▾") { s.inspector = .pattern }
                Spacer()
                if let i=selection, s.pattern.notes.indices.contains(i) {
                    let j=s.patternIndex
                    Menu("Note") {
                        ForEach([0.35,0.6,0.8,1],id:\.self) { v in Button("Velocity \(Int(v*100))%") {
                            s.edit { $0.tracks[s.selected].patterns[j].notes[i].v=v }
                        } }
                        Button("Delete") { s.edit { $0.tracks[s.selected].patterns[j].notes.remove(at:i) }; selection=nil }
                    }
                }
            }.font(.caption2).padding(.horizontal,8).frame(height:24)
            ScrollViewReader { proxy in
                ScrollView([.horizontal,.vertical]) {
                    VStack(spacing:0) {
                        ForEach(Array((0...127).reversed()),id:\.self) { p in noteRow(p).id(p) }
                    }
                }
                .onAppear { proxy.scrollTo(min(127,(s.pattern.notes.map(\.p).max() ?? 60)+2),anchor:.topLeading) }
                .onChange(of:s.pattern.id) { _,_ in selection=nil; proxy.scrollTo(min(127,(s.pattern.notes.map(\.p).max() ?? 60)+2),anchor:.topLeading) }
            }
        }
    }
    private func noteRow(_ p:Int) -> some View {
        let q=s.pattern, j=s.patternIndex, dark=[1,3,6,8,10].contains(p%12), tint=Color(channel:s.track.color)
        return HStack(spacing:0) {
            Button { s.audition(p) } label:{
                Text(["C","C♯","D","D♯","E","F","F♯","G","G♯","A","A♯","B"][p%12]+"\(p/12-1)")
                    .font(.system(size:8,design:.monospaced)).frame(width:32,height:row)
                    .foregroundStyle(dark ? .white : .black).background(dark ? Color.chrome : Color.gray)
            }
            ZStack(alignment:.topLeading) {
                Canvas { ctx,size in
                    for x in 0..<q.steps { ctx.fill(Path(CGRect(x:CGFloat(x)*cell,y:0,width:1,height:size.height)),with:.color(.white.opacity(x%4==0 ? 0.18 : 0.08))) }
                }.frame(width:CGFloat(q.steps)*cell,height:row-1).background(dark ? Color.desk : Color.surface)
                .contentShape(Rectangle()).onTapGesture { loc in
                    let at=bounded(Int(loc.x/cell),0,q.steps-1)
                    s.edit { $0.tracks[s.selected].patterns[j].notes.append(Note(s:at,p:p,d:min(2,q.steps-at),v:0.82)) }
                    selection=s.pattern.notes.count-1; s.audition(p)
                }
                ForEach(q.notes.indices,id:\.self) { i in
                    if q.notes[i].p==p {
                        let n=q.notes[i], w=CGFloat(n.d)*cell-1
                        RoundedRectangle(cornerRadius:2).fill(tint.opacity(0.4+n.v*0.6))
                            .frame(width:w,height:row-3)
                            .overlay { if selection==i { RoundedRectangle(cornerRadius:2).stroke(.white) } }
                            .onTapGesture { selection=i; s.audition(p) }
                            .gesture(DragGesture(minimumDistance:3).onEnded { g in
                                let dx=Int((g.translation.width/cell).rounded()), dy=Int((g.translation.height/row).rounded())
                                var edited=n
                                if g.startLocation.x>w-7 { edited.d=bounded(n.d+dx,1,q.steps-n.s) }
                                else { edited.s=bounded(n.s+dx,0,max(0,q.steps-n.d)); edited.p=bounded(n.p-dy,0,127) }
                                s.edit { $0.tracks[s.selected].patterns[j].notes[i]=edited }; selection=i
                            })
                            .contextMenu {
                                Button("Delete note") { s.edit { $0.tracks[s.selected].patterns[j].notes.remove(at:i) }; selection=nil }
                            }
                            .offset(x:CGFloat(n.s)*cell,y:1)
                    }
                }
            }
        }.frame(height:row)
    }
}

struct Mixer:View {
    @ObservedObject var s:Studio
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Label("Mixer",systemImage:"slider.vertical.3").font(.caption.bold()).padding(.horizontal,10).frame(height:33)
            ScrollView(.horizontal) {
                HStack(spacing:1) {
                    ForEach(-1..<s.song.tracks.count,id:\.self) { i in strip(i) }
                }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).background(Color.surface)
    }
    private func strip(_ i:Int) -> some View {
        let t = i<0 ? nil : s.song.tracks[i], tint=t.map { Color(channel:$0.color) } ?? .apricot
        let vol = t?.volume ?? s.song.master
        let peak = i<0 ? (s.meters.max() ?? 0)*Float(s.song.master) : s.meters.indices.contains(i) ? s.meters[i] : 0
        return VStack(spacing:4) {
            Rectangle().fill(tint).frame(height:2)
            Button(t?.name ?? "Master") { if i>=0 { s.select(i); s.inspector = .channel } else { s.inspector = .project } }
                .font(.system(size:9)).lineLimit(1)
            GeometryReader { geo in
                ZStack(alignment:.bottom) {
                    Capsule().fill(Color.desk).frame(width:4)
                    Capsule().fill(Color.green).frame(width:3,height:geo.size.height*CGFloat(bounded(peak,0,1))).offset(x:-9)
                    RoundedRectangle(cornerRadius:2).fill(.gray).frame(width:16,height:7)
                        .offset(y:-CGFloat(vol/1.3)*max(0,geo.size.height-7))
                }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottom)
                .contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { g in
                    if g.translation == .zero { s.checkpoint() }
                    let v = bounded(1-Double(g.location.y/geo.size.height),0,1)*1.3
                    if i<0 { s.song.master=v } else { s.song.tracks[i].volume=v }
                    s.sync()
                }.onEnded { _ in s.changed() })
            }
            Text(vol==0 ? "−∞" : String(format:"%.1f",20*log10(vol))).font(.system(size:8,design:.monospaced))
            if let t {
                HStack(spacing:6) {
                    Button("M") { s.edit { $0.tracks[i].mute.toggle() } }.foregroundStyle(t.mute ? Color.apricot : Color.secondary)
                    Button("S") { s.edit { $0.tracks[i].solo.toggle() } }.foregroundStyle(t.solo ? Color.apricot : Color.secondary)
                }.font(.caption2)
            } else { Text("OUT").font(.caption2).foregroundStyle(.secondary) }
        }.padding(3).frame(width:38).background(Color.chrome.opacity(0.7))
    }
}
