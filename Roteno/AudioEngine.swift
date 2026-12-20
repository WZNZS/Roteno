import Foundation
import AVFoundation

/**
 低延迟音频引擎：把 WAV 解码为 PCM，用 AVAudioPlayerNode 流式播放，
 通过播放头采样数换算音游时间基准（与 Android 版 AudioTrack.getPlaybackHeadPosition 等价）。
 */
final class AudioEngine {
    static let SR: Double = 44100
    /// BGM 音量：压低到 0.58，让打击音明显浮在上面
    static let BGM_VOLUME: Float = 0.58

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private var attached = false

    private var data: [Int16] = []
    private var buffer: AVAudioPCMBuffer?
    private var totalFrames: Int = 0
    private var playing = false
    private var paused = false
    private var lastTime: Float = 0
    private var finished = false

    private var latency: Float = 0          // 秒，判定时间整体前移量
    private var duration: Float = 0         // 内容时长（谱面时间）
    private var speed: Float = 1            // 播放倍率：靠 PCM 重采样实现

    init() {
        format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: AudioEngine.SR,
                               channels: 1, interleaved: false)
            ?? AVAudioFormat(standardFormatWithSampleRate: AudioEngine.SR, channels: 1)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        player.volume = AudioEngine.BGM_VOLUME
        configureSession()
    }

    private func configureSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [])
        try? s.setPreferredIOBufferDuration(0.005)
        try? s.setActive(true)
    }

    func setLatency(_ v: Float) { latency = v }
    func getLatency() -> Float { latency }
    func getDuration() -> Float { duration }
    func getSpeed() -> Float { speed }

    /// 加载包内 16bit PCM WAV（单/双声道均可）
    @discardableResult
    func loadAsset(_ path: String) -> Bool {
        return loadAssetRange(path, 0, Float.greatestFiniteMagnitude, 1)
    }

    /**
     加载包内的一段，并按 speed 重采样。
     重采样在装载时一次做完（线性插值），播放时 1:1 输出，
     内容时间 = 已播放帧数 / SR × speed。
     */
    @discardableResult
    func loadAssetRange(_ path: String, _ startSec: Float, _ endSec: Float, _ speed: Float) -> Bool {
        release()
        guard let p = Res.bundlePath(path), let d = FileManager.default.contents(atPath: p) else { return false }
        guard let src = AudioEngine.decodeWav(d), !src.isEmpty else { return false }
        buildWindow(src, startSec, endSec, speed)
        return !data.isEmpty
    }

    /// 直接给 PCM（用于导入谱面的节拍器音轨）
    func loadPcm(_ pcm: [Int16]) {
        loadPcmRange(pcm, 0, Float.greatestFiniteMagnitude, 1)
    }

    func loadPcmRange(_ pcm: [Int16], _ startSec: Float, _ endSec: Float, _ speed: Float) {
        release()
        if pcm.isEmpty { return }
        buildWindow(pcm, startSec, endSec, speed)
    }

    /// 按 [startSec, endSec) 切一段并重采样成 speed 倍速的 PCM
    private func buildWindow(_ src: [Int16], _ startSec: Float, _ endSec: Float, _ s: Float) {
        self.speed = (s <= 0.05 || s > 4) ? 1 : s
        var a = Int(floor(Double(max(0, startSec)) * AudioEngine.SR))
        if a > src.count - 1 { a = src.count - 1 }
        if a < 0 { a = 0 }
        var b = endSec >= Float.greatestFiniteMagnitude / 2
            ? src.count
            : Int(floor(Double(max(0, endSec)) * AudioEngine.SR))
        if b > src.count { b = src.count }
        if b <= a { b = min(src.count, a + 1) }

        let outLen = max(1, Int(Double(b - a) / Double(self.speed)))
        var out = [Int16](repeating: 0, count: outLen)
        if self.speed == 1 {
            for i in 0..<min(outLen, b - a) { out[i] = src[a + i] }
        } else {
            for i in 0..<outLen {
                let p = Double(a) + Double(i) * Double(self.speed)
                let i0 = Int(p)
                let i1 = min(b - 1, i0 + 1)
                let f = Float(p - Double(i0))
                let v = Float(src[min(i0, src.count - 1)]) * (1 - f) + Float(src[i1]) * f
                out[i] = Int16(max(-32768, min(32767, v.rounded())))
            }
        }
        data = out
        duration = Float(b - a) / Float(AudioEngine.SR)
    }

    /// 无音频时的节拍器点击音轨
    static func buildClickTrack(_ bpm: Float, _ durationSec: Float) -> [Int16] {
        let n = max(Int(SR), Int(Double(durationSec) * SR))
        var out = [Int16](repeating: 0, count: n)
        let beat = 60.0 / Double(max(30, bpm))
        var beatIdx = 0
        var t = 0.0
        while t < Double(durationSec) {
            let accent = (beatIdx % 4 == 0)
            let i0 = Int(t * SR)
            let len = Int(0.05 * SR)
            let f = accent ? 1600.0 : 1050.0
            for i in 0..<len where i0 + i < n {
                let x = Double(i) / Double(len)
                let env = exp(-x * 9.0)
                let v = sin(2 * Double.pi * f * Double(i) / SR) * env * (accent ? 0.55 : 0.32)
                var s = Int(Double(out[i0 + i]) + v * 32767.0)
                if s > 32767 { s = 32767 }
                if s < -32768 { s = -32768 }
                out[i0 + i] = Int16(s)
            }
            beatIdx += 1
            t += beat
        }
        return out
    }

    /// 解码 RIFF/WAVE 16bit PCM（单声道直读，多声道取平均；采样率 ≠ 44.1k 时线性重采样）
    static func decodeWav(_ raw: Data) -> [Int16]? {
        let bytes = [UInt8](raw)
        if bytes.count < 12 { return nil }
        if String(bytes: bytes[0..<4], encoding: .ascii) != "RIFF" { return nil }
        if String(bytes: bytes[8..<12], encoding: .ascii) != "WAVE" { return nil }
        var pos = 12
        func u16(_ o: Int) -> Int { Int(bytes[o]) | (Int(bytes[o + 1]) << 8) }
        func u32(_ o: Int) -> Int {
            Int(bytes[o]) | (Int(bytes[o + 1]) << 8) | (Int(bytes[o + 2]) << 16) | (Int(bytes[o + 3]) << 24)
        }
        while pos + 8 <= bytes.count {
            let id = String(bytes: bytes[pos..<(pos + 4)], encoding: .ascii) ?? ""
            let size = u32(pos + 4)
            let body = pos + 8
            if id == "fmt " {
                if body + 16 > bytes.count { return nil }
                let fmt = u16(body)
                let channels = u16(body + 2)
                let sampleRate = u32(body + 4)
                let bits = u16(body + 14)
                if fmt != 1 || bits != 16 { return nil }
                pos = body + size + (size & 1)
                // 记录格式供 data 使用：这里只支持单/双声道
                if channels <= 0 { return nil }
                _ = sampleRate
            } else if id == "data" {
                // 需要知道 channels / sampleRate：重扫前面的 fmt 段（简单起见先行解析）
                let info = parseFmt(bytes)
                guard let (channels, sampleRate) = info else { return nil }
                let dataLen = min(size, bytes.count - body)
                if dataLen < 2 { return nil }
                let frames = dataLen / 2 / max(1, channels)
                var out = [Int16](repeating: 0, count: frames)
                if channels == 1 {
                    for i in 0..<frames {
                        out[i] = Int16(bitPattern: UInt16(bytes[body + i * 2]) | (UInt16(bytes[body + i * 2 + 1]) << 8))
                    }
                } else {
                    for i in 0..<frames {
                        var s = 0
                        for c in 0..<channels {
                            let idx = body + (i * channels + c) * 2
                            s += Int(Int16(bitPattern: UInt16(bytes[idx]) | (UInt16(bytes[idx + 1]) << 8)))
                        }
                        out[i] = Int16(clamping: s / channels)
                    }
                }
                // 采样率非 44.1k 时做简单线性重采样
                if sampleRate != Int(SR) && sampleRate > 0 {
                    let newLen = Int(Double(out.count) * (SR / Double(sampleRate)))
                    var rs = [Int16](repeating: 0, count: max(0, newLen))
                    if newLen > 0 {
                        for i in 0..<newLen {
                            let src = Double(i) * (Double(sampleRate) / SR)
                            let i0 = Int(src)
                            let i1 = min(out.count - 1, i0 + 1)
                            let f = src - Double(i0)
                            let v = Double(out[min(i0, out.count - 1)]) * (1 - f) + Double(out[i1]) * f
                            rs[i] = Int16(max(-32768, min(32767, v.rounded())))
                        }
                    }
                    out = rs
                }
                return out
            } else {
                pos = body + size + (size & 1)
            }
        }
        return nil
    }

    private static func parseFmt(_ bytes: [UInt8]) -> (Int, Int)? {
        var pos = 12
        func u16(_ o: Int) -> Int { Int(bytes[o]) | (Int(bytes[o + 1]) << 8) }
        func u32(_ o: Int) -> Int {
            Int(bytes[o]) | (Int(bytes[o + 1]) << 8) | (Int(bytes[o + 2]) << 16) | (Int(bytes[o + 3]) << 24)
        }
        while pos + 8 <= bytes.count {
            let id = String(bytes: bytes[pos..<(pos + 4)], encoding: .ascii) ?? ""
            let size = u32(pos + 4)
            let body = pos + 8
            if id == "fmt " && body + 16 <= bytes.count {
                return (u16(body + 2), u32(body + 4))
            }
            pos = body + size + (size & 1)
        }
        return nil
    }

    private func makeBuffer() -> AVAudioPCMBuffer? {
        guard !data.isEmpty else { return nil }
        let n = data.count
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        buf.frameLength = AVAudioFrameCount(n)
        guard let ch = buf.floatChannelData?[0] else { return nil }
        for i in 0..<n { ch[i] = Float(data[i]) / 32768.0 }
        return buf
    }

    func play() {
        if data.isEmpty { return }
        stopNode()
        configureSession()
        guard let buf = makeBuffer() else { return }
        buffer = buf
        totalFrames = data.count
        lastTime = 0
        finished = false
        paused = false
        playing = true
        player.volume = AudioEngine.BGM_VOLUME
        if !engine.isRunning {
            do { try engine.start() } catch { playing = false; return }
        }
        player.scheduleBuffer(buf, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async { self?.finished = true }
        }
        player.play()
    }

    private func stopNode() {
        if player.isPlaying { player.stop() }
    }

    func pause() {
        if !playing || paused { return }
        paused = true
        lastTime = currentTime()
        player.pause()
    }

    func resume() {
        if !playing || !paused { return }
        paused = false
        player.play()
    }

    /// 当前内容时间（秒，谱面时间轴），已扣除延迟补偿
    func getTime() -> Float {
        if !playing { return lastTime }
        if paused { return lastTime }
        let t = currentTime()
        lastTime = t
        return t
    }

    private func currentTime() -> Float {
        if let nodeTime = player.lastRenderTime, let pt = player.playerTime(forNodeTime: nodeTime) {
            let head = max(0, pt.sampleTime)
            let t = Float(head) / Float(AudioEngine.SR) * speed
            return max(0, t - latency * speed)
        }
        return lastTime
    }

    func isFinished() -> Bool {
        if data.isEmpty { return true }
        if finished { return true }
        if !playing { return false }
        return getTime() >= duration + 0.05
    }

    func release() {
        if player.isPlaying { player.stop() }
        playing = false
        paused = false
        finished = false
        buffer = nil
        data = []
        totalFrames = 0
        lastTime = 0
    }
}
