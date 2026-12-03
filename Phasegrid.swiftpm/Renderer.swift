import Foundation

struct Sample {
    var left: [Float]
    var right: [Float]
    var rate: Double
}

private final class SynthVoice {
    let channel: String
    let kind: String
    let frequency: Double
    let velocity: Float
    let sample: Sample?
    var phase = 0.0, age = 0.0, sourcePosition = 0.0
    var gate: Double
    let rateRatio: Double
    var noise: UInt32 = 1234567
    var previousNoise: Float = 0
    var heldKey: String?

    init(_ track: Channel, _ n: Note, seconds: Double, sample: Sample?, offset: Double) {
        channel = track.id
        kind = track.voice
        frequency = 440 * pow(2, Double(n.p-69) / 12)
        velocity = Float(n.v)
        gate = max(0.008, seconds)
        self.sample = sample
        rateRatio = pow(2,Double(n.p-60)/12) * (sample?.rate ?? Renderer.rate) / Renderer.rate
        sourcePosition = offset * (sample?.rate ?? Renderer.rate)
    }

    func next() -> (Float,Float)? {
        let t = age
        age += 1 / Renderer.rate
        if kind == "sample" {
            guard let audio = sample, sourcePosition < Double(audio.left.count), t < gate else { return nil }
            let i = Int(sourcePosition), j = min(i+1,audio.left.count-1), frac = Float(sourcePosition-Double(i))
            sourcePosition += rateRatio
            let gain = velocity * Float(min(1, t*500, (gate-t)*150))
            return ((audio.left[i] + (audio.left[j]-audio.left[i])*frac)*gain,
                    (audio.right[i] + (audio.right[j]-audio.right[i])*frac)*gain)
        }
        let decay: Double
        switch kind {
        case "kick": decay = 0.30
        case "snare", "clap": decay = 0.20
        case "hat": decay = 0.065
        case "openhat": decay = 0.31
        case "perc": decay = 0.11
        case "pluck": decay = min(gate,0.06)+0.32
        default: decay = gate + (kind == "pad" ? 0.5 : 0.14)
        }
        if t >= decay { return nil }
        var hz = frequency
        if kind == "kick" { hz = 43 + 110 * exp(-t*34) }
        if kind == "perc" { hz = 260 + 540 * exp(-t*38) }
        phase += hz / Renderer.rate
        phase -= floor(phase)
        let sine = Renderer.sine(phase), triangle = 1 - 4*abs(phase-0.5)
        let x: Double
        switch kind {
        case "kick": x = sine * exp(-t*16)*0.93
        case "perc": x = triangle * exp(-t*44)*0.6
        case "snare","clap","hat","openhat":
            noise = noise &* 1664525 &+ 1013904223
            let n = Float(noise)/Float(UInt32.max)*2-1
            let hp = Double(n-previousNoise)
            previousNoise = n
            let body = kind == "snare" ? sin(2 * .pi * 165*t) * exp(-t*35)*0.26 : 0
            let burst = kind == "clap" && t < 0.034 ? (sin(t*640)>0 ? 1.0 : 0.3) : 1
            x = hp * exp(-6*t/decay) * burst * (kind == "hat" ? 0.25 : 0.47) + body
        default:
            let attack = kind == "pad" ? min(0.18,gate*0.6) : 0.007
            let release = kind == "pluck" ? exp(-t*12) : min(1,(decay-t)/(decay-gate))
            let env = min(1,t/attack)*release
            let shape: Double
            switch kind {
            case "bass": shape = (sine+0.15*triangle)*0.7
            case "acid": shape = (phase*2-1)*0.42
            case "lead": shape = (phase<0.4 ? 0.36 : -0.30)
            case "pad": shape = (triangle+0.35*sin(t*frequency*2*Double.pi*1.003))*0.25
            case "keys": shape = (sine+0.28*Renderer.sine(phase*2))*0.40
            case "pluck": shape = (triangle+0.38*Renderer.sine(phase*2))*0.42
            default: shape = (triangle+0.29*Renderer.sine(phase*2))*0.32
            }
            x = shape * env
        }
        let result = Float(x)*velocity
        return (result,result)
    }
}

private final class Bus {
    var voices = [SynthVoice]()
    var lowL: Float = 0, lowR: Float = 0
    var delayL = [Float](repeating:0,count:70000), delayR = [Float](repeating:0,count:70000)
    var roomL = [Float](repeating:0,count:3049), roomR = [Float](repeating:0,count:4001)
    var di = 0, li = 0, ri = 0
    var leftGain: Float = 0, rightGain: Float = 0, filter: Float = 1
    var send: Float = 0, room: Float = 0, delayFrames = 16000
    var peak: Float = 0

    func frame() -> (Float,Float) {
        var l: Float = 0, r: Float = 0, i = voices.count
        while i>0 {
            i -= 1
            if let (a,b) = voices[i].next() { l += a; r += b }
            else { voices.remove(at:i) }
        }
        lowL += filter*(l-lowL)
        lowR += filter*(r-lowR)
        l = lowL*leftGain
        r = lowR*rightGain
        let tap = (di + delayL.count - delayFrames) % delayL.count
        let a = delayL[tap], b = delayR[tap], c = roomL[li], d = roomR[ri]
        delayL[di] = l*send + b*0.32
        delayR[di] = r*send + a*0.32
        roomL[li] = l*room + d*0.57
        roomR[ri] = r*room + c*0.60
        di = (di+1)%delayL.count
        li = (li+1)%roomL.count
        ri = (ri+1)%roomR.count
        let left = l+a+c*0.55, right = r+b+d*0.55
        peak = max(peak,abs(left),abs(right))
        return (left,right)
    }
}

final class Renderer {
    static let rate = 44100.0
    private static let table = (0..<2048).map { sin(Double($0)*2*Double.pi/2048) }
    static func sine(_ phase: Double) -> Double { table[Int(phase*2048)&2047] }
    var song: Song
    var samples: [String:Sample]
    private var buses = [Bus]()
    private var absoluteFrame: Int64 = 0
    private var step = 0
    private var nextFrame: Int64 = 0
    private var first = true
    var activePatterns: [String:String]?
    var playing = false
    var metronome = false
    private var clickFrames = 0
    var displayStep = 0
    var meters: [Float] { buses.map(\.peak) }

    init(_ song: Song, samples: [String:Sample]) {
        self.song = song
        self.samples = samples
        buses = song.tracks.map { _ in Bus() }
        updateMix(at:0)
    }

    func update(_ newSong: Song, samples: [String:Sample]) {
        let old = Dictionary(uniqueKeysWithValues: zip(song.tracks.map(\.id),buses))
        let tempoChanged = song.bpm != newSong.bpm
        song = newSong
        self.samples = samples
        buses = song.tracks.map { old[$0.id] ?? Bus() }
        if tempoChanged && playing { seek(displayStep) }
        updateMix(at:displayStep)
    }

    var cycle: Int {
        guard let activePatterns else { return song.steps }
        return song.tracks.map { t in
            (t.patterns.first { $0.id == activePatterns[t.id] } ?? t.patterns[0]).steps
        }.max() ?? 16
    }

    func seek(_ at: Int) {
        step = bounded(at,0,cycle-1)
        displayStep = step
        absoluteFrame = frameForStep(step)
        nextFrame = absoluteFrame
        first = true
        buses = song.tracks.map { _ in Bus() }
        updateMix(at:step)
    }

    func stop() {
        playing = false
        buses = song.tracks.map { _ in Bus() }
        clickFrames = 0
        updateMix(at:displayStep)
    }

    func audition(_ channel: Int, pitch: Int, key: String?, duration: Double = 0.24) {
        guard song.tracks.indices.contains(channel) else { return }
        let t = song.tracks[channel]
        let v = SynthVoice(t, Note(s:0,p:pitch,d:1,v:0.85), seconds:duration, sample:samples[t.id], offset:0)
        v.heldKey = key
        buses[channel].voices.append(v)
    }

    func release(_ key: String) {
        for bus in buses { for v in bus.voices where v.heldKey == key { v.gate = max(0.009,v.age) } }
    }

    private func frameForStep(_ s: Int) -> Int64 {
        Int64(((Double(s) + (s%2 == 1 ? song.swing*0.5 : 0))*song.stepSeconds*Self.rate).rounded())
    }

    private func tick() {
        if step >= cycle {
            if !song.loop { playing = false; return }
            step = 0
            absoluteFrame = 0
        }
        displayStep = step
        updateMix(at:step)
        song.events(step:step,patterns:activePatterns,seeking:first) { [self] i,n,d,offset in
            let t = song.tracks[i]
            buses[i].voices.append(SynthVoice(t,n,seconds:Double(d)*song.stepSeconds,sample:samples[t.id],offset:offset))
        }
        if metronome && step%4 == 0 { clickFrames = 900 }
        first = false
        step += 1
        nextFrame = frameForStep(step)
    }

    private func updateMix(at step: Int) {
        let solo = song.tracks.contains { $0.solo }
        for (i,t) in song.tracks.enumerated() {
            let bus = buses[i]
            func value(_ key:String) -> Double {
                guard activePatterns == nil, let pts = t.automation?[key], let first = pts.first else { return 1 }
                if step <= first.s { return first.v }
                for (a,b) in zip(pts,pts.dropFirst()) where step <= b.s {
                    return a.v + (b.v-a.v)*Double(step-a.s)/Double(b.s-a.s)
                }
                return pts.last?.v ?? 1
            }
            let volume = t.mute || (solo && !t.solo) ? 0 : t.volume*value("level")
            let angle = (t.pan+1)*Double.pi/4
            bus.leftGain = Float(volume*cos(angle))
            bus.rightGain = Float(volume*sin(angle))
            bus.filter = Float(1-exp(-2*Double.pi*min(t.cutoff,80*pow(250,value("tone")))/Self.rate))
            bus.send = Float(t.delay)
            bus.room = Float(t.reverb)
            bus.delayFrames = bounded(Int(45/song.bpm*Self.rate),1,bus.delayL.count-1)
        }
    }

    func render(_ count: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        for bus in buses { bus.peak = 0 }
        for i in 0..<count {
            if playing && absoluteFrame >= nextFrame { tick() }
            var l: Float = 0, r: Float = 0
            for bus in buses { let (a,b) = bus.frame(); l += a; r += b }
            if clickFrames>0 {
                let k = Float(sin(Double(clickFrames)*0.19)*Double(clickFrames)/900*0.15)
                l += k; r += k; clickFrames -= 1
            }
            left[i] = tanhf(l*Float(song.master))
            right[i] = tanhf(r*Float(song.master))
            absoluteFrame += 1
        }
    }
}
