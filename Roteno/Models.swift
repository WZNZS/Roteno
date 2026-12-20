import Foundation

/// 单个音符。角度以 12 点钟方向为 0 度，顺时针递增。
final class NoteData {
    static let TYPE_TAP = 0
    static let TYPE_BOTH = 1
    static let TYPE_HOLD = 2
    static let TYPE_FLICK = 3
    /// 不需点按：把音符转到判定圈顶端（捕捉区）内，按角度差判定
    static let TYPE_CATCH = 4
    /// 不需点按：朝指定方向高速旋转设备，按角速度判定
    static let TYPE_ROTATE = 5

    // 运行时状态
    static let ST_PENDING = 0
    static let ST_HOLDING = 1
    static let ST_DONE = 2

    var angle: Float = 0
    var spawnTime: Float = 0
    var travelTime: Float = 0
    var type: Int = TYPE_TAP
    var holdDuration: Float = 0
    /// Rotate 音符要求的旋转方向：+1 = 设备顺时针（红），-1 = 逆时针（蓝）
    var dir: Int = 1

    /// BothTap 配对音符在列表中的下标，-1 表示无
    var partner: Int = -1

    // ---- 运行时 ----
    var state: Int = ST_PENDING
    var halfTapTime: Float = -1          // BothTap 半击中时间
    var halfTapOffset: Float = 0
    var holdEndTime: Float = 0
    var judged: Int = -1                 // 判定结果缓存
    /// Catch：判定窗口内观察到的最小角度差（度）；未采到样本则保持 999
    var catchBest: Float = 999
    /// Rotate：判定窗口内同方向的最大转速（度/秒，绝对值）
    var rotMax: Float = 0
    /// 已被按住/已进入判定的 Slide 标记
    var slideHeld: Bool = false

    /// Slide 类音符：只有 Hold（长按）计入 S，Catch/Rotate 属非 Slide
    var isSlide: Bool { type == NoteData.TYPE_HOLD }

    var hitTime: Float { spawnTime + travelTime }

    static func typeFromName(_ s: String?) -> Int {
        guard let s = s else { return TYPE_TAP }
        let v = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if v == "bothtap" || v == "both" { return TYPE_BOTH }
        if v == "hold" { return TYPE_HOLD }
        if v == "flick" { return TYPE_FLICK }
        if v == "catch" { return TYPE_CATCH }
        if v == "rotate" || v == "rotatecw" || v == "rotateccw" { return TYPE_ROTATE }
        return TYPE_TAP
    }

    static func typeName(_ t: Int) -> String {
        switch t {
        case TYPE_BOTH: return "BothTap"
        case TYPE_HOLD: return "Hold"
        case TYPE_FLICK: return "Flick"
        case TYPE_CATCH: return "Catch"
        case TYPE_ROTATE: return "Rotate"
        default: return "Tap"
        }
    }
}

/// 谱面容器
final class ChartData {
    var songName: String = ""
    var artist: String = ""
    var bpm: Float = 120
    /// 圆形谱面的总体半径（视觉星尘/背景范围），远大于屏幕
    var circleRadius: Float = 3000
    /// 文件里声明的判定圈半径（渲染时按屏幕自适应，仅作参考）
    var judgeRingRadius: Float = 960
    var noteTravelTime: Float = 1.6
    var audioFile: String = ""
    var sourceName: String = ""          // 来源文件名（导入时用）
    var difficulty: Int = 1
    /// 谱面声明的等级（Lv.数字），0 = 未声明，由曲库按密度估算
    var level: Int = 0

    var notes: [NoteData] = []

    /// 谱面总时长（秒），含尾部留白
    var duration: Float = 0

    func computeDuration() {
        var last: Float = 0
        for n in notes {
            var e = n.hitTime
            if n.type == NoteData.TYPE_HOLD { e += n.holdDuration }
            if e > last { last = e }
        }
        duration = last + 2.6
    }

    /// 建立 BothTap 配对（相同 hitTime 的两枚）
    func linkBothTaps() {
        for n in notes { n.partner = -1 }
        for i in 0..<notes.count {
            let a = notes[i]
            if a.type != NoteData.TYPE_BOTH || a.partner >= 0 { continue }
            if i + 1 >= notes.count { continue }
            for j in (i + 1)..<notes.count {
                let b = notes[j]
                if b.type != NoteData.TYPE_BOTH || b.partner >= 0 { continue }
                if abs(a.hitTime - b.hitTime) < 0.02 {
                    a.partner = j
                    b.partner = i
                    break
                }
            }
        }
    }

    func sortByHitTime() {
        // 稳定排序：Swift sort 不保证稳定，这里用下标兜底，等价于 Android TimSort 的稳定性
        var idx = Array(0..<notes.count)
        idx.sort { x, y in
            let hx = notes[x].hitTime, hy = notes[y].hitTime
            if hx != hy { return hx < hy }
            return x < y
        }
        notes = idx.map { notes[$0] }
    }

    func resetRuntime() {
        for n in notes {
            n.state = NoteData.ST_PENDING
            n.halfTapTime = -1
            n.halfTapOffset = 0
            n.judged = -1
            n.catchBest = 999
            n.rotMax = 0
            n.slideHeld = false
        }
    }

    func countByType(_ type: Int) -> Int {
        var c = 0
        for n in notes where n.type == type { c += 1 }
        return c
    }
}

/// .rot / .json 谱面解析与校验
enum RotChartParser {

    /// 解析并校验，成功返回 ChartData，失败返回 nil 并填充 errors。
    static func parse(_ content: String?, _ errors: inout [String]) -> ChartData? {
        let c = ChartData()
        guard let content = content, !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errors.append("文件内容为空")
            return nil
        }
        guard let raw = content.data(using: .utf8),
              let rootAny = try? JSONSerialization.jsonObject(with: raw, options: []),
              let root = rootAny as? [String: Any] else {
            errors.append("JSON 格式错误：无法解析为对象")
            return nil
        }
        let format = optString(root, "format", "")
        if !format.isEmpty && format.lowercased() != "roteno" {
            errors.append("format 字段应为 \"roteno\"，实际为 \"\(format)\"")
        }
        let version = optInt(root, "version", 1)
        if version < 1 { errors.append("version 必须 ≥ 1") }

        guard let meta = root["metadata"] as? [String: Any] else {
            errors.append("缺少 metadata 段")
            return nil
        }
        c.songName = optString(meta, "songName", "").trimmingCharacters(in: .whitespacesAndNewlines)
        c.artist = optString(meta, "artist", "").trimmingCharacters(in: .whitespacesAndNewlines)
        c.bpm = Float(optDouble(meta, "bpm", 0))
        c.audioFile = optString(meta, "audioFile", "")
        c.circleRadius = Float(optDouble(meta, "circleRadius", 3000))
        c.judgeRingRadius = Float(optDouble(meta, "judgeRingRadius", 960))
        c.noteTravelTime = Float(optDouble(meta, "noteTravelTime", 1.6))
        // 难度由谱面自己声明（同一首歌的不同难度就靠这个字段归档）
        c.difficulty = parseDifficulty(meta)
        c.level = max(0, optInt(meta, "level", 0))

        if c.songName.isEmpty { errors.append("songName 不能为空") }
        if c.bpm <= 0 { errors.append("bpm 必须大于 0") }
        if !(c.circleRadius > c.judgeRingRadius) || c.judgeRingRadius <= 0 {
            errors.append("半径关系必须满足 circleRadius > judgeRingRadius > 0")
        }
        if c.noteTravelTime <= 0 { errors.append("noteTravelTime 必须大于 0") }

        guard let arr = root["notes"] as? [Any] else {
            errors.append("notes 数组至少需要 1 个音符")
            return nil
        }
        if arr.isEmpty {
            errors.append("notes 数组至少需要 1 个音符")
            return nil
        }
        if arr.count > 20000 {
            errors.append("音符数量过多（\(arr.count)，上限 20000）")
            return nil
        }

        for i in 0..<arr.count {
            guard let o = arr[i] as? [String: Any] else {
                errors.append("第 \(i + 1) 个音符不是对象")
                continue
            }
            let n = NoteData()
            n.angle = Float(optDoubleNaN(o, "angle"))
            n.spawnTime = Float(optDoubleNaN(o, "spawnTime"))
            n.type = NoteData.typeFromName(optString(o, "type", "Tap"))
            n.travelTime = Float(optDouble(o, "travelTime", Double(c.noteTravelTime)))
            if n.type == NoteData.TYPE_HOLD {
                n.holdDuration = Float(optDouble(o, "holdDuration", 0))
            }
            if n.type == NoteData.TYPE_ROTATE {
                // dir: 1 / "cw" / "clockwise" → 顺时针（红）；-1 / "ccw" → 逆时针（蓝）
                let ds = optString(o, "dir", "")
                if !ds.isEmpty {
                    let dl = ds.lowercased()
                    n.dir = (dl.hasPrefix("ccw") || dl.hasPrefix("c-") || dl == "-1"
                             || dl == "left" || dl == "counterclockwise") ? -1 : 1
                } else {
                    let d = optInt(o, "dir", optInt(o, "direction", 1))
                    n.dir = d < 0 ? -1 : 1
                }
                // 允许用类型名直接指定方向
                let tn = optString(o, "type", "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if tn == "rotateccw" { n.dir = -1 }
            }
            if n.angle.isNaN || n.angle < 0 || n.angle >= 360 {
                errors.append("第 \(i + 1) 个音符 angle 必须在 [0,360) 内")
            }
            if n.spawnTime.isNaN || n.spawnTime < 0 {
                errors.append("第 \(i + 1) 个音符 spawnTime 必须 ≥ 0")
            }
            if n.travelTime <= 0 {
                errors.append("第 \(i + 1) 个音符 travelTime 必须 > 0")
                n.travelTime = c.noteTravelTime > 0 ? c.noteTravelTime : 1.6
            }
            if n.type == NoteData.TYPE_HOLD && n.holdDuration <= 0 {
                errors.append("第 \(i + 1) 个 Hold 音符缺少 holdDuration 或 ≤ 0")
            }
            if errors.count > 12 {
                errors.append("…错误过多，已停止检查")
                return nil
            }
            c.notes.append(n)
        }

        if !errors.isEmpty { return nil }

        c.sortByHitTime()
        c.linkBothTaps()
        c.computeDuration()
        return c
    }

    /// 解析 metadata.difficulty：接受 0~3 的下标、easy/normal/hard/expert、
    /// 简单/普通/困难/专家、以及 I~IV。无法识别时返回 −1（由导入界面让用户选）。
    static func parseDifficulty(_ meta: [String: Any]) -> Int {
        let s = optString(meta, "difficulty", "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.isEmpty { return -1 }
        if s.count == 1, let ch = s.unicodeScalars.first, ch.value >= 48 && ch.value <= 51 {
            return Int(ch.value - 48)
        }
        if s == "easy" || s == "简单" || s == "i" { return 0 }
        if s == "normal" || s == "普通" || s == "ii" { return 1 }
        if s == "hard" || s == "困难" || s == "iii" { return 2 }
        if s == "expert" || s == "专家" || s == "iv" { return 3 }
        return -1
    }

    static func difficultyName(_ idx: Int) -> String {
        if idx < 0 || idx > 3 { return "自定义" }
        return Ui.DIFF_NAMES[idx]
    }

    /// 供 UI 预览的简要信息
    static func summary(_ c: ChartData) -> String {
        var sb = ""
        sb += "曲名：\(c.songName)\n"
        sb += "艺术家：\(c.artist.isEmpty ? "—" : c.artist)\n"
        sb += "难度：\(c.difficulty < 0 ? "未声明（导入时选择）" : difficultyName(c.difficulty))"
        sb += (c.level > 0 ? "  Lv.\(c.level)" : "  Lv.自动")
        sb += "\n"
        sb += "BPM：\(fmt(c.bpm))   音符数：\(c.notes.count)\n"
        sb += "时长：\(fmt(c.duration))s   飞行：\(fmt(c.noteTravelTime))s\n"
        sb += "Tap \(c.countByType(NoteData.TYPE_TAP)) · Both \(c.countByType(NoteData.TYPE_BOTH)) · Hold \(c.countByType(NoteData.TYPE_HOLD)) · Flick \(c.countByType(NoteData.TYPE_FLICK))"
        let cc = c.countByType(NoteData.TYPE_CATCH)
        let rc = c.countByType(NoteData.TYPE_ROTATE)
        if cc + rc > 0 {
            sb += "\nCatch \(cc) · Rotate \(rc)"
        }
        return sb
    }

    private static func fmt(_ v: Float) -> String {
        if abs(v - Float(v.rounded())) < 0.01 { return String(Int(v.rounded())) }
        return String(format: "%.2f", v)
    }

    // ---------- JSON 取值工具（对应 org.json 的 opt* 宽松语义） ----------
    static func optString(_ o: [String: Any], _ k: String, _ def: String) -> String {
        guard let v = o[k] else { return def }
        if v is NSNull { return def }
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return def
    }

    static func optInt(_ o: [String: Any], _ k: String, _ def: Int) -> Int {
        guard let v = o[k], !(v is NSNull) else { return def }
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String, let i = Int(s.trimmingCharacters(in: .whitespaces)) { return i }
        return def
    }

    static func optDouble(_ o: [String: Any], _ k: String, _ def: Double) -> Double {
        guard let v = o[k], !(v is NSNull) else { return def }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String, let d = Double(s.trimmingCharacters(in: .whitespaces)) { return d }
        return def
    }

    static func optDoubleNaN(_ o: [String: Any], _ k: String) -> Double {
        guard let v = o[k], !(v is NSNull) else { return Double.nan }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String, let d = Double(s.trimmingCharacters(in: .whitespaces)) { return d }
        return Double.nan
    }
}

/// 读取文本文件 / 包内资源（等价于 SongEntry.readRef 的 "file:" 与 "asset:" 约定）
enum Res {
    /// 应用包 Resources 目录中文件的路径（不带扩展名的查找由调用方拼好带扩展名的相对路径）
    static func bundlePath(_ rel: String) -> String? {
        let ns = rel as NSString
        let dir = ns.deletingLastPathComponent
        let file = ns.lastPathComponent as NSString
        let name = file.deletingPathExtension
        let ext = file.pathExtension
        if dir.isEmpty {
            return Bundle.main.path(forResource: name, ofType: ext.isEmpty ? nil : ext)
        }
        if let p = Bundle.main.path(forResource: name, ofType: ext.isEmpty ? nil : ext, inDirectory: dir) {
            return p
        }
        // 兜底：资源被扁平复制到包根目录时也能找到
        return Bundle.main.path(forResource: name, ofType: ext.isEmpty ? nil : ext)
    }

    static func readBundle(_ rel: String) -> String? {
        guard let p = bundlePath(rel), let d = FileManager.default.contents(atPath: p) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func readFile(_ path: String) -> String? {
        guard let d = FileManager.default.contents(atPath: path) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    /// 按引用读取：asset:xxx → 包内 Resources/xxx；file:/abs/path → 本地路径
    static func readRef(_ ref: String?) -> String? {
        guard let ref = ref else { return nil }
        if ref.hasPrefix("asset:") { return readBundle(String(ref.dropFirst(6))) }
        if ref.hasPrefix("file:") { return readFile(String(ref.dropFirst(5))) }
        return nil
    }
}
