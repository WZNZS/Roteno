import Foundation

/// 全局设置：陀螺仪灵敏度、音频延迟补偿、旋转方向
final class Settings {
    private let d: UserDefaults

    init() {
        d = UserDefaults.standard
        if d.object(forKey: "roteno_settings.gyro_sens") == nil {
            d.set(Float(1.0), forKey: "roteno_settings.gyro_sens")
        }
    }

    /// 0.5 / 1.0 / 1.5 / 2.0
    func gyroSensitivity() -> Float {
        let v = d.float(forKey: "roteno_settings.gyro_sens")
        return v <= 0 ? 1.0 : v
    }

    func setGyroSensitivity(_ v: Float) {
        d.set(v, forKey: "roteno_settings.gyro_sens")
    }

    /// 音频延迟补偿（秒），正值表示判定时间整体后移
    func audioLatency() -> Float {
        return d.float(forKey: "roteno_settings.audio_latency")
    }

    func setAudioLatency(_ v: Float) {
        d.set(max(-0.3, min(0.3, v)), forKey: "roteno_settings.audio_latency")
    }

    /// 陀螺仪方向反转
    func gyroInvert() -> Bool {
        return d.bool(forKey: "roteno_settings.gyro_invert")
    }

    func setGyroInvert(_ v: Bool) {
        d.set(v, forKey: "roteno_settings.gyro_invert")
    }

    /// 帧率显示调试
    func showFps() -> Bool {
        return d.bool(forKey: "roteno_settings.show_fps")
    }

    func setShowFps(_ v: Bool) {
        d.set(v, forKey: "roteno_settings.show_fps")
    }

    /// 打击音效开关
    func sfxEnabled() -> Bool {
        if d.object(forKey: "roteno_settings.sfx_on") == nil { return true }
        return d.bool(forKey: "roteno_settings.sfx_on")
    }

    func setSfxEnabled(_ v: Bool) {
        d.set(v, forKey: "roteno_settings.sfx_on")
    }
}

/// 最佳成绩存储（按 曲目+难度 记录）
final class Records {
    struct Record {
        var bestScore: Int = 0
        var fullCombo: Bool = false
        var allPerfect: Bool = false
        var playCount: Int = 0
    }

    private let d: UserDefaults

    init() { d = UserDefaults.standard }

    private func key(_ songId: String, _ diff: Int) -> String {
        return "roteno_records.r_\(songId)_\(diff)"
    }

    func get(_ songId: String, _ diff: Int) -> Record {
        var r = Record()
        if let s = d.string(forKey: key(songId, diff)) {
            let p = s.components(separatedBy: "|")
            r.bestScore = Int(p[0]) ?? 0
            r.fullCombo = p.count > 1 && p[1] == "1"
            r.allPerfect = p.count > 2 && p[2] == "1"
            r.playCount = p.count > 3 ? (Int(p[3]) ?? 0) : 0
        }
        return r
    }

    /// 提交成绩；返回是否刷新了最高分
    @discardableResult
    func submit(_ songId: String, _ diff: Int, _ score: Int, _ fc: Bool, _ ap: Bool) -> Bool {
        let old = get(songId, diff)
        var n = Record()
        n.bestScore = max(old.bestScore, score)
        n.fullCombo = old.fullCombo || fc
        n.allPerfect = old.allPerfect || ap
        n.playCount = old.playCount + 1
        d.set("\(n.bestScore)|\(n.fullCombo ? 1 : 0)|\(n.allPerfect ? 1 : 0)|\(n.playCount)", forKey: key(songId, diff))
        return n.bestScore > old.bestScore
    }

    func best(_ songId: String, _ diff: Int) -> Int {
        return get(songId, diff).bestScore
    }

    /// 删除谱面时清掉该难度的成绩记录（曲目 id + 难度）
    func clear(_ songId: String, _ diff: Int) {
        d.removeObject(forKey: key(songId, diff))
    }
}

/// 练习模式参数：只练一段，可以降速。
/// 时间一律用「整曲时间轴」的秒数（不是练习窗口内的相对时间），
/// 由 GameplayViewController 在装载时换算成窗口内的相对时间。
final class PracticeConfig {
    /// 段落起点（秒）
    let startSec: Float
    /// 段落终点（秒）
    let endSec: Float
    /// 播放速度倍率：0.5 / 0.75 / 1.0 / 1.25
    let speed: Float

    init(startSec: Float, endSec: Float, speed: Float) {
        self.startSec = max(0, startSec)
        self.endSec = max(self.startSec + 1, endSec)
        self.speed = speed <= 0 ? 1 : speed
    }

    /// 1.0× / 0.75× —— 去掉多余的尾零，界面上读起来才干净
    func speedLabel() -> String {
        var s = String(format: "%.2f", speed)
        if s.hasSuffix("0") { s = String(s.dropLast()) }
        return s + "×"
    }
}
