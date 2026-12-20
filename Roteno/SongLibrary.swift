import Foundation

/// 曲目条目：内置曲目或用户导入的谱面。
final class SongEntry {
    var id: String = ""
    var title: String = ""
    var artist: String = ""
    var bpm: Float = 120
    /// 音频相对路径（Resources 内），导入谱面若找不到匹配音频则为 nil（用节拍器代替）
    var audioAsset: String?
    /// 4 个难度的谱面引用：asset:... / file:... / nil 表示该难度不可用
    var chartRefs: [String?] = [nil, nil, nil, nil]
    /// 主题色索引 0..2
    var theme: Int = 0
    var imported: Bool = false
    var noteCountHint: Int = 0
    /// 分组键：同一首歌的不同难度谱面共用一个 songKey，曲库按它合并成一条
    var songKey: String = ""
    /// 各难度谱面自己声明的等级（Lv.），0 = 没声明，按密度估算
    var levelDecl: [Int] = [0, 0, 0, 0]

    private var levelCache: [Int] = [-1, -1, -1, -1]
    private var durCache: [Float] = [-1, -1, -1, -1]

    /// 谱面时长（秒），懒加载并缓存；读不到时返回 0
    func durationSec(_ diff: Int) -> Float {
        if !has(diff) { return 0 }
        if durCache[diff] >= 0 { return durCache[diff] }
        var d: Float = 0
        if let s = Res.readRef(chartRefs[diff]) {
            var errs: [String] = []
            if let c = RotChartParser.parse(s, &errs) {
                c.computeDuration()
                d = c.duration
            }
        }
        durCache[diff] = d
        return d
    }

    /// 由音符密度估算的难度等级（音游惯例的 Lv. 数字）；谱面声明了就用声明的
    func level(_ diff: Int) -> Int {
        if !has(diff) { return 0 }
        if levelDecl[diff] > 0 { return levelDecl[diff] }
        if levelCache[diff] > 0 { return levelCache[diff] }
        let c = noteCount(diff)
        var lv = 1 + Int((Float(c) / 20.0).rounded()) + diff
        if lv > 16 { lv = 16 }
        if lv < 1 { lv = 1 }
        levelCache[diff] = lv
        return lv
    }

    private func noteCount(_ diff: Int) -> Int {
        guard let s = Res.readRef(chartRefs[diff]) else { return 60 }
        var n = 0
        var searchStart = s.startIndex
        while let r = s.range(of: "\"spawnTime\"", range: searchStart..<s.endIndex) {
            n += 1
            searchStart = s.index(r.lowerBound, offsetBy: 11, limitedBy: s.endIndex) ?? s.endIndex
            if searchStart == s.endIndex { break }
        }
        return n
    }

    func has(_ diff: Int) -> Bool {
        return diff >= 0 && diff < 4 && chartRefs[diff] != nil
    }

    func firstAvailable() -> Int {
        for i in 0..<4 where chartRefs[i] != nil { return i }
        return 1
    }

    func loadChart(_ diff: Int) -> ChartData? {
        if !has(diff) { return nil }
        guard let content = Res.readRef(chartRefs[diff]) else { return nil }
        var errs: [String] = []
        if let c = RotChartParser.parse(content, &errs) {
            c.difficulty = diff
            return c
        }
        return nil
    }
}

/// 曲库：内置曲目 + 用户导入谱面
final class SongLibrary {
    var songs: [SongEntry] = []
    /// 内置曲目占用的 曲目键#难度 档位（删除覆盖其上的导入谱面时会恢复内置谱面）
    private var builtInSlots = Set<String>()
    /// 用户删掉的内置档位（asset 文件删不掉，落盘记录哪些内置谱面已移除）
    private var deletedSlots = Set<String>()

    init() { reload() }

    var documentsDir: String {
        let docs = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0]
        return docs
    }

    func chartsDir() -> String {
        let d = (documentsDir as NSString).appendingPathComponent("charts")
        if !FileManager.default.fileExists(atPath: d) {
            try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        }
        return d
    }

    private func indexFile() -> String {
        return (chartsDir() as NSString).appendingPathComponent("chart_index.json")
    }

    private func deletedFile() -> String {
        return (chartsDir() as NSString).appendingPathComponent("chart_deleted.json")
    }

    func reload() {
        songs.removeAll()
        loadDeleted()
        addBuiltIn()
        addImported()
    }

    // ------------------------------------------------------------ 内置档位删除记录

    private func loadDeleted() {
        deletedSlots.removeAll()
        let f = deletedFile()
        guard FileManager.default.fileExists(atPath: f), let content = Res.readFile(f) else { return }
        if let d = content.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: d) as? [Any] {
            for v in arr {
                if let k = v as? String, !k.isEmpty { deletedSlots.insert(k) }
            }
        }
    }

    private func saveDeleted() {
        let arr = Array(deletedSlots)
        if let d = try? JSONSerialization.data(withJSONObject: arr, options: []) {
            try? d.write(to: URL(fileURLWithPath: deletedFile()))
        }
    }

    /// 这个 曲目键 + 难度 的内置谱面是否已被用户删除
    func isSlotDeleted(_ songKey: String, _ diff: Int) -> Bool {
        return deletedSlots.contains("\(songKey)#\(diff)")
    }

    /// 是否删过内置谱面（设置面板据此显示「恢复内置谱面」）
    var hasDeletedSlots: Bool { !deletedSlots.isEmpty }

    /// 恢复所有被删的内置谱面（清空删除记录并重载曲库）
    func restoreBuiltIns() {
        if deletedSlots.isEmpty { return }
        deletedSlots.removeAll()
        saveDeleted()
        reload()
    }

    private func addBuiltIn() {
        // id, title, artist, bpm, audio, theme
        let defs: [(String, String, String, Float, String, Int)] = [
            ("astral_drift", "Astral Drift", "Roteno Sound Lab", 174, "audio/astral_drift.wav", 0),
            ("neon_pulse", "Neon Pulse", "Roteno Sound Lab", 150, "audio/neon_pulse.wav", 1),
            ("crystal_orbit", "Crystal Orbit", "Roteno Sound Lab", 190, "audio/crystal_orbit.wav", 2),
        ]
        for d in defs {
            let e = SongEntry()
            e.id = d.0
            e.title = d.1
            e.artist = d.2
            e.bpm = d.3
            e.audioAsset = d.4
            e.theme = d.5
            e.songKey = SongLibrary.songKeyOf(e.title, e.artist)
            var any = false
            for i in 0..<4 {
                e.chartRefs[i] = "asset:charts/\(e.id)_\(i).rot"
                builtInSlots.insert("\(e.songKey)#\(i)")
                if isSlotDeleted(e.songKey, i) { e.chartRefs[i] = nil }
                else { any = true }
            }
            if any { songs.append(e) }   // 四个内置难度全删光则整行移除
        }
    }

    /// 导入谱面按 songKey 合并：同一首歌的「简单/普通/困难/专家」是同一行的四个槽位，
    /// 而不是四条独立曲目。索引里每条记录 = 一份谱面（songKey + difficulty）。
    private func addImported() {
        let idx = indexFile()
        guard FileManager.default.fileExists(atPath: idx), let content = Res.readFile(idx),
              let data = content.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return }
        var byKey: [String: SongEntry] = [:]
        for s in songs { byKey[s.songKey] = s }

        for v in arr {
            guard let o = v as? [String: Any] else { continue }
            let file = RotChartParser.optString(o, "file", "")
            if file.isEmpty { continue }
            let f = (chartsDir() as NSString).appendingPathComponent(file)
            if !FileManager.default.fileExists(atPath: f) { continue }
            let title = RotChartParser.optString(o, "songName", "Unknown")
            let artist = RotChartParser.optString(o, "artist", "")
            var key = RotChartParser.optString(o, "songKey", "")
            if key.isEmpty { key = SongLibrary.songKeyOf(title, artist) }
            let d = max(0, min(3, RotChartParser.optInt(o, "difficulty", 1)))

            var e = byKey[key]
            if e == nil {
                let ne = SongEntry()
                ne.songKey = key
                ne.id = "imp_\(key)"
                ne.title = title
                ne.artist = artist
                ne.bpm = Float(RotChartParser.optDouble(o, "bpm", 120))
                ne.imported = true
                ne.theme = 1 + (songs.count % 2)
                ne.audioAsset = builtInAudioByName(RotChartParser.optString(o, "audioFile", ""))
                byKey[key] = ne
                songs.append(ne)
                e = ne
            }
            guard let entry = e else { continue }
            entry.chartRefs[d] = "file:\(f)"
            entry.levelDecl[d] = max(0, RotChartParser.optInt(o, "level", 0))
            entry.noteCountHint = max(entry.noteCountHint, RotChartParser.optInt(o, "notes", 0))
            if entry.audioAsset == nil {
                entry.audioAsset = builtInAudioByName(RotChartParser.optString(o, "audioFile", ""))
            }
        }
    }

    private func builtInAudioByName(_ name: String?) -> String? {
        guard let name = name else { return nil }
        let n = name.lowercased()
        if n.contains("astral") { return "audio/astral_drift.wav" }
        if n.contains("neon") { return "audio/neon_pulse.wav" }
        if n.contains("crystal") { return "audio/crystal_orbit.wav" }
        return nil
    }

    private func readIndexArray() -> [Any] {
        let idx = indexFile()
        guard FileManager.default.fileExists(atPath: idx), let s = Res.readFile(idx) else { return [] }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("["), let d = s.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: d) as? [Any] else { return [] }
        return arr
    }

    private func writeIndexArray(_ arr: [Any]) -> Bool {
        guard JSONSerialization.isValidJSONObject(arr),
              let d = try? JSONSerialization.data(withJSONObject: arr, options: []) else { return false }
        do {
            try d.write(to: URL(fileURLWithPath: indexFile()))
            return true
        } catch { return false }
    }

    /// 导入：解析 → 落到指定难度槽位 → 保存 → 更新索引 → 返回曲目（失败返回 nil）。
    /// 同一首歌（曲名 + 艺术家相同）的其它难度会保留，只替换 wantDiff 这一档。
    func importChart(_ json: String, _ displayName: String, _ wantDiff: Int, _ errors: inout [String]) -> SongEntry? {
        guard let c = RotChartParser.parse(json, &errors) else { return nil }

        let d = max(0, min(3, wantDiff))
        let artist = c.artist
        let key = SongLibrary.songKeyOf(c.songName, artist)

        let base = sanitize(c.songName)
        let fname = "\(base)_\(SongLibrary.javaHashHex(key))_d\(d).rot"
        let target = (chartsDir() as NSString).appendingPathComponent(fname)
        do {
            try (json.data(using: .utf8) ?? Data()).write(to: URL(fileURLWithPath: target))
        } catch {
            errors.append("写入本地存储失败：\(error.localizedDescription)")
            return nil
        }

        // 更新索引：删掉同曲同难度的旧记录，再追加这条
        let old = readIndexArray()
        var arr: [Any] = []
        for v in old {
            guard let o = v as? [String: Any] else { continue }
            var k = RotChartParser.optString(o, "songKey", "")
            if k.isEmpty {
                k = SongLibrary.songKeyOf(RotChartParser.optString(o, "songName", ""), RotChartParser.optString(o, "artist", ""))
            }
            let od = max(0, min(3, RotChartParser.optInt(o, "difficulty", 1)))
            if k == key && od == d { continue }   // 覆盖：旧文件记录一并移除
            arr.append(o)
        }
        let o: [String: Any] = [
            "file": fname,
            "songKey": key,
            "songName": c.songName,
            "artist": artist,
            "bpm": Double(c.bpm),
            "notes": c.notes.count,
            "audioFile": c.audioFile,
            "difficulty": d,
            "level": c.level,
            "importedAt": Int(Date().timeIntervalSince1970 * 1000),
        ]
        arr.append(o)
        if !writeIndexArray(arr) {
            errors.append("索引写入失败")
        }

        reload()
        for s in songs where s.songKey == key { return s }
        return nil
    }

    /// 该难度当前显示的谱面是否来自用户导入（file: 引用）
    static func isImported(_ s: SongEntry?, _ diff: Int) -> Bool {
        guard let s = s, diff >= 0, diff < 4, let ref = s.chartRefs[diff] else { return false }
        return ref.hasPrefix("file:")
    }

    /// 批量删除某个曲目勾选的难度（导入谱面与内置谱面都可删）：
    /// - 导入（file:）：删本地 .rot → 从索引剔除记录；
    /// - 内置（asset:）：资产文件不可动，写入删除记录 chart_deleted.json 隐藏该档位。
    /// 全部处理完只重载一次曲库：同曲其它难度保留；删光全部难度则曲目从曲库移除；
    /// 删的是覆盖内置档的导入谱面且该内置档没单独删过 → 恢复成内置谱面。
    /// - Returns: 实际删除的档数；0 表示一个都没删成（原因见 errors）
    @discardableResult
    func deleteCharts(_ song: SongEntry?, _ which: [Bool], _ done: inout [Bool], _ errors: inout [String]) -> Int {
        guard let song = song, which.count >= 4 else { return 0 }
        var deleted = 0
        var anyAsset = false
        var anyFile = false
        var fname: String? = nil
        var fileDiffs = Set<Int>()
        for d in 0..<4 {
            if !which[d] { continue }
            guard let ref = song.chartRefs[d] else { continue }
            if ref.hasPrefix("asset:") {
                deletedSlots.insert("\(song.songKey)#\(d)")
                anyAsset = true
                deleted += 1
                done[d] = true
            } else if ref.hasPrefix("file:") {
                let path = String(ref.dropFirst(5))
                let fm = FileManager.default
                if fm.fileExists(atPath: path) {
                    do { try fm.removeItem(atPath: path) } catch {
                        errors.append("谱面文件删除失败")
                        continue
                    }
                }
                fileDiffs.insert(d)
                fname = (path as NSString).lastPathComponent
                anyFile = true
                deleted += 1
                done[d] = true
            } else {
                errors.append("不支持的谱面来源")
            }
        }
        if deleted == 0 { return 0 }
        if anyAsset { saveDeleted() }
        if anyFile {
            // 更新索引：去掉本次删掉的难度、以及指向被删文件的记录
            let old = readIndexArray()
            var arr: [Any] = []
            for v in old {
                guard let o = v as? [String: Any] else { continue }
                var k = RotChartParser.optString(o, "songKey", "")
                if k.isEmpty {
                    k = SongLibrary.songKeyOf(RotChartParser.optString(o, "songName", ""), RotChartParser.optString(o, "artist", ""))
                }
                let od = max(0, min(3, RotChartParser.optInt(o, "difficulty", 1)))
                if k == song.songKey && fileDiffs.contains(od) { continue }
                if let fn = fname, fn == RotChartParser.optString(o, "file", "") { continue }
                arr.append(o)
            }
            if !writeIndexArray(arr) {
                errors.append("索引写入失败")   // 文件已删，下次载入会跳过该条，不阻断删除
            }
        }
        reload()
        return deleted
    }

    /// 这个分组键 + 难度档位是否有内置谱面
    func hasBuiltIn(_ songKey: String, _ diff: Int) -> Bool {
        return builtInSlots.contains("\(songKey)#\(diff)")
    }

    /// 曲目分组键：曲名 + 艺术家，忽略大小写与非字母数字
    static func songKeyOf(_ title: String, _ artist: String) -> String {
        let a = normPart(title)
        let b = normPart(artist)
        return b.isEmpty ? a : "\(a)_\(b)"
    }

    private static func normPart(_ s: String?) -> String {
        guard let s = s else { return "" }
        var out = String.UnicodeScalarView()
        var cnt = 0
        for ch in s.lowercased().unicodeScalars {
            if cnt >= 40 { break }
            if CharacterSet.alphanumerics.contains(ch) {
                out.append(ch)
                cnt += 1
            }
        }
        return String(out)
    }

    /// 已经存在的同曲条目（含内置曲目），用于导入面板判断"该难度是否已被占用"
    func findByKey(_ key: String) -> SongEntry? {
        for s in songs where s.songKey == key { return s }
        return nil
    }

    private func sanitize(_ name: String) -> String {
        var out = ""
        var cnt = 0
        for ch in name {
            if cnt >= 40 { break }
            if ch == "-" || ch == "_" {
                out.append(ch); cnt += 1
            } else if ch == " " {
                out.append("_"); cnt += 1
            } else if ch.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) }) {
                out.append(ch); cnt += 1
            }
        }
        if out.isEmpty { out = "chart_\(Int(Date().timeIntervalSince1970 * 1000))" }
        return out
    }

    /// 等价于 Java `Integer.toHexString(key.hashCode() & 0xFFFF)`：保证与安卓端落盘文件名一致
    static func javaHashHex(_ s: String) -> String {
        var h: Int32 = 0
        for u in s.utf16 {
            h = h &* 31 &+ Int32(bitPattern: UInt32(u))
        }
        return String(UInt16(truncatingIfNeeded: h), radix: 16)
    }
}
