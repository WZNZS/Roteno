import Foundation
import AVFoundation

/**
 打击音效播放器：多节点轮转池，延迟低，可叠加（双押、连打不会吞音）。
 素材位于 Resources/sfx 目录（10 个 wav）。
 */
enum Sfx {
    static let TAP = 0, PERFECT = 1, GREAT = 2, GOOD = 3,
               FLICK = 4, MISS = 5, UI = 6, SLIDE = 7, ROTATE = 8, CATCH = 9

    private static let NAMES = [
        "tap", "perfect", "great", "good", "flick", "miss", "ui", "slide", "rotate", "catch"
    ]
    private static let POOL = 16

    private static let engine = AVAudioEngine()
    private static var nodes: [AVAudioPlayerNode] = []
    private static var buffers: [AVAudioPCMBuffer?] = Array(repeating: nil, count: NAMES.count)
    private static var pitchedCache: [String: AVAudioPCMBuffer] = [:]
    private static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 44100,
                                              channels: 1, interleaved: false)
        ?? AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private static var nextNode = 0
    private static var inited = false
    private static var enabled = true

    static func initSfx() {
        if inited { return }
        inited = true
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? s.setActive(true)
        for _ in 0..<POOL {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: engine.mainMixerNode, format: format)
            nodes.append(n)
        }
        for i in 0..<NAMES.count {
            if let p = Res.bundlePath("sfx/\(NAMES[i]).wav"),
               let d = FileManager.default.contents(atPath: p),
               let pcm = AudioEngine.decodeWav(d) {
                buffers[i] = makeBuffer(pcm, pitch: 1)
            }
        }
        do { try engine.start() } catch { }
    }

    private static func makeBuffer(_ pcm: [Int16], pitch: Float) -> AVAudioPCMBuffer? {
        if pcm.isEmpty { return nil }
        let n: Int
        var out: [Int16] = pcm
        if pitch != 1 && pitch > 0.1 {
            n = max(1, Int(Double(pcm.count) / Double(pitch)))
            out = [Int16](repeating: 0, count: n)
            for i in 0..<n {
                let p = Double(i) * Double(pitch)
                let i0 = min(pcm.count - 1, Int(p))
                let i1 = min(pcm.count - 1, i0 + 1)
                let f = Float(p - Double(i0))
                let v = Float(pcm[i0]) * (1 - f) + Float(pcm[i1]) * f
                out[i] = Int16(max(-32768, min(32767, v.rounded())))
            }
        }
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(out.count)) else { return nil }
        buf.frameLength = AVAudioFrameCount(out.count)
        guard let ch = buf.floatChannelData?[0] else { return nil }
        for i in 0..<out.count { ch[i] = Float(out[i]) / 32768.0 }
        return buf
    }

    static func setEnabled(_ b: Bool) { enabled = b }
    static func isEnabled() -> Bool { enabled }

    static func play(_ id: Int) { play(id, 1, 1) }

    static func play(_ id: Int, _ vol: Float, _ pitch: Float) {
        if !enabled || !inited { return }
        if id < 0 || id >= buffers.count { return }
        guard let base = buffers[id] else { return }
        var buf = base
        if pitch != 1 {
            let key = "\(id)_\(pitch)"
            if let cached = pitchedCache[key] {
                buf = cached
            } else if let p = Res.bundlePath("sfx/\(NAMES[id]).wav"),
                      let d = FileManager.default.contents(atPath: p),
                      let pcm = AudioEngine.decodeWav(d),
                      let pb = makeBuffer(pcm, pitch: pitch) {
                pitchedCache[key] = pb
                buf = pb
            }
        }
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        let node = nodes[nextNode]
        nextNode = (nextNode + 1) % nodes.count
        node.stop()
        node.volume = max(0, min(1, vol))
        node.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        node.play()
    }
}
