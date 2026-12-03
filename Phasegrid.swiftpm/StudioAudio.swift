import AVFoundation
import Foundation

final class StudioAudio {
    private let queue = DispatchQueue(label: "studio.phasegrid.render", qos: .userInteractive)
    private let engine = AVAudioEngine()
    private let output = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: Renderer.rate, channels: 2)!
    private var render: Renderer
    private var generation = 0
    private var active = false
    private var idleBuffers = 0
    private var heldKeys = Set<String>()
    private var lastReport = 0.0
    var report: ((Int, Bool, [Float]) -> Void)?
    var error: ((String) -> Void)?

    init(song: Song) {
        render = Renderer(song,samples:[:])
        engine.attach(output)
        engine.connect(output,to:engine.mainMixerNode,format:format)
    }

    func update(_ song: Song, samples: [String:Sample], patterns: [String:String]?, click: Bool) {
        queue.async { [self] in
            render.activePatterns = patterns
            render.metronome = click
            render.update(song,samples:samples)
        }
    }

    func start(at step: Int) {
        queue.async { [self] in
            flush()
            render.seek(step)
            render.playing = true
            begin()
        }
    }

    func stop() {
        queue.async { [self] in flush(); heldKeys.removeAll(); render.stop(); engine.pause() }
    }

    func noteOn(_ channel:Int, _ pitch:Int, _ key:String?) {
        queue.async { [self] in
            render.audition(channel,pitch:pitch,key:key,duration:key == nil ? 0.28 : 60)
            if let key { heldKeys.insert(key) }
            idleBuffers = key == nil ? 100 : 2700
            begin()
        }
    }

    func noteOff(_ key:String) {
        queue.async { [self] in
            render.release(key)
            heldKeys.remove(key)
            if heldKeys.isEmpty { idleBuffers = min(idleBuffers,90) }
        }
    }

    private func flush() {
        generation += 1
        active = false
        output.stop()
    }

    private func begin() {
        guard !active else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            if session.category != .playAndRecord { try session.setCategory(.playback) }
            try session.setActive(true)
            if !engine.isRunning { try engine.start() }
            active = true
            for _ in 0..<4 { fill(generation) }
            output.play()
        } catch {
            render.playing = false
            flush()
            let message = error.localizedDescription
            DispatchQueue.main.async { self.error?(message) }
        }
    }

    private func fill(_ current: Int) {
        guard current == generation, active,
              let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:1024),
              let data = buffer.floatChannelData else { return }
        let wasPlaying = render.playing
        buffer.frameLength = 1024
        render.render(1024,left:data[0],right:data[1])
        let step = render.displayStep, playing = render.playing, meters = render.meters
        if wasPlaying && !playing { idleBuffers = 90 }
        output.scheduleBuffer(buffer,completionCallbackType:.dataPlayedBack) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
                guard self.generation == current, self.active else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if now-self.lastReport >= 0.045 || wasPlaying != playing {
                    self.lastReport = now
                    DispatchQueue.main.async { self.report?(step,playing,meters) }
                }
                if !self.render.playing {
                    self.idleBuffers -= 1
                    if self.idleBuffers <= 0 { self.flush(); self.engine.pause(); return }
                }
                self.fill(current)
            }
        }
    }

    static func decode(_ url: URL) throws -> Sample {
        let file = try AVAudioFile(forReading:url, commonFormat:.pcmFormatFloat32, interleaved:false)
        guard file.length > 0, file.length <= Int64(UInt32.max),
              let buf = AVAudioPCMBuffer(pcmFormat:file.processingFormat, frameCapacity:AVAudioFrameCount(file.length)) else {
            throw StudioError("Cannot allocate an audio buffer for this file.")
        }
        try file.read(into:buf)
        guard let ch = buf.floatChannelData else { throw StudioError("Cannot decode audio.") }
        let n = Int(buf.frameLength)
        let l = Array(UnsafeBufferPointer(start:ch[0],count:n))
        let r = buf.format.channelCount>1 ? Array(UnsafeBufferPointer(start:ch[1],count:n)) : l
        return Sample(left:l,right:r,rate:buf.format.sampleRate)
    }

    static func embedded(_ song: Song) throws -> [String:Sample] {
        var result = [String:Sample]()
        for t in song.tracks where t.voice == "sample" {
            guard let raw = t.audio, let comma = raw.firstIndex(of:","),
                  let bytes = Data(base64Encoded:String(raw[raw.index(after:comma)...])) else { throw StudioError("Invalid audio data in " + t.name) }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".audio")
            try bytes.write(to:url)
            defer { try? FileManager.default.removeItem(at:url) }
            result[t.id] = try decode(url)
        }
        return result
    }

    static func wav(_ song:Song, samples:[String:Sample], to url:URL) throws {
        var project = song
        project.loop = false
        let mix = Renderer(project,samples:samples)
        mix.playing = true
        let settings: [String:Any] = [AVFormatIDKey:kAudioFormatLinearPCM, AVSampleRateKey:Renderer.rate,
            AVNumberOfChannelsKey:2, AVLinearPCMBitDepthKey:16, AVLinearPCMIsFloatKey:false,
            AVLinearPCMIsBigEndianKey:false, AVLinearPCMIsNonInterleaved:false]
        let file = try AVAudioFile(forWriting:url,settings:settings,commonFormat:.pcmFormatFloat32,interleaved:false)
        guard let buffer = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:4096),
              let ch = buffer.floatChannelData else { throw StudioError("Cannot allocate the export buffer.") }
        var remaining = Int(ceil((Double(project.steps)*project.stepSeconds+2)*Renderer.rate))
        while remaining>0 {
            let n = min(remaining,4096)
            buffer.frameLength = AVAudioFrameCount(n)
            mix.render(n,left:ch[0],right:ch[1])
            try file.write(from:buffer)
            remaining -= n
        }
    }
}
