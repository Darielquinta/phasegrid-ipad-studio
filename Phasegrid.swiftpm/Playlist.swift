import SwiftUI

private enum PlaylistTool: String, CaseIterable { case draw = "pencil", move = "cursorarrow", split = "scissors", erase = "eraser" }

struct Playlist: View {
    @ObservedObject var s: Studio
    @State private var tool = PlaylistTool.draw
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Button { s.browser.toggle() } label:{ Image(systemName:"sidebar.left") }
                Label("Playlist",systemImage:"rectangle.3.group").font(.headline)
                Spacer()
                ForEach(PlaylistTool.allCases,id:\.self) { t in
                    Button { tool = t } label:{
                        Image(systemName:t.rawValue).frame(width:22,height:25)
                            .foregroundStyle(tool == t ? Color.apricot : Color.secondary)
                    }.accessibilityLabel(String(describing:t))
                }
                Menu {
                    ForEach([1,4,16],id:\.self) { n in Button(n==1 ? "Step" : n==4 ? "Beat":"Bar") { s.snap=n } }
                } label:{ Text(s.snap==1 ? "Step ▾" : s.snap==4 ? "Beat ▾" : "Bar ▾").font(.caption) }
                Button { s.zoom=max(0.6,s.zoom/1.25) } label:{ Image(systemName:"minus.magnifyingglass") }
                Button { s.zoom=min(4,s.zoom*1.25) } label:{ Image(systemName:"plus.magnifyingglass") }
            }.padding(.horizontal,12).frame(height:43).background(Color.chrome)
            GeometryReader { geo in
                let label: CGFloat = 114
                let bar: CGFloat = max(44,(geo.size.width-label)/CGFloat(min(16,s.song.bars))*s.zoom)
                let width = CGFloat(s.song.bars)*bar
                let row = bounded((geo.size.height-24)/CGFloat(min(8,s.song.tracks.count)),36,72)
                ScrollView([.horizontal,.vertical]) {
                    VStack(alignment:.leading,spacing:1) {
                        HStack(spacing:0) {
                            Text("CHANNELS").font(.caption2).foregroundStyle(.secondary).frame(width:label,alignment:.leading)
                            HStack(spacing:0) {
                                ForEach(0..<s.song.bars,id:\.self) { b in
                                    Button { s.seek(b*16) } label:{ Text("\(b+1)").font(.caption2.monospacedDigit()).frame(width:bar,alignment:.leading) }
                                }
                            }
                        }.frame(height:22)
                        ForEach(s.song.tracks.indices,id:\.self) { i in
                            let t = s.song.tracks[i], tint = Color(channel:t.color)
                            HStack(spacing:0) {
                                HStack(spacing:6) {
                                    Text(String(format:"%02d",i+1)).font(.system(size:8,design:.monospaced)).foregroundStyle(.secondary)
                                    RoundedRectangle(cornerRadius:2).fill(tint).frame(width:3,height:18)
                                    Text(t.name).lineLimit(1).font(.caption)
                                    Spacer(minLength:0)
                                    Button { s.edit { $0.tracks[i].mute.toggle() } } label:{ Circle().fill(t.mute ? .gray : .green).frame(width:6,height:6).padding(3) }
                                }.padding(.horizontal,5).frame(width:label,height:row)
                                    .background(i==s.selected ? Color.chrome : Color.surface)
                                    .onTapGesture { s.select(i) }.contextMenu { Button("Channel settings") { s.select(i); s.inspector = .channel } }
                                ZStack(alignment:.topLeading) {
                                    Canvas { ctx,size in
                                        for b in 0..<s.song.bars { for n in 0..<4 {
                                            let x = CGFloat(b)*bar+CGFloat(n)*bar/4
                                            ctx.fill(Path(CGRect(x:x,y:0,width:1,height:size.height)),with:.color(.white.opacity(n==0 ? 0.16 : 0.045)))
                                        }}
                                    }.frame(width:width,height:row).contentShape(Rectangle())
                                        .onTapGesture { loc in
                                            s.select(i)
                                            if tool == .draw { s.put(Int(loc.x/bar*16)/s.snap*s.snap) }
                                        }
                                    ForEach(t.clips) { c in
                                        if let q = t.patterns.first(where:{$0.id==c.pid}) {
                                            ClipTile(s:s,i:i,c:c,q:q,tint:tint,unit:bar/16,row:row,tool:tool)
                                        }
                                    }
                                    Rectangle().fill(Color.apricot).frame(width:1,height:row)
                                        .offset(x:CGFloat(s.cursor)*bar/16).allowsHitTesting(false)
                                }.opacity(t.mute ? 0.4 : 1)
                            }
                        }
                    }
                }
            }
            HStack {
                Menu { ForEach(Channel.instruments.indices,id:\.self) { i in Button(Channel.names[i]) { s.add(Channel.instruments[i]) } } } label:{ Label("Add channel",systemImage:"plus") }
                Spacer()
                Text("\(s.song.tracks.count) channels   ·   \(s.song.bars) bars")
            }.font(.caption2).foregroundStyle(.secondary).padding(.horizontal,10).frame(height:25)
        }.background(Color.surface)
    }
}

private struct ClipTile: View {
    @ObservedObject var s: Studio
    let i:Int, c:Clip, q:Pattern, tint:Color, unit:CGFloat, row:CGFloat, tool:PlaylistTool
    @State private var translation:CGFloat = 0
    @State private var resizing = false
    var body: some View {
        let w = max(3,CGFloat(c.len)*unit-2)
        VStack(alignment:.leading,spacing:1) {
            Text(q.name).font(.system(size:9,weight:.semibold)).lineLimit(1).foregroundStyle(tint).padding(.horizontal,4)
            Canvas { ctx,sz in
                let minPitch = q.notes.map(\.p).min() ?? 60, maxPitch = q.notes.map(\.p).max() ?? 60
                if q.audioClip == true {
                    ctx.fill(Path(CGRect(x:1,y:sz.height/2,width:sz.width-2,height:2)),with:.color(tint))
                }
                var k = -(c.offset%q.steps)
                while k<c.len {
                    for n in q.notes {
                        let x = CGFloat(k+n.s)*unit
                        let y = (1-CGFloat(n.p-minPitch)/CGFloat(max(4,maxPitch-minPitch)))*(sz.height-4)
                        ctx.fill(Path(CGRect(x:x+1,y:max(1,y),width:max(2,CGFloat(n.d)*unit-1),height:2.5)),with:.color(tint))
                    }
                    k += q.steps
                }
            }
        }.padding(.vertical,3).frame(width:max(4,w+(resizing ? translation : 0)),height:row-5,alignment:.topLeading)
        .background(tint.opacity(0.24)).clipShape(RoundedRectangle(cornerRadius:3))
        .overlay { RoundedRectangle(cornerRadius:3).stroke(tint.opacity(s.clip==c.id ? 1 : 0.48),lineWidth:s.clip==c.id ? 2 : 1) }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:4).onChanged { g in
            resizing = g.startLocation.x>w-10
            translation = g.translation.width
        }.onEnded { g in
            s.select(i,c)
            let ds = Int((g.translation.width/unit/CGFloat(s.snap)).rounded())*s.snap
            if ds != 0 { s.editClip(c.id) { clip in
                if resizing { clip.len = bounded(clip.len+ds,1,s.song.steps-clip.s) }
                else { clip.s = bounded(clip.s+ds,0,s.song.steps-clip.len) }
            } }
            resizing = false; translation = 0
        })
        .onTapGesture(count:2) { s.select(i,c); s.tab = .piano }
        .onTapGesture { loc in
            s.select(i,c)
            if tool == .erase { s.cut() }
            if tool == .split { s.split(c.id,at:c.s+Int(loc.x/unit)/s.snap*s.snap) }
        }
        .contextMenu {
            Button("Piano roll") { s.select(i,c); s.tab = .piano }
            Button("Duplicate") { s.select(i,c); s.paste(duplicate:true) }
            Button("Make unique") {
                s.select(i,c); var clone = q; clone.id=UUID().uuidString; clone.name += " copy"
                s.edit { p in
                    p.tracks[i].patterns.append(clone)
                    if let j=p.tracks[i].clips.firstIndex(where:{$0.id==c.id}) { p.tracks[i].clips[j].pid=clone.id }
                }; s.patterns[s.track.id]=clone.id
            }
            Button("Delete",role:.destructive) { s.select(i,c); s.cut() }
        }
        .offset(x:CGFloat(c.s)*unit+(resizing ? 0 : translation),y:2)
    }
}
