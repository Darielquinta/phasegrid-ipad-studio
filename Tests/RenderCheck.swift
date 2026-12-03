import Foundation

@main
struct RenderCheck {
    static func main() throws {
        let file = URL(fileURLWithPath:"Phasegrid.swiftpm/Resources/AfterHours.json")
        var song = try Song.read(Data(contentsOf:file))
        precondition(song.tracks.count == 8)
        let reopened = try Song.read(JSONEncoder().encode(song))
        precondition(reopened.tracks.flatMap(\.clips).count == 30)
        var events = 0
        for s in 0..<song.steps { song.events(step:s,patterns:nil) { _,_,_,_ in events += 1 } }
        precondition(events == 582)
        let mix = Renderer(song,samples:[:])
        mix.playing = true
        var left = [Float](repeating:0,count:44100), right=left
        mix.render(left.count,left:&left,right:&right)
        precondition(left.allSatisfy(\.isFinite) && right.allSatisfy(\.isFinite))
        precondition(left.contains { abs($0)>0.05 } && right.contains { abs($0)>0.05 })
        for i in song.tracks.indices { song.tracks[i].mute = true }
        let silent = Renderer(song,samples:[:])
        silent.playing=true
        silent.render(left.count,left:&left,right:&right)
        precondition(left.allSatisfy{$0 == 0} && right.allSatisfy{$0 == 0})
        print("Demo decode, project round-trip, 582 events, stereo rendering and mute passed.")
    }
}
