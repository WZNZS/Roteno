import UIKit
import AVFoundation

protocol SongSelectHost: AnyObject {
    func requestChartFile()
    /// practiceCfg 为 nil = 正常游玩；非 nil = 练习（指定段落与倍速）
    func startGame(_ song: SongEntry, _ diff: Int, _ practiceCfg: PracticeConfig?)
}

/**
 * 选曲界面（全局横屏）：
 * 左侧 = 曲目表（每行「曲名 / 难度」，选中行展开成 圆形曲绘 + 曲名·作曲 + 难度）
 *        + 左下角 设置 / 导入 / 排序
 * 右侧 = 方形封面 + 曲名·作曲 + 难度选择 + 开始（左滑进入练习模式）
 */
final class SongSelectView: UIView {

    private static let MODE_NONE = 0
    private static let MODE_IMPORT = 1
    private static let MODE_SETTINGS = 2
    private static let MODE_PRACTICE = 3
    private static let MODE_DELETE = 4

    private static let ROW_H: CGFloat = 56      // 普通行高（dp）
    private static let ROW_OPEN_H: CGFloat = 104 // 选中行展开高（dp）

    weak var host: SongSelectHost?
    private let library: SongLibrary
    private let records: Records
    private let settings: Settings

    private var W: CGFloat = 0, H: CGFloat = 0
    private var insetTop: CGFloat = 0, insetBottom: CGFloat = 0, insetLeft: CGFloat = 0, insetRight: CGFloat = 0

    private var panelLeft: CGFloat = 0, panelW: CGFloat = 0
    private var listTop: CGFloat = 0, listBottom: CGFloat = 0, listRight: CGFloat = 0
    private var scroll: CGFloat = 0, maxScroll: CGFloat = 0, contentH: CGFloat = 0
    private var toolY: CGFloat = 0, toolH: CGFloat = 0

    private var coverSide: CGFloat = 0, titleY: CGFloat = 0, metaY: CGFloat = 0, diffCapY: CGFloat = 0, diffRowY: CGFloat = 0

    private var rCover = CGRect.zero
    private var rStart = CGRect.zero
    private var rSet = CGRect.zero
    private var rImp = CGRect.zero
    private var rSort = CGRect.zero
    private var rDel = CGRect.zero
    private var rRestore = CGRect.zero
    private var rDiff: [CGRect] = [.zero, .zero, .zero, .zero]
    // 删除面板：4 档难度的勾选行（默认只勾当前难度，可多选）
    private var delSel: [Bool] = [false, false, false, false]
    private var rDelDiff: [CGRect] = [.zero, .zero, .zero, .zero]
    private var rDelAll = CGRect.zero
    private var sheetCard = CGRect.zero
    private var sheetL: CGFloat = 0, sheetR: CGFloat = 0, sheetBottom: CGFloat = 0

    private var selected = 0
    private var diff = 1
    private var sortMode = 0
    private var practiceMode = false      // 开始按钮左滑切换：练习模式
    private var startSwiped = false       // 本次按下是否已通过横滑切换过
    private static let SORT_NAMES = ["默认", "难度", "曲名", "最佳"]

    private var selAnim: [CGFloat] = [CGFloat](repeating: 0, count: 64)
    private var rows: [CGRect] = [CGRect](repeating: .zero, count: 64)
    private var rowCount = 0

    private var rSheetPrimary = CGRect.zero
    private var rSheetGhost = CGRect.zero
    private var rSens: [CGRect] = [.zero, .zero, .zero, .zero]
    private var rInvert = CGRect.zero
    private var rSfx = CGRect.zero
    private var rLatMinus = CGRect.zero
    private var rLatReset = CGRect.zero
    private var rLatPlus = CGRect.zero

    // 导入：目标难度槽位（由谱面声明预选，玩家可改）
    private var rImpDiff: [CGRect] = [.zero, .zero, .zero, .zero]
    private var impDiff = 1
    private var impLevel = 0
    private var impDeclared = false        // 难度是文件声明的（否则是玩家选的）
    private var impOverwrite = false       // 目标槽位已有谱面，导入会覆盖
    private var impMeta = ""               // 时长 · 音符 · BPM 一行摘要
    private var impKey = ""                // 曲名 + 艺术家分组键，判断"同一首歌"

    // 练习：段落轨道 + 倍速
    private static let PRACTICE_SPEEDS: [Float] = [0.5, 0.75, 1, 1.25]
    private var rSeg = CGRect.zero
    private var rSegHit = CGRect.zero
    private var rSpeed: [CGRect] = [.zero, .zero, .zero, .zero]
    private var rPreset: [CGRect] = [.zero, .zero, .zero]
    private var segTotal: Float = 0, segA: Float = 0, segB: Float = 0, segSpeed: Float = 1
    private var segDrag = -1

    private var downX: CGFloat = 0, downY: CGFloat = 0
    private var downTime: CFTimeInterval = 0
    private var dragging = false
    private var downOnStart = false
    private var lastTouchY: CGFloat = 0
    private var flingActive = false
    private var scrollVel: CGFloat = 0
    private var velSamples: [(t: CFTimeInterval, y: CGFloat)] = []

    private var mode = 0
    private var sheetAnim: CGFloat = 0

    private var impName = "", impSize = "", impJson: String? = nil
    private var impPreview = ""
    private var impError = ""
    private var impOk = false

    private var previewPlayer: AVAudioPlayer?
    private var previewIndex = -1

    private var lastTapMs: CFTimeInterval = 0
    private var lastTapIndex = -1
    private var lastFrameTime: CFTimeInterval = 0
    private var timeSec: CFTimeInterval = 0

    private var baseOrder: [SongEntry] = []

    private var link: CADisplayLink?
    private var toastText: String = ""
    private var toastUntil: CFTimeInterval = 0

    // MARK: - init

    init(host: SongSelectHost, library: SongLibrary, records: Records, settings: Settings) {
        self.host = host
        self.library = library
        self.records = records
        self.settings = settings
        super.init(frame: .zero)
        backgroundColor = uiColor(Ui.BG0)
        isOpaque = true
        contentMode = .redraw
        contentScaleFactor = UIScreen.main.scale
        baseOrder = library.songs
        if let e0 = library.songs.first {
            diff = e0.has(1) ? 1 : e0.firstAvailable()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { link?.invalidate() }

    private func readInsets() {
        insetTop = safeAreaInsets.top
        insetBottom = safeAreaInsets.bottom
        insetLeft = safeAreaInsets.left
        insetRight = safeAreaInsets.right
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        readInsets()
        if W > 0 && H > 0 {
            layoutStatic()
            layoutRows()
        }
        setNeedsDisplay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let oldInsets = (insetTop, insetBottom, insetLeft, insetRight)
        readInsets()
        let sizeChanged = abs(bounds.width - W) > 0.5 || abs(bounds.height - H) > 0.5
        let insetsChanged = oldInsets != (insetTop, insetBottom, insetLeft, insetRight)
        if sizeChanged {
            W = bounds.width
            H = bounds.height
        }
        if sizeChanged || insetsChanged {
            layoutStatic()
            layoutRows()
            setNeedsDisplay()
        }
    }

    // MARK: - 布局

    private func layoutStatic() {
        if W <= 0 || H <= 0 { return }
        // 横屏下的刘海/灵动岛占在左右一侧：两栏都收进水平安全区（无刘海设备 inset=0，与安卓完全一致）
        let safeL = insetLeft
        let safeR = max(safeL + 1, W - insetRight)
        panelW = Ui.clamp((safeR - safeL) * 0.455, Ui.dp(320), Ui.dp(470))
        panelLeft = max(safeL, safeR - panelW)
        listRight = panelLeft
        listTop = insetTop + Ui.dp(12)

        toolH = Ui.dp(32)
        toolY = H - insetBottom - Ui.dp(14) - toolH
        listBottom = toolY - Ui.dp(14)

        // 左下角工具：贴边小字，间距 30dp，宽度按文字量出；加上「删除」后窄屏按曲目列剩余宽度收紧间距
        let toolFont = Ui.tf(Ui.dp(11.5), bold: true)
        let kern: CGFloat = 1.6
        let wSet = max(Ui.dp(46), Ui.textWidth("设置", font: toolFont, kern: kern))
        let wImp = max(Ui.dp(46), Ui.textWidth("导入", font: toolFont, kern: kern))
        let wSort = max(Ui.dp(70), Ui.textWidth("排序 " + SongSelectView.SORT_NAMES[sortMode], font: toolFont, kern: kern))
        let wDel = max(Ui.dp(46), Ui.textWidth("删除", font: toolFont, kern: kern))
        let startX = safeL + Ui.dp(20)
        let avail = listRight - Ui.dp(10) - startX - (wSet + wImp + wSort + wDel)
        let gap = min(Ui.dp(30), max(Ui.dp(12), avail / 3))
        var x = startX
        rSet = CGRect(x: x, y: toolY, width: wSet, height: toolH)
        x = rSet.maxX + gap
        rImp = CGRect(x: x, y: toolY, width: wImp, height: toolH)
        x = rImp.maxX + gap
        rSort = CGRect(x: x, y: toolY, width: wSort, height: toolH)
        x = rSort.maxX + gap
        rDel = CGRect(x: x, y: toolY, width: wDel, height: toolH)

        // 右侧面板
        let pad = Ui.dp(24)
        let segL = panelLeft + pad, segR = safeR - pad
        let cTop = insetTop + Ui.dp(18)

        // CTA 先定：贴着面板底，满宽（与难度行、元信息栅格同一条左右边）
        let sh = Ui.dp(54)
        let sBottom = H - insetBottom - Ui.dp(18)
        rStart = CGRect(x: segL, y: sBottom - sh, width: segR - segL, height: sh)

        // 短屏（横屏手机常见 340~370dp 高）整段节奏收紧一档
        let tight = (H - insetBottom) < Ui.dp(400)
        let gTitle = Ui.dp(tight ? 20 : 28)
        let gMeta = Ui.dp(tight ? 24 : 28)
        let gDiff = Ui.dp(tight ? 32 : 38)
        let rowH = Ui.dp(tight ? 42 : 46)

        // 曲绘高度 = min(面板宽留白, 屏高 33%, CTA 顶边以上的剩余空间)
        let stackH = gTitle + gMeta + gDiff + rowH
        let room = rStart.minY - Ui.dp(16) - cTop - stackH
        let sideLimit = max(Ui.dp(64), min(segR - segL, H * 0.33))
        coverSide = min(sideLimit, max(Ui.dp(64), room))
        rCover = CGRect(x: panelLeft + pad, y: cTop, width: coverSide, height: coverSide)

        titleY = rCover.maxY + gTitle
        metaY = titleY + gMeta
        diffRowY = metaY + gDiff

        let cw = (segR - segL - Ui.dp(8) * 3) / 4
        for i in 0..<4 {
            let l = segL + (cw + Ui.dp(8)) * CGFloat(i)
            rDiff[i] = CGRect(x: l, y: diffRowY, width: cw, height: rowH)
        }
    }

    // MARK: - 外部接口

    func reload() {
        library.reload()
        baseOrder = library.songs
        applySort()
        if selected >= library.songs.count { selected = max(0, library.songs.count - 1) }
        setScroll(scroll)
        setNeedsDisplay()
    }

    func onBackPressed() -> Bool {
        if mode != SongSelectView.MODE_NONE {
            mode = SongSelectView.MODE_NONE
            setNeedsDisplay()
            return true
        }
        if previewPlayer != nil {
            stopPreview()
            return true
        }
        return false
    }

    // MARK: - 排序

    private func cycleSort() {
        sortMode = (sortMode + 1) % 4
        applySort()
        scrollToIndex(selected)
        setNeedsDisplay()
    }

    private func applySort() {
        if library.songs.isEmpty { return }
        var keepId: String? = nil
        if selected >= 0 && selected < library.songs.count { keepId = library.songs[selected].id }

        let d = diff
        if sortMode == 0 {
            let cur = library.songs
            var out: [SongEntry] = []
            for e in baseOrder where cur.contains(where: { $0 === e }) { out.append(e) }
            // 新导入、不在快照里的曲目补到末尾
            for e in cur where !out.contains(where: { $0 === e }) { out.append(e) }
            library.songs = out
            if let kid = keepId {
                for i in 0..<library.songs.count where library.songs[i].id == kid { selected = i; break }
            }
            return
        }
        if sortMode == 1 {
            library.songs.sort { a, b in
                let la = a.has(d) ? a.level(d) : 999
                let lb = b.has(d) ? b.level(d) : 999
                if la != lb { return la < lb }
                return a.title.compare(b.title, options: .caseInsensitive) == .orderedAscending
            }
        } else if sortMode == 2 {
            library.songs.sort { a, b in
                a.title.compare(b.title, options: .caseInsensitive) == .orderedAscending
            }
        } else {
            library.songs.sort { a, b in
                let sa = records.get(a.id, d).bestScore
                let sb = records.get(b.id, d).bestScore
                if sa != sb { return sa > sb }
                return a.title.compare(b.title, options: .caseInsensitive) == .orderedAscending
            }
        }
        if let kid = keepId {
            for i in 0..<library.songs.count where library.songs[i].id == kid { selected = i; break }
        }
    }

    private func scrollToIndex(_ idx: Int) {
        var y: CGFloat = 0
        for _ in 0..<min(idx, rowCount) {
            y += Ui.dp(SongSelectView.ROW_H) + Ui.dp(2)
        }
        setScroll(y - Ui.dp(20))
    }

    // MARK: - 列表

    private func layoutRows() {
        rowCount = min(library.songs.count, 64)
        var y = listTop - scroll
        let left = insetLeft + Ui.dp(14)
        let right = listRight - Ui.dp(12)
        let base = Ui.dp(SongSelectView.ROW_H)
        let open = Ui.dp(SongSelectView.ROW_OPEN_H)
        for i in 0..<rowCount {
            let h = base + (open - base) * selAnim[i]
            rows[i] = CGRect(x: left, y: y, width: right - left, height: h)
            y += h
        }
        contentH = (y + scroll) - listTop
        maxScroll = max(0, contentH - (listBottom - listTop) + Ui.dp(10))
    }

    private func setScroll(_ v: CGFloat) {
        scroll = Ui.clamp(v, 0, max(0, maxScroll))
    }

    // MARK: - 试听

    private func togglePreview(_ index: Int) {
        stopPreview()
        guard index >= 0 && index < library.songs.count else { return }
        let s = library.songs[index]
        guard let asset = s.audioAsset, let path = Res.bundlePath(asset) else { return }
        do {
            let p = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
            p.prepareToPlay()
            p.play()
            previewPlayer = p
            previewIndex = index
            let pm = p
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                guard let self = self else { return }
                if self.previewPlayer === pm { self.stopPreview() }
            }
        } catch {
            stopPreview()
        }
    }

    func stopPreview() {
        if let p = previewPlayer {
            p.stop()
            previewPlayer = nil
        }
        previewIndex = -1
        setNeedsDisplay()
    }

    // MARK: - 导入

    func onFilePicked(_ displayName: String, _ sizeBytes: Int64, _ json: String?) {
        impName = displayName
        impSize = String(format: "%.1f KB", Double(sizeBytes) / 1024.0)
        impJson = json
        impError = ""
        impPreview = ""
        impMeta = ""
        impOk = false
        impKey = ""
        impDeclared = false
        if json == nil {
            impError = "无法读取文件内容"
        } else {
            var errs: [String] = []
            if let c = RotChartParser.parse(json, &errs) {
                impPreview = RotChartParser.summary(c)
                impMeta = Ui.mmss(CGFloat(c.duration)) + "   ·   \(c.notes.count) 音符   ·   BPM " + String(Int((c.bpm).rounded()))
                impOk = true
                impKey = SongLibrary.songKeyOf(c.songName, c.artist)
                impDeclared = c.difficulty >= 0
                impDiff = impDeclared ? c.difficulty : firstFreeSlot(impKey)
                impLevel = c.level
            } else {
                var sb = ""
                for i in 0..<min(errs.count, 6) { sb += "· " + errs[i] + "\n" }
                impError = sb.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        refreshImpState()
        mode = SongSelectView.MODE_IMPORT
        sheetAnim = 0
        setNeedsDisplay()
    }

    /// 文件没声明难度时：优先落到同曲第一个空槽，否则普通
    private func firstFreeSlot(_ key: String) -> Int {
        guard let e = library.findByKey(key) else { return 1 }
        for i in 0..<4 where !e.has(i) { return i }
        return 1
    }

    private func doImport() {
        guard impOk, let json = impJson else { return }
        var errs: [String] = []
        if let e = library.importChart(json, impName, impDiff, &errs) {
            mode = SongSelectView.MODE_NONE
            reload()
            for i in 0..<library.songs.count {
                let s2 = library.songs[i]
                if s2.id == e.id || (s2.imported && s2.title == e.title) {
                    selected = i
                    diff = s2.has(impDiff) ? impDiff : s2.firstAvailable()
                    scrollToIndex(i)
                    break
                }
            }
        } else {
            var sb = "导入失败：\n"
            for s in errs { sb += "· " + s + "\n" }
            impError = sb.trimmingCharacters(in: .whitespacesAndNewlines)
            impOk = false
        }
        setNeedsDisplay()
    }

    // MARK: - 触摸

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        let p = t.location(in: self)
        let x = p.x, y = p.y
        if mode != SongSelectView.MODE_NONE {
            if mode == SongSelectView.MODE_PRACTICE {
                handlePracticeTouch(0, x, y)
            }
            return
        }
        downX = x; downY = y
        downTime = CACurrentMediaTime()
        dragging = false
        downOnStart = rStart.contains(p)
        startSwiped = false
        lastTouchY = y
        flingActive = false
        velSamples.removeAll()
        velSamples.append((downTime, y))
        ensureLink()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        let p = t.location(in: self)
        let x = p.x, y = p.y
        if mode != SongSelectView.MODE_NONE {
            if mode == SongSelectView.MODE_PRACTICE { handlePracticeTouch(1, x, y) }
            return
        }
        let now = CACurrentMediaTime()
        velSamples.append((now, y))
        if velSamples.count > 12 { velSamples.removeFirst(velSamples.count - 12) }
        let dy = y - lastTouchY
        lastTouchY = y
        // 在「开始」按钮上横向滑动：左滑 → 练习，右滑 → 普通（只切换形态，不直接开局）
        if downOnStart {
            let dx = x - downX
            if dx < -Ui.dp(26) || dx > Ui.dp(26) {
                let want = dx < 0
                startSwiped = true
                if practiceMode != want { practiceMode = want; tick(0.45); setNeedsDisplay() }
            }
        }
        if !dragging && abs(y - downY) > Ui.dp(6) { dragging = true }
        if dragging && y > listTop - Ui.dp(30) && y < listBottom + Ui.dp(30) {
            flingActive = false
            setScroll(scroll - dy)
            setNeedsDisplay()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        let p = t.location(in: self)
        let x = p.x, y = p.y
        if mode != SongSelectView.MODE_NONE {
            if mode == SongSelectView.MODE_PRACTICE { handlePracticeTouch(2, x, y) }
            else { handleSheetTap(x, y) }
            return
        }
        // 在「开始」按钮上滑动过 → 本次抬手不进入游戏
        if downOnStart && startSwiped {
            velSamples.removeAll()
            return
        }
        let now = CACurrentMediaTime()
        let tap = !dragging && (now - downTime) < 0.42 && abs(x - downX) < Ui.dp(10) && abs(y - downY) < Ui.dp(10)
        if tap {
            handleTap(x, y)
        } else if dragging {
            var vy: CGFloat = 0
            if let first = velSamples.first, let last = velSamples.last, last.t > first.t + 0.001 {
                vy = (last.y - first.y) / CGFloat(last.t - first.t)
            }
            if abs(vy) > 200 {
                scrollVel = -vy
                flingActive = true
                setNeedsDisplay()
            }
        }
        velSamples.removeAll()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        let p = touches.first?.location(in: self) ?? .zero
        if mode != SongSelectView.MODE_NONE {
            if mode == SongSelectView.MODE_PRACTICE { handlePracticeTouch(3, p.x, p.y) }
            return
        }
        dragging = false
        velSamples.removeAll()
    }

    private func handleTap(_ x: CGFloat, _ y: CGFloat) {
        let pt = CGPoint(x: x, y: y)
        if rStart.contains(pt) { onPlay(practiceMode); return }
        for i in 0..<4 {
            if rDiff[i].contains(pt) {
                if selected < library.songs.count && library.songs[selected].has(i) {
                    diff = i
                    tick(0.45)
                    if sortMode == 1 { applySort() }
                    setNeedsDisplay()
                }
                return
            }
        }
        if rSet.contains(pt) {
            mode = SongSelectView.MODE_SETTINGS
            sheetAnim = 0
            tick(0.5)
            setNeedsDisplay()
            return
        }
        if rImp.contains(pt) {
            stopPreview()
            impJson = nil; impName = ""; impSize = ""; impPreview = ""; impError = ""; impOk = false
            impMeta = ""; impKey = ""; impDeclared = false; impOverwrite = false
            impDiff = 1; impLevel = 0
            mode = SongSelectView.MODE_IMPORT
            sheetAnim = 0
            tick(0.5)
            setNeedsDisplay()
            return
        }
        if rSort.contains(pt) {
            tick(0.45)
            cycleSort()
            return
        }
        if rDel.contains(pt) {
            if canDeleteSelected() { openDeleteSheet() }
            else {
                tick(0.3)
                toast(deleteHint())
            }
            return
        }
        if y > listTop - Ui.dp(10) && y < listBottom + Ui.dp(10) {
            for i in 0..<rowCount {
                if rows[i].contains(pt) {
                    let now = CACurrentMediaTime()
                    if lastTapIndex == i && now - lastTapMs < 0.32 {
                        togglePreview(i)
                        lastTapIndex = -1
                    } else {
                        selected = i
                        let s = library.songs[i]
                        if !s.has(diff) { diff = s.firstAvailable() }
                        lastTapIndex = i
                        lastTapMs = now
                        tick(0.4)
                    }
                    setNeedsDisplay()
                    return
                }
            }
        }
    }

    private func onPlay(_ practice: Bool) {
        if library.songs.isEmpty { return }
        let s = library.songs[selected]
        if !s.has(diff) { diff = s.firstAvailable() }
        stopPreview()
        tick(0.7)
        if practice {
            let total = s.durationSec(diff)
            if total > 6 {
                // 先开练习设置面板：段落 + 倍速选完再进
                segTotal = total
                segA = 0
                segB = total
                segSpeed = 1
                segDrag = -1
                mode = SongSelectView.MODE_PRACTICE
                sheetAnim = 0
                setNeedsDisplay()
                return
            }
            host?.startGame(s, diff, PracticeConfig(startSec: 0, endSec: max(1, total), speed: 1))
            return
        }
        host?.startGame(s, diff, nil)
    }

    private func applyPreset(_ i: Int) {
        if i == 0 {
            segA = 0
            segB = segTotal
        } else if i == 1 {
            segA = 0
            segB = max(6, segTotal * 0.5)
        } else {
            segA = segTotal * 0.5
            segB = segTotal
        }
        segA = Ui.clampF(segA, 0, max(0, segTotal - 6))
        segB = Ui.clampF(segB, segA + 6, segTotal)
    }

    /// 菜单点击反馈：压到 0.4~0.7，别盖过打击音；音效关掉时 Sfx 内部直接返回
    private func tick(_ vol: Float) {
        Sfx.play(Sfx.UI, vol, 1)
    }

    // MARK: - 练习面板触摸

    private func segX(_ sec: Float) -> CGFloat {
        if segTotal <= 0 { return rSeg.minX }
        return rSeg.minX + rSeg.width * CGFloat(Ui.clampF(sec / segTotal, 0, 1))
    }

    /// action: 0=down 1=move 2=up 3=cancel
    private func handlePracticeTouch(_ action: Int, _ x: CGFloat, _ y: CGFloat) {
        let pt = CGPoint(x: x, y: y)
        switch action {
        case 0:
            if !rSegHit.contains(pt) {
                segDrag = -1
                return
            }
            let ax = segX(segA), bx = segX(segB)
            segDrag = abs(x - ax) <= abs(x - bx) ? 0 : 1
            dragSeg(x)
            setNeedsDisplay()
        case 1:
            if segDrag >= 0 {
                dragSeg(x)
                setNeedsDisplay()
            }
        case 2, 3:
            if segDrag >= 0 {
                segDrag = -1
                tick(0.4)
                setNeedsDisplay()
            } else if action == 2 {
                handleSheetTap(x, y)
            }
        default: break
        }
    }

    /// 拖动两端手柄：最短 6 秒，两端互相让位
    private func dragSeg(_ x: CGFloat) {
        if segTotal <= 0 || rSeg.width <= 0 { return }
        let minLen = min(segTotal, 6)
        let v = Ui.clampF(Float((x - rSeg.minX) / rSeg.width) * segTotal, 0, segTotal)
        if segDrag == 0 {
            segA = min(v, segB - minLen)
            segA = max(0, segA)
        } else if segDrag == 1 {
            segB = max(v, segA + minLen)
            segB = min(segTotal, segB)
        }
    }

    // MARK: - 导入：难度槽位

    private func setImpDiff(_ d: Int) {
        if impDiff == d { return }
        impDiff = d
        refreshImpState()
        tick(0.45)
        setNeedsDisplay()
    }

    /// 目标槽位是否已有谱面（决定"覆盖"提示），以及该档位的等级
    private func refreshImpState() {
        let exist = impKey.isEmpty ? nil : library.findByKey(impKey)
        impOverwrite = exist != nil && exist!.has(impDiff)
        // 已有谱面自己声明的等级优先于文件里的
        if impOverwrite, let ex = exist, ex.levelDecl[impDiff] > 0 { impLevel = ex.levelDecl[impDiff] }
    }

    private func handleSheetTap(_ x: CGFloat, _ y: CGFloat) {
        let pt = CGPoint(x: x, y: y)
        if mode == SongSelectView.MODE_DELETE {
            let cur = currentSong()
            if rSheetPrimary.contains(pt) {
                if selectedDeleteCount(cur) > 0 { doDelete() }
            } else if rSheetGhost.contains(pt) || !sheetCard.contains(pt) {
                mode = SongSelectView.MODE_NONE
                tick(0.4)
                setNeedsDisplay()
            } else if !rDelAll.isEmpty && rDelAll.contains(pt) {
                if let cur = cur {
                    var all = true
                    for i in 0..<4 where cur.has(i) && !delSel[i] { all = false }
                    for i in 0..<4 { delSel[i] = cur.has(i) && !all }
                    tick(0.45)
                    setNeedsDisplay()
                }
            } else {
                for i in 0..<4 {
                    if rDelDiff[i].contains(pt) {
                        if let cur = cur, cur.has(i) {
                            delSel[i] = !delSel[i]
                            tick(0.45)
                            setNeedsDisplay()
                        }
                        return
                    }
                }
            }
            return
        }
        if mode == SongSelectView.MODE_PRACTICE {
            if rSheetPrimary.contains(pt) {
                if library.songs.isEmpty { return }
                let s = library.songs[selected]
                mode = SongSelectView.MODE_NONE
                tick(0.7)
                host?.startGame(s, diff, PracticeConfig(startSec: segA, endSec: segB, speed: segSpeed))
            } else if rSheetGhost.contains(pt) || !sheetCard.contains(pt) {
                mode = SongSelectView.MODE_NONE
                tick(0.4)
                setNeedsDisplay()
            } else {
                for i in 0..<SongSelectView.PRACTICE_SPEEDS.count {
                    if rSpeed[i].contains(pt) {
                        segSpeed = SongSelectView.PRACTICE_SPEEDS[i]
                        tick(0.45)
                        setNeedsDisplay()
                        return
                    }
                }
                for i in 0..<3 {
                    if rPreset[i].contains(pt) {
                        applyPreset(i)
                        tick(0.45)
                        setNeedsDisplay()
                        return
                    }
                }
            }
            return
        }
        if mode == SongSelectView.MODE_IMPORT {
            for i in 0..<4 {
                if rImpDiff[i].contains(pt) {
                    setImpDiff(i)
                    return
                }
            }
            if rSheetPrimary.contains(pt) {
                if impJson == nil { host?.requestChartFile() }
                else if impOk { doImport() }
            } else if rSheetGhost.contains(pt) || !sheetCard.contains(pt) {
                mode = SongSelectView.MODE_NONE
                tick(0.4)
                setNeedsDisplay()
            }
        } else {
            if !rRestore.isEmpty && rRestore.contains(pt) {
                if library.hasDeletedSlots {
                    library.restoreBuiltIns()
                    reload()
                    selected = max(0, min(selected, library.songs.count - 1))
                    if !library.songs.isEmpty && !library.songs[selected].has(diff) {
                        diff = library.songs[selected].firstAvailable()
                    }
                    tick(0.5)
                    toast("已恢复内置谱面")
                }
                setNeedsDisplay()
                return
            }
            for i in 0..<4 {
                if rSens[i].contains(pt) {
                    let vals: [Float] = [0.5, 1.0, 1.5, 2.0]
                    settings.setGyroSensitivity(vals[i])
                    tick(0.45)
                    setNeedsDisplay()
                    return
                }
            }
            if rInvert.contains(pt) {
                settings.setGyroInvert(!settings.gyroInvert())
                tick(0.45)
                setNeedsDisplay()
                return
            }
            if rLatMinus.contains(pt) {
                settings.setAudioLatency(settings.audioLatency() - 0.01)
                tick(0.4)
                setNeedsDisplay()
                return
            }
            if rLatPlus.contains(pt) {
                settings.setAudioLatency(settings.audioLatency() + 0.01)
                tick(0.4)
                setNeedsDisplay()
                return
            }
            if rLatReset.contains(pt) {
                settings.setAudioLatency(0)
                tick(0.45)
                setNeedsDisplay()
                return
            }
            if rSfx.contains(pt) {
                let v = !settings.sfxEnabled()
                settings.setSfxEnabled(v)
                Sfx.setEnabled(v)
                if v { Sfx.play(Sfx.TAP, 1, 1) }
                setNeedsDisplay()
                return
            }
            if rSheetGhost.contains(pt) || !sheetCard.contains(pt) {
                mode = SongSelectView.MODE_NONE
                tick(0.4)
                setNeedsDisplay()
            }
        }
    }

    // MARK: - 帧循环

    private func ensureLink() {
        if link == nil {
            let l = CADisplayLink(target: self, selector: #selector(onFrame))
            l.add(to: .main, forMode: .common)
            link = l
        }
    }

    private func stopLinkIfIdle() {
        if previewPlayer == nil && !flingActive {
            // 仍然保留一帧的余量：动画收敛后下一帧自动停
        }
    }

    @objc private func onFrame() {
        setNeedsDisplay()
    }

    private func toast(_ msg: String) {
        toastText = msg
        toastUntil = CACurrentMediaTime() + 1.6
        ensureLink()
        setNeedsDisplay()
    }

    // MARK: - 绘制

    private func boldFont(_ size: CGFloat) -> UIFont { Ui.tf(Ui.dp(size), bold: true) }
    private func medFont(_ size: CGFloat) -> UIFont { Ui.tf(Ui.dp(size), medium: true) }
    private func numFont(_ size: CGFloat) -> UIFont { Ui.nf(Ui.dp(size), bold: true) }
    private func col(_ argb: UInt32) -> UIColor { uiColor(argb) }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext(), W > 0 else { return }

        let now = CACurrentMediaTime()
        var dt: CGFloat = 0.016
        if lastFrameTime != 0 {
            dt = CGFloat(now - lastFrameTime)
            if dt < 0 { dt = 0.001 }
            if dt > 0.05 { dt = 0.05 }
        }
        lastFrameTime = now
        timeSec += Double(dt)

        var anim = false
        if flingActive {
            scrollVel *= CGFloat(exp(Double(-3.4 * dt)))
            let before = scroll
            setScroll(scroll + scrollVel * dt)
            if abs(scrollVel) < 30 || (scroll == before) { flingActive = false }
            anim = true
        }
        let k = min(1, dt * 12)
        for i in 0..<rowCount {
            let target: CGFloat = (i == selected) ? 1 : 0
            if abs(selAnim[i] - target) > 0.004 {
                selAnim[i] += (target - selAnim[i]) * k
                anim = true
            } else { selAnim[i] = target }
        }
        let st: CGFloat = (mode != SongSelectView.MODE_NONE) ? 1 : 0
        if abs(sheetAnim - st) > 0.004 {
            sheetAnim += (st - sheetAnim) * min(1, dt * 12)
            anim = true
        } else { sheetAnim = st }

        layoutStatic()
        layoutRows()

        // 背景
        c.setFillColor(col(Ui.BG0).cgColor)
        c.fill(CGRect(x: 0, y: 0, width: W, height: H))

        drawPanel(c)

        c.saveGState()
        c.clip(to: CGRect(x: 0, y: listTop - Ui.dp(2), width: listRight, height: (listBottom + Ui.dp(2)) - (listTop - Ui.dp(2))))
        for i in 0..<rowCount {
            if rows[i].maxY < listTop - Ui.dp(30) || rows[i].minY > listBottom + Ui.dp(30) { continue }
            drawRow(c, i)
        }
        c.restoreGState()

        drawFade(c)
        drawToolbar(c)

        if rowCount == 0 {
            Ui.textCenter(c, "曲库为空", (insetLeft + listRight) / 2, listTop + Ui.dp(60),
                          font: medFont(12), color: col(Ui.TEXT3))
        }
        if mode != SongSelectView.MODE_NONE { drawSheet(c) }

        // Toast
        if !toastText.isEmpty && now < toastUntil {
            let f = medFont(12)
            let tw = Ui.textWidth(toastText, font: f)
            let pw = tw + Ui.dp(32), phh = Ui.dp(34)
            let safeW = W - insetLeft - insetRight
            let tr = CGRect(x: insetLeft + (safeW - pw) / 2, y: H - insetBottom - Ui.dp(96), width: pw, height: phh)
            Ui.fillRoundRect(c, tr, radius: phh / 2, uiColor(0xFF2A2A2E, alpha: 0.94))
            Ui.textCenter(c, toastText, tr.midX, tr.midY + Ui.dp(4.2), font: f, color: col(Ui.TEXT))
            anim = true
        } else if !toastText.isEmpty && now >= toastUntil {
            toastText = ""
        }

        // 动画控制：需要动画或试听中则保持帧循环，否则停掉
        if anim || previewPlayer != nil {
            ensureLink()
        } else if link != nil && toastText.isEmpty {
            link?.invalidate()
            link = nil
            lastFrameTime = 0
        }
    }

    private func drawFade(_ c: CGContext) {
        Ui.linearGradient(c, clip: CGRect(x: 0, y: listTop - Ui.dp(2), width: listRight, height: Ui.dp(18)),
                          colors: [col(Ui.BG0), uiColor(0x000D0C0B)], locations: [0, 1],
                          start: CGPoint(x: 0, y: listTop - Ui.dp(2)), end: CGPoint(x: 0, y: listTop + Ui.dp(16)))
        Ui.linearGradient(c, clip: CGRect(x: 0, y: listBottom - Ui.dp(22), width: listRight, height: Ui.dp(22)),
                          colors: [uiColor(0x000D0C0B), col(Ui.BG0)], locations: [0, 1],
                          start: CGPoint(x: 0, y: listBottom - Ui.dp(22)), end: CGPoint(x: 0, y: listBottom))
    }

    // MARK: - 左：曲目行

    private func drawRow(_ c: CGContext, _ i: Int) {
        let s = library.songs[i]
        let r = rows[i]
        let a = selAnim[i]
        let dc = Ui.DIFF_COLORS[diff]

        // 选中 = 整行底色（左侧出血到安全区边）+ 右倾色条
        if a > 0.02 {
            Ui.fillRect(c, CGRect(x: insetLeft, y: r.minY, width: r.maxX - insetLeft, height: r.height), uiColor(Ui.SURF, alpha: a))

            let bw = Ui.dp(6)
            let sk = Ui.dp(12)
            let bx = insetLeft
            let p = CGMutablePath()
            p.move(to: CGPoint(x: bx + bw + sk, y: r.minY))
            p.addLine(to: CGPoint(x: bx + bw * 2 + sk, y: r.minY))
            p.addLine(to: CGPoint(x: bx + bw * 2, y: r.maxY))
            p.addLine(to: CGPoint(x: bx + bw, y: r.maxY))
            p.closeSubpath()
            Ui.fillPath(c, p, uiColor(dc, alpha: a))
        }

        // 行分隔线
        Ui.fillRect(c, CGRect(x: r.minX, y: r.maxY - 1, width: r.width, height: 1), col(0x22F0E8DC))

        let lv = s.level(diff)
        let has = s.has(diff)

        // 右侧难度：色点 + 数字，色相即难度
        let dx = r.maxX - Ui.dp(12)
        let numSize = 13 + 3 * a
        let numF = numFont(numSize)
        let lvStr = lv > 0 ? String(lv) : "—"
        let lvBase = r.midY + Ui.dp(4.6 + 6 * a)
        Ui.drawText(c, lvStr, x: dx, y: lvBase, font: numF, color: has ? col(dc) : col(Ui.TEXT3), align: .right)
        if has {
            let nw = Ui.textWidth(lvStr, font: numF)
            let ds = Ui.dp(3 + 1.8 * a)
            let dcy = lvBase - Ui.dp(numSize) * 0.35
            Ui.fillRect(c, CGRect(x: dx - nw - Ui.dp(9) - ds, y: dcy - ds * 0.5, width: ds, height: ds), uiColor(dc, alpha: 0.9))
        }

        if a < 0.5 {
            // 收起：只有曲名
            let f = boldFont(15)
            let tx = r.minX + Ui.dp(14)
            let maxW = dx - Ui.dp(48) - tx
            Ui.drawText(c, s.title, x: tx, y: r.midY + Ui.dp(5.2), font: f,
                        color: a > 0.02 ? col(Ui.TEXT) : col(0xFFC9BFB0), maxWidth: maxW)
            drawPreviewTag(c, s, i, tx, r.midY + Ui.dp(5.2), maxW, f)
        } else {
            // 展开：方形曲绘 + 曲名 / 状态
            let side = Ui.dp(52) * min(1, (a - 0.5) * 2 + 0.6)
            let cl = r.minX + Ui.dp(14) + (Ui.dp(52) - side) * 0.5
            let cover = CGRect(x: cl, y: r.midY - side * 0.5, width: side, height: side)
            drawCoverArt(c, cover, s, a)

            let tx = r.minX + Ui.dp(14) + Ui.dp(52) + Ui.dp(16)
            let maxW = dx - Ui.dp(52) - tx
            let fB = boldFont(17)
            Ui.drawText(c, s.title, x: tx, y: r.midY - Ui.dp(3), font: fB, color: col(Ui.TEXT), maxWidth: maxW)
            let fS = medFont(10.5)
            var sub = s.imported ? "已导入" : "内置曲目"
            if SongLibrary.isImported(s, diff) { sub = sub + "  ·  当前难度为导入谱面" }
            Ui.drawText(c, sub, x: tx, y: r.midY + Ui.dp(15), font: fS, color: col(Ui.TEXT2), maxWidth: maxW)
            drawPreviewTag(c, s, i, tx, r.midY + Ui.dp(15), maxW, fS)
        }
    }

    private func drawPreviewTag(_ c: CGContext, _ s: SongEntry, _ i: Int, _ tx: CGFloat, _ baseY: CGFloat,
                                _ maxW: CGFloat, _ measure: UIFont) {
        if previewIndex != i { return }
        let tw = Ui.textWidth(Ui.fitText(s.title, font: measure, maxWidth: maxW), font: measure)
        let f = medFont(8)
        Ui.fillCircle(c, cx: tx + tw + Ui.dp(10), cy: baseY - Ui.dp(3), r: Ui.dp(1.8), col(Ui.ACCENT))
        Ui.drawText(c, "试听", x: tx + tw + Ui.dp(15), y: baseY, font: f, color: col(Ui.ACCENT))
    }

    private func themeColor(_ theme: Int) -> UInt32 {
        switch theme {
        case 1: return 0xFFC25A6E
        case 2: return 0xFF7C9E63
        default: return 0xFFC08A3E
        }
    }

    /// 方形曲绘：一抹斜光 + 一道细线 + 一环，底缘压难度色。列表与主面板共用
    private func drawCoverArt(_ c: CGContext, _ box: CGRect, _ s: SongEntry, _ glow: CGFloat) {
        let ac = themeColor(s.theme)
        let l = box.minX, t = box.minY, w = box.width, h = box.height
        let dir = s.theme % 2 == 0 ? 1 : -1
        let bar = max(2, Ui.dp(3) * min(1, w / Ui.dp(120)))

        Ui.fillRect(c, box, col(0xFF141419))

        c.saveGState()
        c.clip(to: box)

        let p1 = CGMutablePath()
        p1.move(to: CGPoint(x: l - w * 0.15, y: t + h * 0.58))
        p1.addLine(to: CGPoint(x: l + w * 1.15, y: t + h * 0.20))
        p1.addLine(to: CGPoint(x: l + w * 1.15, y: t + h * 0.34))
        p1.addLine(to: CGPoint(x: l - w * 0.15, y: t + h * 0.72))
        p1.closeSubpath()
        Ui.fillPath(c, p1, uiColor(ac, alpha: 0.26 + 0.22 * glow))

        let p2 = CGMutablePath()
        p2.move(to: CGPoint(x: l - w * 0.15, y: t + h * 0.80))
        p2.addLine(to: CGPoint(x: l + w * 1.15, y: t + h * 0.42))
        p2.addLine(to: CGPoint(x: l + w * 1.15, y: t + h * 0.455))
        p2.addLine(to: CGPoint(x: l - w * 0.15, y: t + h * 0.835))
        p2.closeSubpath()
        Ui.fillPath(c, p2, uiColor(ac, alpha: 0.42))

        Ui.strokeCircle(c, cx: l + w * (dir > 0 ? 0.70 : 0.30), cy: t + h * 0.30, r: w * 0.26,
                        uiColor(ac, alpha: 0.26 + 0.34 * glow), width: Ui.dp(1.2))
        c.restoreGState()

        // 底缘：当前难度色
        Ui.fillRect(c, CGRect(x: l, y: t + h - bar, width: w, height: bar), col(Ui.DIFF_COLORS[diff]))

        Ui.strokeRect(c, box.insetBy(dx: 0.5, dy: 0.5), col(0x33F0E8DC), width: Ui.dp(1))
    }

    // MARK: - 左下：工具栏

    private func drawToolbar(_ c: CGContext) {
        drawToolBtn(c, rSet, "设置", false, Ui.TEXT3)
        drawToolBtn(c, rImp, "导入", false, Ui.TEXT3)
        drawToolBtn(c, rSort, "排序 " + SongSelectView.SORT_NAMES[sortMode], sortMode != 0, Ui.TEXT3)
        drawToolBtn(c, rDel, "删除", false, canDeleteSelected() ? Ui.TEXT2 : 0xFF3F3A35)
    }

    private func drawToolBtn(_ c: CGContext, _ r: CGRect, _ label: String, _ active: Bool, _ idleColor: UInt32) {
        var tx = r.minX
        if active {
            let s = Ui.dp(4)
            Ui.fillRect(c, CGRect(x: r.minX, y: r.midY - s * 0.5 - Ui.dp(1.5), width: s, height: s), col(Ui.ACCENT))
            tx += Ui.dp(11)
        }
        Ui.drawText(c, label, x: tx, y: r.midY + Ui.dp(4), font: boldFont(11.5),
                    color: active ? col(Ui.TEXT) : col(idleColor), kern: 1.6)
    }

    // MARK: - 右：信息面板

    private func drawPanel(_ c: CGContext) {
        Ui.fillRect(c, CGRect(x: panelLeft, y: 0, width: W - panelLeft, height: H), col(0xFF0E0E10))
        Ui.fillRect(c, CGRect(x: panelLeft, y: 0, width: 1, height: H), col(0x1FF0E8DC))

        // 面板右上角一组很淡的装饰环
        let dr = panelW * 0.62
        Ui.strokeCircle(c, cx: W, cy: dr * 0.18, r: dr, col(0x0AFFFFFF), width: Ui.dp(1))
        Ui.strokeCircle(c, cx: W, cy: dr * 0.18, r: dr * 1.34, col(0x06FFFFFF), width: Ui.dp(1))

        guard let s = library.songs.isEmpty ? nil : library.songs[min(selected, library.songs.count - 1)] else { return }
        let pad = Ui.dp(24)
        let left = panelLeft + pad
        let maxW = max(1, (W - insetRight - pad) - left)

        drawCoverArt(c, rCover, s, 1)

        // 曲名（不显示作者）
        Ui.drawText(c, s.title, x: left, y: titleY, font: boldFont(20), color: col(Ui.TEXT), maxWidth: maxW)

        // 元信息三栏栅格：BPM / LENGTH / BEST
        let rec = records.get(s.id, diff)
        let mk = ["BPM", "LENGTH", "BEST"]
        let mv = [
            String(Int(s.bpm)),
            Ui.mmss(CGFloat(s.durationSec(diff))),
            rec.bestScore > 0 ? String(rec.bestScore) : "—"
        ]
        let mw = maxW / 3
        for i in 0..<3 {
            let cx0 = left + mw * CGFloat(i)
            if i > 0 {
                Ui.fillRect(c, CGRect(x: cx0 - Ui.dp(12), y: metaY - Ui.dp(10), width: 1, height: Ui.dp(24)), col(0x28F0E8DC))
            }
            Ui.drawText(c, mk[i], x: cx0, y: metaY, font: medFont(8), color: col(Ui.TEXT3), kern: 1.3)
            Ui.drawText(c, mv[i], x: cx0, y: metaY + Ui.dp(18), font: numFont(15), color: col(0xFFD8D0C3), maxWidth: mw - Ui.dp(16))
        }

        // 难度：4 等宽块，选中填难度色 + 深字，未选沿用底色 + 难度色 86% 字
        for i in 0..<4 {
            let r = rDiff[i]
            let avail = s.has(i)
            let on = i == diff && avail
            let cc = Ui.DIFF_COLORS[i]
            if on {
                Ui.fillRect(c, r, col(cc))
            } else {
                Ui.fillRect(c, r, col(avail ? Ui.SURF : 0xFF111113))
            }
            Ui.textCenter(c, Ui.DIFF_NAMES[i], r.midX, r.midY + Ui.dp(4.6), font: boldFont(13),
                          color: on ? col(0xFF0B0C0C) : (avail ? uiColor(cc, alpha: 0.86) : col(0xFF45403A)))
        }

        // 开始 / 练习（在按钮上左滑切换，右滑切回）：左端斜切
        let hasDiff = s.has(diff)
        let btnColor: UInt32 = !hasDiff ? 0xFF1B1B1E : (practiceMode ? 0xFF8A5F22 : Ui.ACCENT)
        let sk = rStart.width * 0.06
        let p = CGMutablePath()
        p.move(to: CGPoint(x: rStart.minX + sk, y: rStart.minY))
        p.addLine(to: CGPoint(x: rStart.maxX, y: rStart.minY))
        p.addLine(to: CGPoint(x: rStart.maxX, y: rStart.maxY))
        p.addLine(to: CGPoint(x: rStart.minX, y: rStart.maxY))
        p.closeSubpath()
        Ui.fillPath(c, p, col(btnColor))

        Ui.textCenter(c, practiceMode ? "练习" : "开始", rStart.midX + Ui.dp(2), rStart.midY + Ui.dp(6),
                      font: boldFont(17), color: hasDiff ? col(0xFFFFF6EC) : col(0xFF7A7264), kern: 4)
    }

    // MARK: - 面板（设置 / 导入 / 练习 / 删除）

    private func drawSheet(_ c: CGContext) {
        let e = Ui.easeOutCubic(sheetAnim)
        Ui.fillRect(c, CGRect(x: 0, y: 0, width: W, height: H), uiColor(0xFF0A0908, alpha: 0.80 * e))

        let phDp: CGFloat
        if mode == SongSelectView.MODE_PRACTICE { phDp = 306 }
        else if mode == SongSelectView.MODE_IMPORT { phDp = impOk ? 330 : 272 }
        else if mode == SongSelectView.MODE_DELETE { phDp = 360 }
        else { phDp = 312 }
        let ph = Ui.dp(phDp)
        let safeW = W - insetLeft - insetRight
        let maxCardW: CGFloat = mode == SongSelectView.MODE_SETTINGS ? 430 : (mode == SongSelectView.MODE_DELETE ? 480 : 560)
        let cardW = min(safeW * 0.70, Ui.dp(maxCardW))
        let cardH = min(H - insetTop - insetBottom - Ui.dp(16), ph)
        let left = insetLeft + (safeW - cardW) / 2
        let top = (H - cardH) / 2 + (1 - e) * (cardH * 0.55 + Ui.dp(30))
        sheetBottom = top + cardH
        sheetL = left
        sheetR = left + cardW
        sheetCard = CGRect(x: left, y: top, width: cardW, height: cardH)

        let cardRect = CGRect(x: left, y: top, width: cardW, height: cardH)
        Ui.fillCutRect(c, cardRect, cut: Ui.dp(14), col(0xFF141416))
        Ui.strokeCutRect(c, cardRect, cut: Ui.dp(14), col(0x26F0E8DC), width: Ui.dp(1))

        rRestore = .zero
        if mode == SongSelectView.MODE_IMPORT { drawImportSheet(c, top) }
        else if mode == SongSelectView.MODE_PRACTICE { drawPracticeSheet(c, top) }
        else if mode == SongSelectView.MODE_DELETE { drawDeleteSheet(c, top) }
        else { drawSettingsSheet(c, top) }

        if mode == SongSelectView.MODE_SETTINGS {
            // 右上角关闭：×
            let s2 = Ui.dp(34)
            rSheetGhost = CGRect(x: sheetR - Ui.dp(14) - s2, y: top + Ui.dp(14), width: s2, height: s2)
            let mx = rSheetGhost.midX, my = rSheetGhost.midY, k2 = Ui.dp(6)
            Ui.line(c, x1: mx - k2, y1: my - k2, x2: mx + k2, y2: my + k2, col(0x45F0E8DC), width: Ui.dp(1.2))
            Ui.line(c, x1: mx + k2, y1: my - k2, x2: mx - k2, y2: my + k2, col(0x45F0E8DC), width: Ui.dp(1.2))
        } else {
            Ui.strokeRect(c, rSheetGhost, col(0x33F0E8DC), width: Ui.dp(1))
            Ui.textCenter(c, "取消", rSheetGhost.midX, rSheetGhost.midY + Ui.dp(4.6), font: boldFont(13), color: col(Ui.TEXT2))
        }
    }

    private func drawImportSheet(_ c: CGContext, _ top: CGFloat) {
        let x = sheetL + Ui.dp(20)
        let rx = sheetR - Ui.dp(20)
        var y = top + Ui.dp(40)
        let fTitle = boldFont(17)
        Ui.drawText(c, "导入谱面", x: x, y: y, font: fTitle, color: col(Ui.TEXT), kern: 2)
        let titleW = Ui.textWidth("导入谱面", font: fTitle, kern: 2)
        Ui.drawText(c, "支持 .rot 与 .json", x: x + titleW + Ui.dp(12), y: y, font: medFont(9.5), color: col(Ui.TEXT3))

        // 拖放区吃掉卡片剩余高度；读入文件后要给「目标难度」这一行让位
        y += Ui.dp(18)
        let btnTop = sheetBottom - Ui.dp(54)
        var reserve: CGFloat = 0
        if impOk { reserve = Ui.dp(104) }
        else if !impError.isEmpty {
            reserve = CGFloat(min(impError.components(separatedBy: "\n").count, 5)) * Ui.dp(15) + Ui.dp(10)
        }
        let dzBottom = btnTop - Ui.dp(16) - reserve
        let dzH = max(Ui.dp(62), dzBottom - y)
        let dz = CGRect(x: x, y: y, width: rx - x, height: dzH)
        Ui.fillCutRect(c, dz, cut: Ui.dp(18), col(0xFF17171A))
        Ui.strokeCutRectDash(c, dz, cut: Ui.dp(18), col(0x3AF0E8DC), width: Ui.dp(1), dash: [Ui.dp(7), Ui.dp(6)])

        if impJson == nil {
            Ui.textCenter(c, "选择一个谱面文件", dz.midX, dz.midY + Ui.dp(4), font: medFont(12), color: col(Ui.TEXT2))
            Ui.textCenter(c, "同一首歌可分 4 档难度上传 · 同档重复上传会替换旧谱",
                          dz.midX, dz.maxY - Ui.dp(16), font: medFont(9), color: col(Ui.TEXT3))
        } else {
            Ui.textCenter(c, impName, dz.midX, dz.midY - Ui.dp(2), font: medFont(12), color: col(Ui.TEXT),
                          maxWidth: dz.width - Ui.dp(24))
            Ui.textCenter(c, impSize + "   " + (impOk ? "校验通过" : "校验失败"),
                          dz.midX, dz.midY + Ui.dp(17), font: medFont(9.5),
                          color: impOk ? col(Ui.DIFF_COLORS[0]) : col(Ui.RED))
        }

        let ty = dz.maxY
        if impOk {
            // 摘要一行：时长 · 音符 · BPM
            Ui.drawText(c, impMeta, x: x, y: ty + Ui.dp(20), font: medFont(10), color: col(Ui.TEXT2), maxWidth: rx - x)
            drawImportDiffRow(c, x, rx, ty + Ui.dp(41))
        } else if !impError.isEmpty {
            let lines = impError.components(separatedBy: "\n")
            let ey = ty + Ui.dp(20)
            for i in 0..<min(lines.count, 5) {
                Ui.drawText(c, lines[i], x: x, y: ey + CGFloat(i) * Ui.dp(15), font: medFont(10), color: col(0xFFD98A78), maxWidth: rx - x)
            }
        }

        let total = rx - x
        let pw2 = (total - Ui.dp(12)) * 0.62
        rSheetPrimary = CGRect(x: x, y: sheetBottom - Ui.dp(54), width: pw2, height: Ui.dp(40))
        rSheetGhost = CGRect(x: x + pw2 + Ui.dp(12), y: sheetBottom - Ui.dp(54), width: rx - (x + pw2 + Ui.dp(12)), height: Ui.dp(40))
        let active = impOk || impJson == nil
        if active {
            Ui.fillSkewLeft(c, rSheetPrimary, skew: Ui.dp(10), col(Ui.ACCENT))
        } else {
            Ui.strokeRect(c, rSheetPrimary, col(0x26F0E8DC), width: Ui.dp(1))
        }
        let label = impJson == nil ? "选择文件" : (impOverwrite ? "确认替换" : "确认导入")
        Ui.textCenter(c, label, rSheetPrimary.midX, rSheetPrimary.midY + Ui.dp(5), font: boldFont(14),
                      color: active ? col(0xFFFBF3E8) : col(0xFF6B6255))
    }

    /// 导入面板的「目标难度」行：四档等宽块
    private func drawImportDiffRow(_ c: CGContext, _ x: CGFloat, _ rx: CGFloat, _ baseY: CGFloat) {
        let fTiny = medFont(9)
        Ui.drawText(c, "目标难度", x: x, y: baseY, font: fTiny, color: col(Ui.TEXT3), kern: 1.2)
        Ui.textRight(c, impDeclared ? "谱面已声明" : "谱面未声明 · 请指定", rx, baseY, font: fTiny,
                     color: impDeclared ? col(Ui.TEXT3) : col(0xFFC4883C))

        let by = baseY + Ui.dp(7), bh = Ui.dp(42)
        let gap = Ui.dp(8)
        let bw = ((rx - x) - gap * 3) / 4
        let exist = impKey.isEmpty ? nil : library.findByKey(impKey)
        for i in 0..<4 {
            let r = CGRect(x: x + (bw + gap) * CGFloat(i), y: by, width: bw, height: bh)
            rImpDiff[i] = r
            let on = i == impDiff
            Ui.fillRect(c, r, col(on ? Ui.DIFF_COLORS[i] : Ui.SURF))

            Ui.textCenter(c, Ui.DIFF_NAMES[i], r.midX, by + Ui.dp(18), font: boldFont(11.5),
                          color: on ? col(0xFF0B0C0C) : uiColor(Ui.DIFF_COLORS[i], alpha: 0.86))

            let sub: String
            if on { sub = impLevel > 0 ? "Lv.\(impLevel)" : "Lv.自动" }
            else if let ex = exist, ex.has(i) { sub = "已有" }
            else { sub = "空" }
            Ui.textCenter(c, sub, r.midX, by + Ui.dp(32), font: fTiny,
                          color: on ? uiColor(0x0B0C0C, alpha: 0.70) : col(Ui.TEXT3))
        }

        let hy = by + bh + Ui.dp(17)
        if impOverwrite {
            Ui.drawText(c, "「\(Ui.DIFF_NAMES[impDiff])」已有谱面，确认后替换旧谱", x: x, y: hy,
                        font: medFont(9.5), color: col(0xFFC4883C), maxWidth: rx - x)
        } else {
            Ui.drawText(c, "将存入「\(Ui.DIFF_NAMES[impDiff])」档，曲库中按难度切换", x: x, y: hy,
                        font: medFont(9.5), color: col(Ui.TEXT3), maxWidth: rx - x)
        }
    }

    /// 练习面板：段落轨道（拖两端）+ 常用段落 + 倍速
    private func drawPracticeSheet(_ c: CGContext, _ top: CGFloat) {
        let x = sheetL + Ui.dp(22)
        let rx = sheetR - Ui.dp(22)
        let totalW = rx - x
        let song = library.songs.isEmpty ? nil : library.songs[min(selected, library.songs.count - 1)]

        Ui.drawText(c, "练习模式", x: x, y: top + Ui.dp(40), font: boldFont(17), color: col(Ui.TEXT), kern: 2)
        if let song = song {
            let fTiny = medFont(9.5)
            Ui.textRight(c, song.title + "  ·  " + Ui.DIFF_NAMES[diff], rx, top + Ui.dp(40), font: fTiny,
                         color: col(Ui.TEXT3), kern: 1.2, maxWidth: totalW - Ui.dp(64))
        }
        Ui.fillRect(c, CGRect(x: x, y: top + Ui.dp(54), width: rx - x, height: 1), col(0x24F0E8DC))

        // —— 段落：一条轨道，拖动两端
        let ly = top + Ui.dp(78)
        Ui.drawText(c, "练习段落", x: x, y: ly, font: medFont(11), color: col(Ui.TEXT2))
        Ui.textRight(c, Ui.mmss(CGFloat(segA)) + " – " + Ui.mmss(CGFloat(segB)), rx, ly, font: numFont(11), color: col(Ui.ACCENT))

        let ty = top + Ui.dp(88), th = Ui.dp(16)
        rSeg = CGRect(x: x, y: ty, width: rx - x, height: th)
        rSegHit = CGRect(x: x - Ui.dp(4), y: ty - Ui.dp(16), width: totalW + Ui.dp(8), height: th + Ui.dp(32))

        Ui.fillRect(c, rSeg, col(0xFF101012))
        // 刻度：十等分
        for i in 1..<10 {
            let tx = x + rSeg.width * CGFloat(i) / 10
            Ui.fillRect(c, CGRect(x: tx, y: ty, width: Ui.dp(1), height: th), col(0x22F0E8DC))
        }
        let ax = segX(segA), bx = segX(segB)
        Ui.fillRect(c, CGRect(x: ax, y: ty, width: bx - ax, height: th), col(Ui.ACCENT))

        // 两端手柄：竖向白条，超出轨道上下各 6dp
        let hw = Ui.dp(6)
        Ui.fillRect(c, CGRect(x: ax - hw * 0.5, y: ty - Ui.dp(6), width: hw, height: th + Ui.dp(12)), col(0xFFF2ECE1))
        Ui.fillRect(c, CGRect(x: bx - hw * 0.5, y: ty - Ui.dp(6), width: hw, height: th + Ui.dp(12)), col(0xFFF2ECE1))

        let fNum9 = numFont(9)
        Ui.textCenter(c, Ui.mmss(CGFloat(segA)), Ui.clamp(ax, x + Ui.dp(16), rx - Ui.dp(16)),
                      ty + th + Ui.dp(15), font: fNum9, color: col(Ui.TEXT3))
        Ui.textCenter(c, Ui.mmss(CGFloat(segB)), Ui.clamp(bx, x + Ui.dp(16), rx - Ui.dp(16)),
                      ty + th + Ui.dp(15), font: fNum9, color: col(Ui.TEXT2))

        // —— 常用段落
        let presetNames = ["整曲", "前半", "后半"]
        let py = ty + th + Ui.dp(30), ph2 = Ui.dp(28)
        let gap = Ui.dp(8)
        let pw3 = (totalW - gap * 2) / 3
        for i in 0..<3 {
            let r = CGRect(x: x + (pw3 + gap) * CGFloat(i), y: py, width: pw3, height: ph2)
            rPreset[i] = r
            let on: Bool
            if i == 0 {
                on = segA <= 0.01 && segB >= segTotal - 0.01
            } else if i == 1 {
                on = segA <= 0.01 && abs(segB - segTotal * 0.5) < 1.2
            } else {
                on = abs(segA - segTotal * 0.5) < 1.2 && segB >= segTotal - 0.01
            }
            if on { Ui.fillRect(c, r, col(Ui.SURF)) }
            Ui.strokeRect(c, r, col(on ? 0x66F0E8DC : 0x30F0E8DC), width: Ui.dp(1))
            Ui.textCenter(c, presetNames[i], r.midX, py + ph2 * 0.5 + Ui.dp(4), font: medFont(11),
                          color: on ? col(Ui.TEXT) : col(Ui.TEXT2))
        }

        // —— 倍速：4 段控件
        let sy0 = py + ph2 + Ui.dp(22)
        Ui.drawText(c, "播放速度", x: x, y: sy0, font: medFont(11), color: col(Ui.TEXT2))
        Ui.textRight(c, "降速只影响播放与判定节奏，不打乱音符相对位置", rx, sy0, font: medFont(9), color: col(Ui.TEXT3))

        let sy = sy0 + Ui.dp(10), shh = Ui.dp(34)
        let cw = totalW / 4
        Ui.fillRect(c, CGRect(x: x, y: sy, width: totalW, height: shh), col(0xFF101012))
        for i in 0..<4 {
            let r = CGRect(x: x + cw * CGFloat(i), y: sy, width: cw, height: shh)
            rSpeed[i] = r
            let on = abs(segSpeed - SongSelectView.PRACTICE_SPEEDS[i]) < 0.001
            if on { Ui.fillRect(c, r, col(Ui.ACCENT)) }
            if i > 0 {
                Ui.fillRect(c, CGRect(x: x + cw * CGFloat(i), y: sy, width: 1, height: shh), col(0x30F0E8DC))
            }
            let label = PracticeConfig(startSec: 0, endSec: 2, speed: SongSelectView.PRACTICE_SPEEDS[i]).speedLabel()
            Ui.textCenter(c, label, r.midX, r.midY + Ui.dp(4), font: boldFont(11.5),
                          color: on ? col(0xFFFFF6EC) : col(Ui.TEXT2))
        }
        Ui.strokeRect(c, CGRect(x: x, y: sy, width: totalW, height: shh), col(0x26F0E8DC), width: Ui.dp(1))

        // —— 按钮
        let pw2 = (totalW - Ui.dp(12)) * 0.62
        rSheetPrimary = CGRect(x: x, y: sheetBottom - Ui.dp(54), width: pw2, height: Ui.dp(40))
        rSheetGhost = CGRect(x: x + pw2 + Ui.dp(12), y: sheetBottom - Ui.dp(54), width: rx - (x + pw2 + Ui.dp(12)), height: Ui.dp(40))
        Ui.fillSkewLeft(c, rSheetPrimary, skew: Ui.dp(10), col(Ui.ACCENT))
        Ui.textCenter(c, "开始练习", rSheetPrimary.midX, rSheetPrimary.midY + Ui.dp(5), font: boldFont(14),
                      color: col(0xFFFBF3E8), kern: 1.6)
        Ui.strokeRect(c, rSheetGhost, col(0x33F0E8DC), width: Ui.dp(1))
        Ui.textCenter(c, "取消", rSheetGhost.midX, rSheetGhost.midY + Ui.dp(4.6), font: boldFont(13), color: col(Ui.TEXT2))
    }

    // MARK: - 删除谱面

    private func currentSong() -> SongEntry? {
        if selected < 0 || selected >= library.songs.count { return nil }
        return library.songs[selected]
    }

    /// 当前选中的「曲目 + 难度」有谱面就可删（导入谱面与内置谱面都可删）
    private func canDeleteSelected() -> Bool {
        guard let s = currentSong() else { return false }
        return s.has(diff)
    }

    private func deleteHint() -> String {
        if library.songs.isEmpty { return "曲库为空" }
        if selected < 0 || selected >= library.songs.count { return "当前没有选中曲目" }
        let s = library.songs[selected]
        if !s.has(diff) { return "当前难度没有谱面" }
        return "无法删除该谱面"
    }

    private func selectedDeleteCount(_ s: SongEntry?) -> Int {
        guard let s = s else { return 0 }
        var n = 0
        for i in 0..<4 where delSel[i] && s.has(i) { n += 1 }
        return n
    }

    /// 打开删除面板：默认只勾当前难度，其余难度由玩家自己勾
    private func openDeleteSheet() {
        let s = currentSong()
        for i in 0..<4 { delSel[i] = s != nil && i == diff && s!.has(i) }
        stopPreview()
        mode = SongSelectView.MODE_DELETE
        sheetAnim = 0
        tick(0.5)
        setNeedsDisplay()
    }

    private func doDelete() {
        guard let s = currentSong() else {
            mode = SongSelectView.MODE_NONE
            setNeedsDisplay()
            return
        }
        var which: [Bool] = [false, false, false, false]
        var count = 0
        for i in 0..<4 where delSel[i] && s.has(i) { which[i] = true; count += 1 }
        if count == 0 {
            tick(0.3)
            return
        }
        let key = s.songKey
        let songId = s.id
        var errs: [String] = []
        var done: [Bool] = [false, false, false, false]
        let deleted = library.deleteCharts(s, which, &done, &errs)   // 内部已 reload 曲库
        mode = SongSelectView.MODE_NONE
        if deleted == 0 {
            toast(errs.isEmpty ? "删除失败" : errs[0])
            setNeedsDisplay()
            return
        }
        for i in 0..<4 where done[i] { records.clear(songId, i) }   // 谱面已删，对应成绩一并清掉
        stopPreview()
        reload()                   // 重排列表（baseOrder / 排序 / 选中越界回收）
        var idx = -1
        for i in 0..<library.songs.count where library.songs[i].songKey == key { idx = i; break }
        if idx >= 0 {
            selected = idx         // 同曲还有别的难度：留在原曲上
            if !library.songs[idx].has(diff) { diff = library.songs[idx].firstAvailable() }
        } else {
            selected = max(0, min(selected, library.songs.count - 1))
            if !library.songs.isEmpty && !library.songs[selected].has(diff) {
                diff = library.songs[selected].firstAvailable()
            }
        }
        toast(errs.isEmpty ? "已删除 \(deleted) 个谱面" : errs[0])
        setNeedsDisplay()
    }

    /// 删除确认面板：勾选要删的难度（默认当前难度）
    private func drawDeleteSheet(_ c: CGContext, _ top: CGFloat) {
        let x = sheetL + Ui.dp(22)
        let rx = sheetR - Ui.dp(22)
        let totalW = rx - x
        let s = currentSong()
        var avail = 0
        if let s = s { for i in 0..<4 where s.has(i) { avail += 1 } }

        Ui.drawText(c, "删除谱面", x: x, y: top + Ui.dp(38), font: boldFont(17), color: col(Ui.TEXT), kern: 2)

        // 标题右侧：全选 / 清空（只有一档可删时不显示）
        rDelAll = .zero
        if let s = s, avail >= 2 {
            var all = true
            for i in 0..<4 where s.has(i) && !delSel[i] { all = false }
            let lbl = all ? "清空" : "全选"
            let fSmall = medFont(11)
            let lw = Ui.textWidth(lbl, font: fSmall)
            Ui.drawText(c, lbl, x: rx - lw, y: top + Ui.dp(36), font: fSmall, color: col(Ui.ACCENT))
            rDelAll = CGRect(x: rx - lw - Ui.dp(14), y: top + Ui.dp(12), width: lw + Ui.dp(18), height: Ui.dp(34))
        }
        Ui.fillRect(c, CGRect(x: x, y: top + Ui.dp(52), width: rx - x, height: 1), col(0x24F0E8DC))

        if let s = s {
            Ui.drawText(c, s.title, x: x, y: top + Ui.dp(82), font: boldFont(15), color: col(Ui.TEXT), maxWidth: totalW)
        }

        // 4 档难度：整行可点，左侧方形勾选框；空档位灰掉不可勾
        var nImport = 0, nBuiltin = 0
        let rowH = Ui.dp(36), gap = Ui.dp(5), boxS = Ui.dp(18)
        let rowsTop = top + Ui.dp(94)
        for i in 0..<4 {
            let ry = rowsTop + CGFloat(i) * (rowH + gap)
            let row = CGRect(x: x, y: ry, width: rx - x, height: rowH)
            rDelDiff[i] = row
            let has = s != nil && s!.has(i)
            let on = has && delSel[i]
            let imported = has && SongLibrary.isImported(s, i)

            Ui.fillRect(c, row, col(!has ? 0xFF121214 : (on ? 0xFF221F1D : Ui.SURF)))
            if on {
                Ui.fillRect(c, CGRect(x: row.minX, y: row.minY, width: Ui.dp(3), height: row.height), col(Ui.RED))
            }

            // 勾选框
            let bx = row.minX + Ui.dp(12), by = row.midY - boxS * 0.5
            if on {
                Ui.fillRect(c, CGRect(x: bx, y: by, width: boxS, height: boxS), col(Ui.RED))
                Ui.line(c, x1: bx + Ui.dp(4.2), y1: by + Ui.dp(9.2), x2: bx + Ui.dp(7.8), y2: by + Ui.dp(12.8),
                        col(0xFFFFF6EC), width: Ui.dp(1.9))
                Ui.line(c, x1: bx + Ui.dp(7.8), y1: by + Ui.dp(12.8), x2: bx + Ui.dp(14.2), y2: by + Ui.dp(5.6),
                        col(0xFFFFF6EC), width: Ui.dp(1.9))
            } else {
                Ui.strokeRect(c, CGRect(x: bx, y: by, width: boxS, height: boxS),
                              col(has ? 0x66F0E8DC : 0x22F0E8DC), width: Ui.dp(1.3))
            }

            // 难度名
            Ui.drawText(c, Ui.DIFF_NAMES[i], x: bx + boxS + Ui.dp(12), y: row.midY + Ui.dp(4.6), font: boldFont(13),
                        color: !has ? col(0xFF4E473D) : (on ? col(Ui.TEXT) : col(Ui.TEXT2)))

            let infoX = bx + boxS + Ui.dp(54)
            let fSmall = medFont(10.5)
            if !has {
                Ui.drawText(c, "无谱面", x: infoX, y: row.midY + Ui.dp(4), font: fSmall, color: col(Ui.TEXT3))
                continue
            }
            Ui.drawText(c, "Lv.\(s!.level(i))  ·  " + Ui.mmss(CGFloat(s!.durationSec(i))),
                        x: infoX, y: row.midY + Ui.dp(4), font: fSmall,
                        color: on ? col(Ui.TEXT2) : col(Ui.TEXT3))

            // 右侧来源标签：内置 / 导入（覆盖内置档时说明删后去留）
            let tag: String
            let tagColor: UInt32
            if imported {
                if library.hasBuiltIn(s!.songKey, i) {
                    let slotGone = library.isSlotDeleted(s!.songKey, i)
                    tag = slotGone ? "导入谱面 · 内置已删" : "导入谱面 · 删后回退内置"
                    tagColor = on ? (slotGone ? Ui.TEXT3 : Ui.ACCENT2) : Ui.TEXT3
                } else {
                    tag = "导入谱面"
                    tagColor = on ? Ui.ACCENT2 : Ui.TEXT3
                }
            } else {
                tag = "内置谱面"
                tagColor = on ? Ui.TEXT2 : Ui.TEXT3
            }
            let fTiny = medFont(9.5)
            let maxTagW = row.maxX - Ui.dp(12) - (infoX + Ui.textWidth("Lv.16  ·  00:00", font: fSmall) + Ui.dp(10))
            let tagFit = Ui.fitText(tag, font: fTiny, maxWidth: maxTagW)
            Ui.textRight(c, tagFit, row.maxX - Ui.dp(12), row.midY + Ui.dp(3.6), font: fTiny, color: col(tagColor))

            if on { if imported { nImport += 1 } else { nBuiltin += 1 } }
        }

        // 后果与结果两行
        let selCount = selectedDeleteCount(s)
        let line1 = rowsTop + 4 * rowH + 3 * gap + Ui.dp(18)
        let line2 = line1 + Ui.dp(18)
        let fSmall = medFont(11)
        var l1: String
        if selCount == 0 {
            l1 = "· 未勾选任何难度"
        } else {
            var sb = "· "
            if nImport > 0 { sb += "删除 \(nImport) 个谱面文件" }
            if nBuiltin > 0 {
                if nImport > 0 { sb += " · " }
                sb += "移除 \(nBuiltin) 个内置谱面"
            }
            sb += " · 清除对应成绩"
            l1 = sb
        }
        Ui.drawText(c, l1, x: x, y: line1, font: fSmall, color: col(0xFFD98A78), maxWidth: totalW)

        var remain = 0, restored = 0
        var rn = ""
        if let s = s {
            for i in 0..<4 {
                if !s.has(i) { continue }
                if !delSel[i] { remain += 1; continue }
                // 勾掉的是覆盖内置档的导入谱面，且内置档未被单独删 → 删后回退成内置，档位仍可用
                if SongLibrary.isImported(s, i) && library.hasBuiltIn(s.songKey, i)
                    && !library.isSlotDeleted(s.songKey, i) {
                    remain += 1
                    restored += 1
                    if !rn.isEmpty { rn += "、" }
                    rn += Ui.DIFF_NAMES[i]
                }
            }
        }
        let l2: String
        if selCount == 0 { l2 = "· 勾选要删除的难度后可确认" }
        else if remain == 0 { l2 = "· 删除后该曲目从曲库移除" }
        else if restored > 0 { l2 = "· 删除后保留 \(remain) 个难度（\(rn) 回退为内置谱面）" }
        else { l2 = "· 删除后保留 \(remain) 个难度" }
        Ui.drawText(c, l2, x: x, y: line2, font: fSmall, color: col(Ui.TEXT2), maxWidth: totalW)

        // 底部按钮：没勾任何难度时主按钮置灰
        let pw2 = (totalW - Ui.dp(12)) * 0.62
        rSheetPrimary = CGRect(x: x, y: sheetBottom - Ui.dp(54), width: pw2, height: Ui.dp(40))
        rSheetGhost = CGRect(x: x + pw2 + Ui.dp(12), y: sheetBottom - Ui.dp(54), width: rx - (x + pw2 + Ui.dp(12)), height: Ui.dp(40))
        let fBtn = boldFont(14)
        if selCount > 0 {
            Ui.fillSkewLeft(c, rSheetPrimary, skew: Ui.dp(10), col(Ui.RED))
            Ui.textCenter(c, "确认删除（\(selCount)）", rSheetPrimary.midX, rSheetPrimary.midY + Ui.dp(5),
                          font: fBtn, color: col(0xFFFFF6EC), kern: 1.6)
        } else {
            Ui.strokeRect(c, rSheetPrimary, col(0x26F0E8DC), width: Ui.dp(1))
            Ui.textCenter(c, "确认删除", rSheetPrimary.midX, rSheetPrimary.midY + Ui.dp(5), font: fBtn, color: col(0xFF6B6255))
        }
    }

    // MARK: - 设置面板

    private func drawSettingsSheet(_ c: CGContext, _ top: CGFloat) {
        let x = sheetL + Ui.dp(22)
        let rx = sheetR - Ui.dp(22)
        let totalW = rx - x

        // 标题：无图标，压一条分隔线
        Ui.drawText(c, "设置", x: x, y: top + Ui.dp(40), font: boldFont(17), color: col(Ui.TEXT), kern: 2)
        if library.hasDeletedSlots {
            let fSmall = medFont(11)
            let rl = "恢复内置谱面"
            let rw = Ui.textWidth(rl, font: fSmall)
            rRestore = CGRect(x: rx - rw - Ui.dp(10), y: top + Ui.dp(18), width: rw + Ui.dp(10), height: Ui.dp(30))
            Ui.drawText(c, rl, x: rRestore.minX + Ui.dp(10), y: top + Ui.dp(38), font: fSmall, color: col(Ui.ACCENT))
        }
        Ui.fillRect(c, CGRect(x: x, y: top + Ui.dp(54), width: rx - x, height: 1), col(0x24F0E8DC))

        // —— 旋转灵敏度：一个分段控件
        let ly = top + Ui.dp(84)
        Ui.drawText(c, "旋转灵敏度", x: x, y: ly, font: medFont(11), color: col(Ui.TEXT2))

        let sy = ly + Ui.dp(10), shh = Ui.dp(34)
        let vals: [Float] = [0.5, 1.0, 1.5, 2.0]
        let labels = ["0.5×", "1.0×", "1.5×", "2.0×"]
        let cw = totalW / 4
        Ui.fillRect(c, CGRect(x: x, y: sy, width: totalW, height: shh), col(0xFF101012))
        for i in 0..<4 {
            let r = CGRect(x: x + cw * CGFloat(i), y: sy, width: cw, height: shh)
            rSens[i] = r
            let on = abs(settings.gyroSensitivity() - vals[i]) < 0.01
            if on { Ui.fillRect(c, r, col(Ui.ACCENT)) }
            if i > 0 {
                Ui.fillRect(c, CGRect(x: x + cw * CGFloat(i), y: sy, width: 1, height: shh), col(0x30F0E8DC))
            }
            Ui.textCenter(c, labels[i], r.midX, r.midY + Ui.dp(4), font: boldFont(11.5),
                          color: on ? col(0xFFFFF6EC) : col(Ui.TEXT2))
        }
        Ui.strokeRect(c, CGRect(x: x, y: sy, width: totalW, height: shh), col(0x26F0E8DC), width: Ui.dp(1))

        // —— 反向旋转 / 打击音效：方形开关
        drawSettingSwitch(c, x, rx, top + Ui.dp(154), "反向旋转", settings.gyroInvert(), &rInvert)
        drawSettingSwitch(c, x, rx, top + Ui.dp(258), "打击音效", settings.sfxEnabled(), &rSfx)

        // —— 音频延迟补偿：步进器，中间格显示当前值，点中间归零
        let ly3 = top + Ui.dp(188)
        Ui.drawText(c, "音频延迟补偿", x: x, y: ly3, font: medFont(11), color: col(Ui.TEXT2))

        let yy3 = ly3 + Ui.dp(10), h3 = Ui.dp(34)
        let w3 = totalW / 3
        rLatMinus = CGRect(x: x, y: yy3, width: w3, height: h3)
        rLatReset = CGRect(x: x + w3, y: yy3, width: w3, height: h3)
        rLatPlus = CGRect(x: x + w3 * 2, y: yy3, width: rx - (x + w3 * 2), height: h3)

        Ui.fillRect(c, CGRect(x: x, y: yy3, width: totalW, height: h3), col(0xFF101012))
        Ui.fillRect(c, CGRect(x: x + w3, y: yy3, width: 1, height: h3), col(0x30F0E8DC))
        Ui.fillRect(c, CGRect(x: x + w3 * 2, y: yy3, width: 1, height: h3), col(0x30F0E8DC))
        Ui.strokeRect(c, CGRect(x: x, y: yy3, width: totalW, height: h3), col(0x26F0E8DC), width: Ui.dp(1))

        Ui.textCenter(c, "−10", rLatMinus.midX, yy3 + h3 * 0.5 + Ui.dp(4), font: boldFont(11.5), color: col(Ui.TEXT2))
        Ui.textCenter(c, "+10", rLatPlus.midX, yy3 + h3 * 0.5 + Ui.dp(4), font: boldFont(11.5), color: col(Ui.TEXT2))
        Ui.textCenter(c, String(format: "%+.0f ms", settings.audioLatency() * 1000),
                      rLatReset.midX, yy3 + h3 * 0.5 + Ui.dp(4.6), font: numFont(13), color: col(Ui.TEXT))
    }

    /// 方形开关：直角轨道 + 方块滑块
    private func drawSettingSwitch(_ c: CGContext, _ x: CGFloat, _ rx: CGFloat, _ baseY: CGFloat,
                                   _ label: String, _ on: Bool, _ hit: inout CGRect) {
        Ui.drawText(c, label, x: x, y: baseY, font: medFont(11), color: col(Ui.TEXT2))

        let tw = Ui.dp(38), th = Ui.dp(20)
        let tl = rx - tw, tt = baseY - Ui.dp(13)
        hit = CGRect(x: rx - tw - Ui.dp(18), y: tt - Ui.dp(12), width: tw + Ui.dp(18), height: th + Ui.dp(24))
        Ui.fillRect(c, CGRect(x: tl, y: tt, width: tw, height: th), col(on ? Ui.ACCENT : 0xFF2C2C31))
        let ks = th - Ui.dp(6)
        let kx = on ? tl + tw - ks - Ui.dp(3) : tl + Ui.dp(3)
        Ui.fillRect(c, CGRect(x: kx, y: tt + Ui.dp(3), width: ks, height: ks), col(0xFFF2ECE1))
    }
}
