import UIKit
import QuartzCore

protocol GameplayListener: AnyObject {
    func onExitToSelect(_ song: SongEntry, _ diff: Int)
}

/**
 * 游玩界面：圆形谱面渲染、陀螺仪视口旋转、音符判定、连击、暂停与结算。
 * 时间基准来自 AudioEngine 的播放头，避免与渲染帧漂移。（Android 版 GameplayView 的 iOS 实现）
 */
final class GameplayView: UIView {

    /// 调试：自动演奏（用于自动化验证判定/结算链路）
    static var AUTOPLAY = false
    /// 调试：强制允许手指拖动转谱面
    static var FORCE_DRAG = false

    private static let ST_PLAY = 0
    private static let ST_PAUSE = 1
    private static let ST_RESULT = 2

    /// 判定等级，与官方一致：Perfect+ / Perfect / Good / Miss
    private static let J_PP = 0, J_PERFECT = 1, J_GOOD = 2, J_MISS = 3

    // 判定窗口（秒）
    private static let TAP_PP: Float = 0.040      // Tap  Perfect+ ±40ms
    private static let TAP_P: Float = 0.080       // Tap  Perfect  ±80ms
    private static let GOOD_W: Float = 0.130      // 各类型 Good 上界 / 迟到 Miss 起点
    private static let TAP_EARLY_MISS: Float = 0.170
    private static let FLICK_PP: Float = 0.080    // Flick Perfect+ 0~+80ms（只判迟到侧）
    /// Flick 贴图整体压到 0.88
    private static let FLICK_SCALE: Float = 0.88
    /// 原版音符的尺寸规律：外白环直径 = NOTE_D_RATIO × 距圆心距离
    /// （对原版截图里 8 个连续音符实测 d/r = 0.450~0.467，均值 0.457，与距离严格成正比）
    private static let NOTE_D_RATIO: Float = 0.457
    /// 音符贴图里「外白环直径」占「短边贴合框」的比例（tap.png 实测 230/248）
    private static let NOTE_RING_FILL: Float = 0.927
    /// 原版真 3D 透视（官方 APK 逆向：MovementTypeDefaultNewNoFadeSpawn + RhythmGame 场景相机）：
    /// 判定圈半径 5.0（z=0 平面）；音符出生半径 2.5、z=20；相机 FOV 90°、z=-3.2。
    /// 屏幕半径比 = 0.5(1+p)·D / (D + 20(1−p))，p=1 到判定圈，depth→0 于 p=1+D/20（过圈冲出）。
    private static let PERSP_D: Float = 3.2
    private static let PERSP_TRAVEL_Z: Float = 20.0
    private static let PERSP_MAX_P: Float = 1 + 3.2 / 20 - 0.004
    /// 官方音符预制体缩放（TapNote/SlideNote 等 scale=(-1.7,1.4)，官方 APK 反编译）：
    /// 径向:切向 = 1.7:1.4 = 1.2143（白环屏幕宽高比），X 镜像，无过圈附加拉伸
    private static let NOTE_STRETCH: Float = 1.7 / 1.4
    /// 轨道光柱（TrackGuideManagerV2）：楔形顶角在圆心、宽度∝半径、张到判定圈全径
    /// （官方实机实测：盘面半角约 9.7°，音符骑在光束上）；
    /// 音符判定前 1.5s 出现（TrackGuideAppearTime），0.1s 淡入，判定后立即消失
    private static let GUIDE_HALF_DEG: Float = 9.7
    private static let TRACK_GUIDE_APPEAR: Float = 1.5
    private static let SLIDE_W: Float = 0.130     // Slide 点击 ±130ms 内均为 Perfect+
    private static let MATCH_TIME: Float = 0.170
    private static let MATCH_ANGLE: Float = 16    // 角度容差（度）

    // ---- Catch：判角度差，窗口 −170ms ~ +80ms ----
    private static let CATCH_EARLY: Float = 0.170
    private static let CATCH_LATE: Float = 0.080
    private static let CATCH_PP_DEG: Float = 11
    private static let CATCH_P_DEG: Float = 16
    private static let CATCH_G_DEG: Float = 25

    // ---- Rotate：判同向角速度，窗口 −170ms ~ +130ms ----
    private static let ROT_EARLY: Float = 0.170
    private static let ROT_LATE: Float = 0.130
    private static let ROT_PP_SPD: Float = 250
    private static let ROT_P_SPD: Float = 200
    private static let ROT_G_SPD: Float = 100

    // 计分常量
    private static let BASE_SCORE: Double = 1000000.0
    private static let SLIDE_WEIGHT: Double = 0.25
    private static let PP_RATE: Double = 1.01
    private static let OTHER_RATE: Double = 0.2525

    private let song: SongEntry
    private let diff: Int
    private let chart: ChartData
    private let settings: Settings
    private let records: Records
    private weak var listener: GameplayListener?
    private let practice: Bool
    private let practiceCfg: PracticeConfig?

    private var audio: AudioEngine!
    private let gyro = RotationInput()

    private var R: CGFloat = 800
    private var catchA0: Float = 90, catchA1: Float = 270
    private var cx: CGFloat = 0, cy: CGFloat = 0
    private var W: CGFloat = 0, H: CGFloat = 0
    private var insetTop: CGFloat = 0
    private var insetBottom: CGFloat = 0, insetLeft: CGFloat = 0, insetRight: CGFloat = 0

    private var state = GameplayView.ST_PLAY
    private var rotation: Float = 0
    private var prevRotation: Float = 0
    private var devSpin: Float = 0
    private var dragAccum: Float = 0

    private var score = 0, combo = 0, maxCombo = 0
    private var pp = 0, perfect = 0, good = 0, miss = 0
    private var ppSlide = 0
    private var slidTotal = 0
    private var judged = 0, totalNotes = 0
    private var clearRate: Float = 0
    private var clearUnit: Float = 0
    private var everGood = false, everMiss = false
    private var cleared = false

    private var swipeX: CGFloat = 0, swipeY: CGFloat = 0
    private var swipeReady = false
    private var newRecord = false
    private var bestBefore = 0

    private var judgeLabel = ""
    private var judgeColor: UInt32 = 0xFFF2ECE1
    private var judgeTimer: Float = 0
    private var comboPulse: Float = 0
    private var missFlash: Float = 0
    /// MISS 标记：失误音符的角度 + 时间（沿轨道显示灰色 MISS，官方样式）
    private var missMarks: [(angle: Float, t: Float)] = []
    private var readyTimer: Float = 5.5

    private var resultAnim: Float = 0
    private var resultTime: Float = 0
    private var shake: Float = 0

    private var fps: Float = 0, fpsAcc: Float = 0
    private var fpsCount = 0

    private var lastFrameTime: CFTimeInterval = 0
    private var attached = false
    private var finished = false
    private var swallowUp = false

    // 练习窗口
    private var sliceStart: Float = 0
    private var sectionStart: Float = -1
    private var sectionEnd: Float = -1
    private var speed: Float = 1

    private var fxList: [Fx] = []
    private var ptrList: [Ptr] = []

    // 星星背景
    private var starAngleArr = [Float](repeating: 0, count: 120)
    private var starDist = [Float](repeating: 0, count: 120)
    private var starSize = [Float](repeating: 0, count: 120)
    private var starPhase = [Float](repeating: 0, count: 120)

    // 布局
    private var pauseRect = CGRect.zero
    private var pauseBtnRect = CGRect.zero
    private var btnA = CGRect.zero, btnB = CGRect.zero, btnC = CGRect.zero

    private var link: CADisplayLink?

    private final class Fx {
        var a: Float = 0      // 谱面角度
        var r: CGFloat = 0
        var t: Float = 0      // 已存活时间
        var life: Float = 0.42
        var type: Int = 0     // 0 Perfect+ 1 Perfect 2 Good 3 Miss
        var scale: Float = 1
        var bmp: CGImage?     // 第 1 帧：音符本体
        var bmp2: CGImage?    // 第 2 帧：命中亮态
        var radial = false    // 光刃类贴图（Flick）沿半径朝向绘制
    }

    private final class Ptr {
        weak var touch: UITouch?
        var x: CGFloat = 0, y: CGFloat = 0
        var downT: Float = 0
        var near = false
    }

    // MARK: - init

    init(frame: CGRect, song: SongEntry, diff: Int, chart: ChartData, settings: Settings,
         records: Records, listener: GameplayListener?, practiceCfg: PracticeConfig?) {
        self.song = song
        self.diff = diff
        self.chart = chart
        self.settings = settings
        self.records = records
        self.listener = listener
        self.practice = practiceCfg != nil
        self.practiceCfg = practiceCfg
        super.init(frame: frame)
        Sprites.initSprites()
        GameplayView.AUTOPLAY = false
        backgroundColor = uiColor(0xFF0A0908)
        isOpaque = true
        contentMode = .redraw
        contentScaleFactor = UIScreen.main.scale
        isMultipleTouchEnabled = true
        UIApplication.shared.isIdleTimerDisabled = true

        // 星星：与曲目 id 绑定的伪随机分布（确定性 LCG，跨平台星点位置不要求逐位一致）
        var seed = UInt64(UInt32(truncatingIfNeeded: SongLibrary.javaHashHex(song.id).hashValue)) &+ 0x9E3779B97F4A7C15
        func nextF() -> Float {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Float((seed >> 33) & 0xFFFFFF) / Float(0x1000000)
        }
        for i in 0..<120 {
            starAngleArr[i] = nextF() * 360
            starDist[i] = 0.55 + nextF() * 1.9
            starSize[i] = 0.6 + nextF() * 2.2
            starPhase[i] = nextF() * 6.28
        }

        chart.resetRuntime()
        chart.sortByHitTime()
        chart.linkBothTaps()
        if let cfg = practiceCfg { applyPracticeWindow(cfg) }
        totalNotes = chart.notes.count
        slidTotal = chart.countByType(NoteData.TYPE_HOLD)
        clearUnit = Float(totalNotes - slidTotal) + Float(GameplayView.SLIDE_WEIGHT) * Float(slidTotal)
        bestBefore = records.best(song.id, diff)

        loadAudio()

        gyro.setInvert(settings.gyroInvert())
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { link?.invalidate() }

    /// 把整曲裁成练习窗口：只留段落内的音符，时间轴整体左移
    private func applyPracticeWindow(_ cfg: PracticeConfig) {
        let total = max(1, chart.duration)
        sectionEnd = Ui.clampF(cfg.endSec, 1, total)
        sectionStart = Ui.clampF(cfg.startSec, 0, max(0, sectionEnd - 1))
        speed = Ui.clampF(cfg.speed, 0.5, 1.5)

        let lead = Ui.clampF(chart.noteTravelTime * 0.75, 0.6, 1.4)
        sliceStart = max(0, sectionStart - lead)

        var keep: [NoteData] = []
        for n in chart.notes {
            let hit = n.hitTime
            if hit < sectionStart - 0.05 || hit > sectionEnd + 0.05 { continue }
            n.spawnTime -= sliceStart
            keep.append(n)
        }
        chart.notes = keep
        chart.duration = max(0.5, sectionEnd - sliceStart)
    }

    /// 装载音轨：练习窗口 + 倍速；无音频时退回按窗口生成的节拍器
    private func loadAudio() {
        audio?.release()
        audio = AudioEngine()
        audio.setLatency(settings.audioLatency())
        var ok = false
        if let asset = song.audioAsset {
            if sectionEnd > 0 || speed != 1 {
                ok = audio.loadAssetRange(asset, sliceStart, sectionEnd > 0 ? sectionEnd : Float.greatestFiniteMagnitude, speed)
            } else {
                ok = audio.loadAsset(asset)
            }
        }
        if !ok {
            let click = AudioEngine.buildClickTrack(chart.bpm, chart.duration + 1)
            if speed != 1 {
                audio.loadPcmRange(click, 0, Float(click.count) / Float(AudioEngine.SR), speed)
            } else {
                audio.loadPcm(click)
            }
        }
    }

    // MARK: - 生命周期

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            if attached { return }
            attached = true
            gyro.start()
            audio?.play()
            startLink()
        } else if attached {
            attached = false
            link?.invalidate()
            link = nil
            lastFrameTime = 0
            gyro.stop()
            audio?.release()
        }
    }

    private func startLink() {
        if link == nil {
            let l = CADisplayLink(target: self, selector: #selector(onFrame))
            l.add(to: .main, forMode: .common)
            link = l
        }
    }

    private func readInsets() {
        insetTop = safeAreaInsets.top
        insetBottom = safeAreaInsets.bottom
        insetLeft = safeAreaInsets.left
        insetRight = safeAreaInsets.right
    }

    private func applyLayout() {
        // 与原版一致：圆盘以整屏为中心，半径 = 屏宽 × 0.36（圆环上下超出屏幕，左右弧线可见）
        // 不再做安全区偏移，否则圆盘比例与原版不一致
        cx = W / 2
        cy = H / 2
        R = W * 0.36
        // 捕捉区在判定圈两侧，横屏取左右、竖屏取上下
        if W > H { catchA0 = 90; catchA1 = 270 }
        else { catchA0 = 0; catchA1 = 180 }
        updatePauseRect()
        layoutOverlayButtons()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let oldInsets = (insetTop, insetBottom, insetLeft, insetRight)
        readInsets()
        let w = bounds.width, h = bounds.height
        let sizeChanged = w != W || h != H
        let insetsChanged = oldInsets != (insetTop, insetBottom, insetLeft, insetRight)
        if !sizeChanged && !insetsChanged { return }
        W = w
        H = h
        applyLayout()
        setNeedsDisplay()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        readInsets()
        if W > 0 && H > 0 {
            applyLayout()
            setNeedsDisplay()
        }
    }

    /// 暂停热区 = 中央菱形（官方：点击中央菱形暂停）
    private func updatePauseRect() {
        let r = Ui.dp(62)
        pauseRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
        pauseBtnRect = pauseRect
    }

    private func layoutOverlayButtons() {
        let bw = min(W * 0.62, Ui.dp(420)), bh = Ui.dp(48)
        btnA = CGRect(x: cx - bw / 2, y: 0, width: bw, height: bh)
        btnB = btnA
        btnC = btnA
    }

    func onHostPause() {
        if state == GameplayView.ST_PLAY {
            state = GameplayView.ST_PAUSE
            audio.pause()
            gyro.stop()
            setNeedsDisplay()
        }
    }

    func onHostResume() {
        if state == GameplayView.ST_PAUSE {
            gyro.start()
        }
    }

    func debugSetRotation(_ deg: Float) {
        gyro.setDegrees(deg)
        rotation = deg
        prevRotation = deg
        devSpin = 0
        setNeedsDisplay()
    }

    /// 返回键：true 表示已消费
    func onBack() -> Bool {
        if state == GameplayView.ST_RESULT {
            exitToSelect()
            return true
        }
        if state == GameplayView.ST_PAUSE {
            resumeGame()
            return true
        }
        pauseGame()
        return true
    }

    private func exitToSelect() {
        finished = true
        audio?.release()
        gyro.stop()
        link?.invalidate()
        link = nil
        listener?.onExitToSelect(song, diff)
    }

    // MARK: - 帧循环

    @objc private func onFrame() {
        if !attached { return }
        let now = CACurrentMediaTime()
        var dt: Float = 0.016
        if lastFrameTime != 0 {
            dt = Float(now - lastFrameTime)
            if dt < 0 { dt = 0.001 }
            if dt > 0.05 { dt = 0.05 }
        }
        lastFrameTime = now

        fpsAcc += dt
        fpsCount += 1
        if fpsAcc >= 0.5 {
            fps = Float(fpsCount) / fpsAcc
            fpsAcc = 0
            fpsCount = 0
        }

        if state == GameplayView.ST_PLAY { update(dt) }
        else if state == GameplayView.ST_RESULT { resultTime += dt }

        if comboPulse > 0 { comboPulse = max(0, comboPulse - dt * 4) }
        if judgeTimer > 0 { judgeTimer -= dt }
        if missFlash > 0 { missFlash = max(0, missFlash - dt * 2.2) }
        if readyTimer > 0 { readyTimer -= dt }
        if shake > 0 { shake = max(0, shake - dt * 5) }

        setNeedsDisplay()
    }

    private func gameTime() -> Float {
        return audio.getTime()
    }

    private func update(_ dt: Float) {
        let t = gameTime()
        gyro.update(dt)
        prevRotation = rotation
        rotation = gyro.getDegrees()

        // 设备顺时针角速度（度/秒）：直接取陀螺仪绕屏幕法线的角速度，不受 invert 影响
        if dt > 0.0001 {
            devSpin += (gyro.spinRate() - devSpin) * 0.55
        }

        // BothTap 半击超时清理
        for nd in chart.notes {
            if nd.state == NoteData.ST_PENDING && nd.halfTapTime > 0 && t - nd.halfTapTime > 0.10 {
                nd.halfTapTime = -1
            }
        }

        // 自动演奏：必须在判定循环之前跑，且不设上界
        if GameplayView.AUTOPLAY {
            for nd in chart.notes {
                if nd.state != NoteData.ST_PENDING { continue }
                if t >= nd.hitTime - 0.006 {
                    applyHit(nd, GameplayView.J_PP)
                    if nd.type == NoteData.TYPE_HOLD {
                        nd.state = NoteData.ST_HOLDING
                        nd.holdEndTime = nd.hitTime + max(0.15, nd.holdDuration)
                    }
                }
            }
        }

        if t > 0.15 {
            for nd in chart.notes {
                if nd.state == NoteData.ST_PENDING {
                    let rel = t - nd.hitTime
                    if nd.type == NoteData.TYPE_CATCH {
                        // 采样窗口内与"捕捉区"的最小角度差，窗口末尾统一结算
                        if rel >= -GameplayView.CATCH_EARLY && rel <= GameplayView.CATCH_LATE {
                            let cur = rotation + nd.angle
                            let d = min(GameplayView.angleDelta(cur, catchA0), GameplayView.angleDelta(cur, catchA1))
                            if d < nd.catchBest { nd.catchBest = d }
                        } else if rel > GameplayView.CATCH_LATE {
                            resolveCatch(nd)
                        }
                    } else if nd.type == NoteData.TYPE_ROTATE {
                        // 只认与要求方向一致的转速，取窗口内峰值
                        if rel >= -GameplayView.ROT_EARLY && rel <= GameplayView.ROT_LATE {
                            if devSpin * Float(nd.dir) > 0 {
                                let sp = abs(devSpin)
                                if sp > nd.rotMax { nd.rotMax = sp }
                            }
                        } else if rel > GameplayView.ROT_LATE {
                            resolveRotate(nd)
                        }
                    } else if rel > GameplayView.GOOD_W {
                        registerMiss(nd, t)
                    }
                } else if nd.state == NoteData.ST_HOLDING {
                    if t >= nd.holdEndTime {
                        nd.state = NoteData.ST_DONE
                        addFx(Sprites.hold, Sprites.holdHit, nd.angle, R, GameplayView.J_PP, 0.5)
                    } else if !GameplayView.AUTOPLAY && !isPointerNear(nd.angle, 24) {
                        // Slide 中途松手：只按 Slide 的 Miss 处理（−0.75% 血条）
                        nd.state = NoteData.ST_DONE
                        nd.judged = GameplayView.J_MISS
                        judged += 1
                        combo = 0
                        miss += 1
                        everMiss = true
                        clearRate = max(0, clearRate - 0.75)
                        judgeLabel = "失误"
                        judgeColor = 0xFFB33A28
                        judgeTimer = 0.7
                        missFlash = 1
                        missMarks.append((nd.angle, t))
                        if missMarks.count > 6 { missMarks.removeFirst(missMarks.count - 6) }
                        Sfx.play(Sfx.MISS, 0.42, 1.12)
                    }
                }
            }
        }

        // 特效
        var i = fxList.count - 1
        while i >= 0 {
            let f = fxList[i]
            f.t += dt
            if f.t >= f.life { fxList.remove(at: i) }
            i -= 1
        }
        ptrList.removeAll { $0.touch == nil }

        // 结束
        if !finished && (t >= chart.duration - 0.05 || (audio.isFinished() && t >= chart.duration - 0.8)) {
            finish()
        }
    }

    private func finish() {
        finished = true
        state = GameplayView.ST_RESULT
        resultAnim = 0
        resultTime = 0
        audio.pause()
        gyro.stop()
        // 官方定义：FC = 全程无 Miss；AP = 全程无 Good / Miss
        let fc = miss == 0 && judged > 0
        let ap = fc && good == 0 && judged > 0
        cleared = clearRate >= 70
        newRecord = practice ? false : records.submit(song.id, diff, score, fc, ap)
        layoutOverlayButtons()
        setNeedsDisplay()
    }

    // MARK: - 判定

    private static func norm360(_ a: Float) -> Float {
        var v = a.truncatingRemainder(dividingBy: 360)
        if v < 0 { v += 360 }
        return v
    }

    private static func angleDelta(_ a: Float, _ b: Float) -> Float {
        var d = abs(norm360(a) - norm360(b))
        if d > 180 { d = 360 - d }
        return d
    }

    private func isPointerNear(_ chartAngle: Float, _ tol: Float) -> Bool {
        for p in ptrList {
            let sa = Float(atan2(Double(p.x - cx), Double(cy - p.y))) * 180 / .pi
            let ca = GameplayView.norm360(sa - rotation)
            if GameplayView.angleDelta(ca, chartAngle) <= tol { return true }
        }
        return false
    }

    /// Tap / Slide 的点按：Flick 不参与点按，只能划动命中
    private func handleTap(_ chartAngle: Float, _ radius: CGFloat, _ t: Float) {
        if radius < R * 0.45 || radius > R * 1.55 { return }   // 必须在判定圈带附近
        var best: NoteData? = nil
        var bestAbs: Float = 9, bestDt: Float = 0
        for nd in chart.notes {
            if nd.state != NoteData.ST_PENDING { continue }
            if nd.halfTapTime > 0 { continue }
            if nd.type == NoteData.TYPE_FLICK { continue }
            // Catch / Rotate 不需要点按，只吃旋转
            if nd.type == NoteData.TYPE_CATCH || nd.type == NoteData.TYPE_ROTATE { continue }
            let dt = t - nd.hitTime
            if dt < -GameplayView.TAP_EARLY_MISS || dt > GameplayView.GOOD_W { continue }
            if GameplayView.angleDelta(chartAngle, nd.angle) > GameplayView.MATCH_ANGLE { continue }
            let ad = abs(dt)
            if ad < bestAbs {
                bestAbs = ad
                bestDt = dt
                best = nd
            }
        }
        guard let b = best else { return }

        if b.type == NoteData.TYPE_HOLD {
            let j = judgeSlide(bestDt)
            if j < 0 { return }                  // Slide 只有 ±130ms 的窗口
            applyHit(b, j)
            b.state = NoteData.ST_HOLDING
            b.holdEndTime = b.hitTime + max(0.15, b.holdDuration)
        } else if b.type == NoteData.TYPE_BOTH && b.partner >= 0 && b.partner < chart.notes.count {
            let j = judgeTap(bestDt)
            b.halfTapTime = t
            b.halfTapOffset = bestDt
            let other = chart.notes[b.partner]
            if other.halfTapTime > 0 && abs(other.halfTapTime - t) <= 0.10 {
                let j2 = judgeTap(other.halfTapOffset)
                let worst = max(j, j2)
                applyHit(b, worst)
                applyHit(other, worst)
            }
        } else {
            applyHit(b, judgeTap(bestDt))
        }
    }

    /// 划动经过 Flick：判定只与"是否划到 + 迟到侧时间"有关，一划可连续命中
    private func handleSwipe(_ chartAngle: Float, _ radius: CGFloat, _ t: Float) {
        if radius < R * 0.35 || radius > R * 1.65 { return }
        var best: NoteData? = nil
        var bestDt: Float = 9
        for nd in chart.notes {
            if nd.state != NoteData.ST_PENDING || nd.type != NoteData.TYPE_FLICK { continue }
            let dt = t - nd.hitTime
            if dt < 0 || dt > GameplayView.GOOD_W { continue }
            if GameplayView.angleDelta(chartAngle, nd.angle) > GameplayView.MATCH_ANGLE * 1.6 { continue }
            if dt < bestDt { bestDt = dt; best = nd }
        }
        if let b = best { applyHit(b, judgeFlick(bestDt)) }
    }

    /// Tap：±40ms 完美+，±80ms 完美，±130ms 良好，早于 −130ms 判失误
    private func judgeTap(_ dt: Float) -> Int {
        if dt < -GameplayView.GOOD_W { return GameplayView.J_MISS }
        let ad = abs(dt)
        if ad <= GameplayView.TAP_PP { return GameplayView.J_PP }
        if ad <= GameplayView.TAP_P { return GameplayView.J_PERFECT }
        if ad <= GameplayView.GOOD_W { return GameplayView.J_GOOD }
        return GameplayView.J_MISS
    }

    /// Slide：±130ms 内一律 Perfect+，之外不判
    private func judgeSlide(_ dt: Float) -> Int {
        return abs(dt) <= GameplayView.SLIDE_W ? GameplayView.J_PP : -1
    }

    /// Flick：0~+80ms Perfect+，+80~+130ms Good，早到无效
    private func judgeFlick(_ dt: Float) -> Int {
        if dt < 0 { return -1 }
        if dt <= GameplayView.FLICK_PP { return GameplayView.J_PP }
        return dt <= GameplayView.GOOD_W ? GameplayView.J_GOOD : GameplayView.J_MISS
    }

    /// Catch：窗口结束按与捕捉区的最小角度差结算
    private func resolveCatch(_ n: NoteData) {
        let d = n.catchBest
        if d <= GameplayView.CATCH_PP_DEG { applyHit(n, GameplayView.J_PP) }
        else if d <= GameplayView.CATCH_P_DEG { applyHit(n, GameplayView.J_PERFECT) }
        else if d <= GameplayView.CATCH_G_DEG { applyHit(n, GameplayView.J_GOOD) }
        else { registerMiss(n, gameTime()) }
    }

    /// Rotate：窗口结束按同向峰值转速结算
    private func resolveRotate(_ n: NoteData) {
        let s = n.rotMax
        if s >= GameplayView.ROT_PP_SPD { applyHit(n, GameplayView.J_PP) }
        else if s >= GameplayView.ROT_P_SPD { applyHit(n, GameplayView.J_PERFECT) }
        else if s >= GameplayView.ROT_G_SPD { applyHit(n, GameplayView.J_GOOD) }
        else { registerMiss(n, gameTime()) }
    }

    private func recomputeScore() {
        let s = Double(slidTotal), o = Double(max(1, totalNotes - slidTotal))
        let base = GameplayView.BASE_SCORE / (GameplayView.SLIDE_WEIGHT * s + o)
        let ppNonSlide = pp - ppSlide
        let v = base * (GameplayView.PP_RATE * Double(ppNonSlide) + Double(perfect) + GameplayView.OTHER_RATE * Double(good + ppSlide))
        score = Int(floor(v + 1e-6))
    }

    private func applyHit(_ n: NoteData, _ j: Int) {
        if j < 0 { return }
        if j == GameplayView.J_MISS { registerMiss(n, gameTime()); return }

        n.state = NoteData.ST_DONE
        n.judged = j
        judged += 1
        combo += 1
        if combo > maxCombo { maxCombo = combo }
        comboPulse = 1

        let slide = n.type == NoteData.TYPE_HOLD
        if j == GameplayView.J_PP {
            pp += 1
            if slide { ppSlide += 1 }
            clearRate = min(100, clearRate + (slide ? 50 : 200) / max(1, clearUnit))
        } else if j == GameplayView.J_PERFECT {
            perfect += 1
            clearRate = min(100, clearRate + 200 / max(1, clearUnit))
        } else {
            good += 1
            everGood = true     // 首次 Good：AP 灯灭，连击前缀转 F.
        }
        recomputeScore()

        // 判定文字（官方规则）：Slide 命中不显示判定字；Catch/Rotate 非 Perfect+ 显示「偏离」；
        // Tap/Flick 的 Perfect 与 Good 都按偏差方向显示「过早 / 过晚」
        let angular = n.type == NoteData.TYPE_CATCH || n.type == NoteData.TYPE_ROTATE
        if slide {
            judgeLabel = ""
            judgeColor = 0xFFEBC98E
        } else if j == GameplayView.J_PP {
            judgeLabel = "完美+"
            judgeColor = 0xFFEBC98E
        } else if angular {
            judgeLabel = "偏离"
            judgeColor = j == GameplayView.J_PERFECT ? 0xFFDCEFF5 : 0xFF9E9484
        } else {
            judgeLabel = gameTime() - n.hitTime < 0 ? "过早" : "过晚"
            judgeColor = j == GameplayView.J_PERFECT ? 0xFFDCEFF5 : 0xFF9E9484
        }
        // 打击音
        let sid: Int
        if n.type == NoteData.TYPE_ROTATE { sid = Sfx.ROTATE }
        else if n.type == NoteData.TYPE_FLICK { sid = Sfx.FLICK }
        else if n.type == NoteData.TYPE_CATCH { sid = Sfx.CATCH }
        else if n.type == NoteData.TYPE_HOLD { sid = Sfx.SLIDE }
        else { sid = (j == GameplayView.J_PP ? Sfx.PERFECT : (j == GameplayView.J_PERFECT ? Sfx.GREAT : Sfx.GOOD)) }
        var vol: Float = j == GameplayView.J_PP ? 1.0 : (j == GameplayView.J_PERFECT ? 0.92 : 0.82)
        vol = min(1, vol * (0.88 + min(Float(combo), 60) * 0.002))
        if n.type == NoteData.TYPE_ROTATE { vol *= 0.85 }
        Sfx.play(sid, vol, 1)
        judgeTimer = judgeLabel.count > 0 ? 0.6 : 0
        if n.type == NoteData.TYPE_ROTATE {
            // Rotate 没有贴图精灵：命中只炸星芒
            addFx(nil, nil, n.angle, R, j, 1)
        } else {
            addFx(GameplayView.frameOf(n.type), GameplayView.frameHit(n.type), n.angle, R, j,
                  n.type == NoteData.TYPE_FLICK ? GameplayView.FLICK_SCALE : 1)
        }
    }

    private func registerMiss(_ n: NoteData, _ t: Float) {
        n.state = NoteData.ST_DONE
        n.judged = GameplayView.J_MISS
        judged += 1
        combo = 0
        miss += 1
        everMiss = true
        // 血条：非 Slide −3%，Slide −0.75%
        clearRate = max(0, clearRate - (n.type == NoteData.TYPE_HOLD ? 0.75 : 3))
        judgeLabel = "失误"
        judgeColor = 0xFFB33A28
        judgeTimer = 0.7
        missFlash = 1
        shake = 0.6
        missMarks.append((n.angle, t))
        if missMarks.count > 6 { missMarks.removeFirst(missMarks.count - 6) }
        Sfx.play(Sfx.MISS, 0.60, 1)
    }

    private static func frameOf(_ type: Int) -> CGImage? {
        switch type {
        case NoteData.TYPE_BOTH: return Sprites.both
        case NoteData.TYPE_HOLD: return Sprites.hold
        case NoteData.TYPE_FLICK: return Sprites.flick
        case NoteData.TYPE_CATCH: return Sprites.catchNote
        default: return Sprites.tap
        }
    }

    private static func frameHit(_ type: Int) -> CGImage? {
        switch type {
        case NoteData.TYPE_BOTH: return Sprites.bothHit
        case NoteData.TYPE_HOLD: return Sprites.holdHit
        case NoteData.TYPE_FLICK: return Sprites.flickHit
        case NoteData.TYPE_CATCH: return Sprites.catchHit
        default: return Sprites.tapHit
        }
    }

    /// 命中特效：三帧依次出现
    private func addFx(_ f0: CGImage?, _ f1: CGImage?, _ angle: Float, _ radius: CGFloat, _ j: Int, _ scale: Float) {
        let f = Fx()
        f.a = angle
        f.r = radius
        f.t = 0
        f.life = 0.42
        f.type = j
        f.scale = scale
        f.bmp = f0
        f.bmp2 = f1
        f.radial = (f0 != nil && f0 === Sprites.flick) || (f1 != nil && f1 === Sprites.flickHit)
        fxList.append(f)
        if fxList.count > 90 { fxList.removeFirst() }
    }

    // MARK: - 触摸

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if state == GameplayView.ST_PAUSE || state == GameplayView.ST_RESULT {
            return
        }
        if state != GameplayView.ST_PLAY { return }
        let t = gameTime()
        updatePauseRect()
        for touch in touches {
            let p = touch.location(in: self)
            if pauseRect.contains(p) || pauseBtnRect.contains(p) {
                pauseGame()
                swallowUp = true
                return
            }
            let ptr = Ptr()
            ptr.touch = touch
            ptr.x = p.x
            ptr.y = p.y
            ptr.downT = t
            ptrList.append(ptr)
            if ptrList.count == 1 { swipeX = p.x; swipeY = p.y }
            let dx = p.x - cx, dy = p.y - cy
            let rad = (dx * dx + dy * dy).squareRoot()
            let sa = Float(atan2(Double(dx), Double(-dy))) * 180 / .pi
            handleTap(GameplayView.norm360(sa - rotation), rad, t)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if state != GameplayView.ST_PLAY { return }
        let t = gameTime()
        let all = event?.allTouches ?? touches
        let active = all.filter { $0.phase != .ended && $0.phase != .cancelled }
        for touch in touches {
            guard let ptr = ptrList.first(where: { $0.touch === touch }) else { continue }
            let loc = touch.location(in: self)
            let dx = loc.x - ptr.x
            ptr.x = loc.x
            ptr.y = loc.y
            if dragAllowed() && active.count == 1 {
                dragAccum += Float(dx)
                gyro.addDrag(dx, Ui.density)
            }
        }
        // 划动命中 Flick：位移超过阈值即视为一次滑动（不必抬手、可连续触发）
        if active.count == 1, let touch = active.first {
            let p0 = touch.location(in: self)
            let x = p0.x, y = p0.y
            let mdx = x - swipeX, mdy = y - swipeY
            if mdx * mdx + mdy * mdy > Ui.dp(8) * Ui.dp(8) {
                swipeX = x
                swipeY = y
                let dx = x - cx, dy = y - cy
                let sa = Float(atan2(Double(dx), Double(-dy))) * 180 / .pi
                handleSwipe(GameplayView.norm360(sa - rotation), (dx * dx + dy * dy).squareRoot(), t)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if state == GameplayView.ST_PAUSE || state == GameplayView.ST_RESULT {
            handleOverlayTouch(touches)
            return
        }
        if state != GameplayView.ST_PLAY { return }
        for touch in touches {
            ptrList.removeAll { $0.touch === touch }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if state == GameplayView.ST_PLAY {
            ptrList.removeAll()
        }
    }

    private func dragAllowed() -> Bool {
        return GameplayView.FORCE_DRAG || !gyro.available || !gyro.gyroActive()
    }

    private func handleOverlayTouch(_ touches: Set<UITouch>) {
        if swallowUp { swallowUp = false; return }
        guard let p = touches.first?.location(in: self) else { return }
        if state == GameplayView.ST_PAUSE {
            if btnA.contains(p) { resumeGame() }
            else if btnB.contains(p) { restart() }
            else if btnC.contains(p) { exitToSelect() }
        } else {
            if btnA.contains(p) { restart() }
            else if btnB.contains(p) { exitToSelect() }
        }
    }

    private func pauseGame() {
        if state != GameplayView.ST_PLAY { return }
        state = GameplayView.ST_PAUSE
        audio.pause()
        gyro.stop()
        layoutPauseButtons()
        setNeedsDisplay()
    }

    private func layoutPauseButtons() {
        let bw = min((W - insetLeft - insetRight) * 0.72, Ui.dp(320))
        let bh = Ui.dp(52), gap = Ui.dp(14)
        let cx0 = cx
        let top = H * 0.5 - bh * 1.5 - gap - Ui.dp(44)
        btnA = CGRect(x: cx0 - bw / 2, y: top, width: bw, height: bh)
        btnB = CGRect(x: cx0 - bw / 2, y: top + bh + gap, width: bw, height: bh)
        btnC = CGRect(x: cx0 - bw / 2, y: top + bh * 2 + gap * 2, width: bw, height: bh)
    }

    private func resumeGame() {
        if state != GameplayView.ST_PAUSE { return }
        state = GameplayView.ST_PLAY
        lastFrameTime = 0
        audio.resume()
        gyro.start()
    }

    private func restart() {
        chart.resetRuntime()
        score = 0; combo = 0; maxCombo = 0
        pp = 0; perfect = 0; good = 0; miss = 0; ppSlide = 0
        clearRate = 0; everGood = false; everMiss = false; cleared = false
        judged = 0; newRecord = false
        judgeTimer = 0; judgeLabel = ""; comboPulse = 0; missFlash = 0
        missMarks.removeAll()
        readyTimer = 2.2
        resultAnim = 0; resultTime = 0
        fxList.removeAll(); ptrList.removeAll()
        gyro.reset()
        rotation = 0
        prevRotation = 0
        devSpin = 0
        finished = false
        state = GameplayView.ST_PLAY
        lastFrameTime = 0
        loadAudio()
        audio.play()
        gyro.start()
    }

    // MARK: - 绘制

    private func numFont(_ size: CGFloat, bold: Bool = true) -> UIFont { Ui.nf(size, bold: bold) }
    private func boldFont(_ size: CGFloat) -> UIFont { Ui.tf(size, bold: true) }
    private func medFont(_ size: CGFloat) -> UIFont { Ui.tf(size, medium: true) }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext(), W > 0 else { return }
        let t = gameTime()
        updatePauseRect()

        c.saveGState()
        if shake > 0.01 {
            let s = CGFloat(shake) * Ui.dp(6)
            c.translateBy(x: (CGFloat.random(in: 0..<1) - 0.5) * s, y: (CGFloat.random(in: 0..<1) - 0.5) * s)
        }

        // 背景：盘外深蓝夜色，盘内星空 + 地平线暖光（官方实机样式）
        Ui.fillRect(c, CGRect(x: 0, y: 0, width: W, height: H), col(0xFF0A0E19))
        c.saveGState()
        c.addEllipse(in: CGRect(x: cx - R, y: cy - R, width: R * 2, height: R * 2))
        c.clip()
        Ui.linearGradient(c, clip: CGRect(x: cx - R, y: cy - R, width: R * 2, height: R * 2),
                          colors: [uiColor(0xFF0F1B3C), uiColor(0xFF262C58), uiColor(0xFF454070),
                                   uiColor(0xFF8A5E56), uiColor(0xFFD08B58)],
                          locations: [0, 0.40, 0.62, 0.86, 1],
                          start: CGPoint(x: 0, y: cy - R), end: CGPoint(x: 0, y: cy + R))
        Ui.radialGradient(c, clip: CGRect(x: cx - R, y: cy - R, width: R * 2, height: R * 2),
                          colors: [uiColor(0x66E8A868), uiColor(0x00E8A868)],
                          locations: [0, 1], center: CGPoint(x: cx, y: cy + R * 1.02), radius: R * 1.15)
        Ui.radialGradient(c, clip: CGRect(x: cx - R, y: cy - R, width: R * 2, height: R * 2),
                          colors: [uiColor(0x2E5070C0), uiColor(0x005070C0)],
                          locations: [0, 1], center: CGPoint(x: cx - R * 0.4, y: cy - R * 0.5), radius: R * 1.2)
        drawStars(c, t)
        c.restoreGState()
        drawRing(c, t)
        drawCatchZone(c, t)
        drawNotes(c, t)
        drawFx(c)
        drawEdgeHints(c, t)
        if state != GameplayView.ST_RESULT {
            drawCenter(c, t)
            drawTopBar(c)
            drawProgress(c, t)
        }

        c.restoreGState()

        if state == GameplayView.ST_PAUSE { drawPauseOverlay(c) }
        if state == GameplayView.ST_RESULT { drawResult(c) }

        if settings.showFps() {
            Ui.drawText(c, "\(Int(fps)) fps", x: insetLeft + Ui.dp(10), y: H - insetBottom - Ui.dp(6), font: medFont(Ui.dp(9)), color: col(0xFF8C8375))
        }
    }

    @inline(__always) private func col(_ argb: UInt32) -> UIColor { uiColor(argb) }

    private func drawStars(_ c: CGContext, _ t: Float) {
        for i in 0..<120 {
            // 星空固定在天上，不随盘面旋转（官方实机确认）
            let a = CGFloat(starAngleArr[i]) * .pi / 180
            let d = CGFloat(starDist[i]) * R
            let x = cx + sin(a) * d
            let y = cy - cos(a) * d
            let tw = 0.45 + 0.55 * abs(sin(Double(starPhase[i] + t * 1.2)))
            Ui.fillCircle(c, cx: x, cy: y, r: Ui.dp(CGFloat(starSize[i]) * 0.8),
                          uiColor(0xFFEDE6DA, alpha: 0.55 * CGFloat(tw)))
        }
    }

    private func drawRing(_ c: CGContext, _ t: Float) {
        let baseA: CGFloat = 0.9
        // 官方判定圈为纯白色，红色底晕只在 Miss 瞬间出现
        if missFlash > 0 {
            Ui.strokeCircle(c, cx: cx, cy: cy, r: R, uiColor(0xFFA83020, alpha: 0.35 * CGFloat(missFlash)), width: Ui.dp(14))
        }
        let ringCol = missFlash > 0 ? uiColor(0xFFB33A28, alpha: baseA) : col(0xE6F2ECE1)
        Ui.strokeCircle(c, cx: cx, cy: cy, r: R, ringCol, width: Ui.dp(2.2))

        let ticks = 72
        for i in 0..<ticks {
            let deg = Float(i) * (360 / Float(ticks)) + rotation
            let a = CGFloat(deg) * .pi / 180
            let major = i % 6 == 0
            let r1 = R - (major ? Ui.dp(13) : Ui.dp(7))
            let r2 = R - Ui.dp(2)
            let sx = cx + sin(a) * r1
            let sy = cy - cos(a) * r1
            let ex = cx + sin(a) * r2
            let ey = cy - cos(a) * r2
            Ui.line(c, x1: sx, y1: sy, x2: ex, y2: ey, major ? col(0xF2FFFFFF) : col(0x99AFE8FF),
                    width: major ? Ui.dp(2.4) : Ui.dp(1.4))
        }
        // 判定圈内侧微弱光环
        Ui.strokeCircle(c, cx: cx, cy: cy, r: R - Ui.dp(26), col(0x14D2452A), width: Ui.dp(46))

        // 左右两侧的白色括弧（官方：判定圈水平两侧的双弧线）
        let brackets: [(CGFloat, CGFloat, CGFloat)] = [(R + Ui.dp(6), Ui.dp(2.0), 0.85),
                                                       (R + Ui.dp(12), Ui.dp(1.3), 0.55)]
        for side in [CGFloat(90), CGFloat(270)] {
            for (rr, ww, aa) in brackets {
                Ui.strokePath(c, Ui.ringArcPath(cx: cx, cy: cy, rad: rr, fromDeg: side - 15, sweepDeg: 30),
                              uiColor(0xFFFFFFFF, alpha: aa), width: ww, cap: .round)
            }
        }
    }

    /// 捕捉区：判定圈两侧各一段弧，Catch 音符转到任一侧弧上即可
    /// 官方 Catch 轨道/捕捉区（教程页+实机截图）：
    /// 白色轨道线贯穿直径；品红蝶形光束顶角在圆心、沿轨道两侧张开到判定圈，两端品红辉光；
    /// 捕捉区 = 判定圈上的白色发光圆 + 品红大辉光环（音符接近时点亮，出现前发紫光提示），
    /// 捕捉区外侧白色小箭头指向盘面。
    private func drawCatchZone(_ c: CGContext, _ t: Float) {
        var lit0: Float = 0, lit1: Float = 0
        var trackAngle: Float? = nil
        for nd in chart.notes {
            if nd.type != NoteData.TYPE_CATCH || nd.state == NoteData.ST_DONE { continue }
            let d = nd.hitTime - t
            if d < -0.30 || d > 4.5 { continue }
            let cur = rotation + nd.angle
            let k = Ui.clampF(1 - d / 4.5, 0, 1)   // 时间接近度：提前 4.5s 开始提示
            lit0 = max(lit0, k * Ui.clampF(1 - GameplayView.angleDelta(cur, catchA0) / 28, 0, 1))
            lit1 = max(lit1, k * Ui.clampF(1 - GameplayView.angleDelta(cur, catchA1) / 28, 0, 1))
            if trackAngle == nil { trackAngle = nd.angle }
        }
        guard let ta = trackAngle else { return }
        let aRad = CGFloat(ta + rotation) * .pi / 180

        // 品红蝶形光束：顶角在圆心、宽度∝半径，沿轨道两个方向各张一片（半角约 7°），两端品红辉光
        let half = CGFloat(7.0) * .pi / 180
        let tanH = R * CGFloat(tan(Double(half)))
        for dir in [CGFloat(0), CGFloat.pi] {
            let aa = aRad + dir
            drawPillar(c, a: aa, r1: 0, w1: 0, r2: R, w2: tanH * 1.7,
                       col: uiColor(0xFF7A2BD8, alpha: 0.09))
            drawPillar(c, a: aa, r1: 0, w1: 0, r2: R, w2: tanH * 0.9,
                       col: uiColor(0xFFA83BD8, alpha: 0.15))
            let ex = cx + sin(aa) * R
            let ey = cy - cos(aa) * R
            let g = R * 0.22
            Ui.radialGradient(c, clip: CGRect(x: ex - g, y: ey - g, width: g * 2, height: g * 2),
                              colors: [uiColor(0xFFD903B9, alpha: 0.28), uiColor(0x00D903B9)],
                              locations: [0, 1], center: CGPoint(x: ex, y: ey), radius: g)
        }

        // 轨道线：白色贯穿直径 + 品红亮核心线
        let dx = sin(aRad), dy = -cos(aRad)
        let le = R + Ui.dp(6)
        Ui.line(c, x1: cx - dx * le, y1: cy - dy * le, x2: cx + dx * le, y2: cy + dy * le,
                uiColor(0xFFF2F0F5, alpha: 0.30), width: Ui.dp(2))
        Ui.line(c, x1: cx - dx * le, y1: cy - dy * le, x2: cx + dx * le, y2: cy + dy * le,
                uiColor(0xFFD903B9, alpha: 0.5), width: Ui.dp(2.6))

        // 两侧捕捉区（屏幕固定角度）：白色发光圆 + 品红大辉光环 + 外侧白色小箭头
        let anchors: [Float] = [catchA0, catchA1]
        let lits: [Float] = [lit0, lit1]
        for s in 0..<2 {
            let lit = lits[s]
            let ar = CGFloat(anchors[s]) * .pi / 180
            let zx = cx + sin(ar) * R
            let zy = cy - cos(ar) * R
            let pulse = 0.72 + 0.28 * CGFloat(sin(t * 9))
            // 白色发光圆（捕捉区本体；lit=0 时保留淡光作"即将出现"提示）
            let gw = Ui.dp(30) + Ui.dp(26) * CGFloat(lit)
            Ui.radialGradient(c, clip: CGRect(x: zx - gw, y: zy - gw, width: gw * 2, height: gw * 2),
                              colors: [uiColor(0xFFFFFFFF, alpha: CGFloat(0.20 + 0.55 * lit) * pulse), uiColor(0x00FFFFFF)],
                              locations: [0, 1], center: CGPoint(x: zx, y: zy), radius: gw)
            let wr = Ui.dp(15) + Ui.dp(6) * CGFloat(lit)
            let core = CGPath(ellipseIn: CGRect(x: zx - wr, y: zy - wr, width: wr * 2, height: wr * 2), transform: nil)
            Ui.fillPath(c, core, uiColor(0xFFF6EDF6, alpha: CGFloat(0.30 + 0.60 * lit)))
            // 品红大辉光环
            Ui.strokeCircle(c, cx: zx, cy: zy, r: R * 0.30,
                            uiColor(0xFFE029B4, alpha: CGFloat(0.16 + 0.60 * lit) * pulse), width: R * 0.05)

            // 捕捉区外侧白色小箭头（指向盘面）
            let dirx = sin(ar), diry = -cos(ar)
            let ax = cx + dirx * (R + Ui.dp(26))
            let ay = cy + diry * (R + Ui.dp(26))
            let s2 = Ui.dp(7)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: ax + dirx * s2, y: ay + diry * s2))
            p.addLine(to: CGPoint(x: ax - dirx * s2 - diry * s2, y: ay - diry * s2 + dirx * s2))
            p.addLine(to: CGPoint(x: ax - dirx * s2 + diry * s2, y: ay - diry * s2 - dirx * s2))
            p.closeSubpath()
            Ui.fillPath(c, p, uiColor(0xFFF5F2F8, alpha: 0.85))
        }
    }

    /// 从圆心射向判定圈的一束三角光
    private func drawWedge(_ c: CGContext, _ screenAngle: Float, _ color: UIColor, _ halfDeg: Float) {
        let a0 = CGFloat(screenAngle - halfDeg) * .pi / 180
        let a1 = CGFloat(screenAngle + halfDeg) * .pi / 180
        let p = CGMutablePath()
        p.move(to: CGPoint(x: cx, y: cy))
        p.addLine(to: CGPoint(x: cx + sin(a0) * R, y: cy - cos(a0) * R))
        p.addLine(to: CGPoint(x: cx + sin(a1) * R, y: cy - cos(a1) * R))
        p.closeSubpath()
        Ui.fillPath(c, p, color)
    }

    /// 原版真 3D 透视半径：屏幕半径比 = 0.5(1+p)·D/(D + 20(1−p))（官方逆向公式）。
    /// p=0 出生在 0.069R（半径 2.5/5、深度 23.2），p=1 到判定圈，p→1.16 时深度→0 加速冲出屏幕。
    private func perspectiveRadius(_ p: Float) -> CGFloat {
        let q = min(max(p, 0), GameplayView.PERSP_MAX_P)
        let D = GameplayView.PERSP_D
        let ratio = 0.5 * (1 + q) * D / (D + GameplayView.PERSP_TRAVEL_Z * (1 - q))
        return R * CGFloat(ratio)
    }

    private func drawNotes(_ c: CGContext, _ t: Float) {

        // 轨道光束（Tap/Both 改用下方真实的串向光柱，不再画扇形引导）
        for nd in chart.notes {
            if nd.state != NoteData.ST_PENDING { continue }
            if nd.type == NoteData.TYPE_ROTATE { continue }
            if nd.type == NoteData.TYPE_TAP || nd.type == NoteData.TYPE_BOTH { continue }
            let dt = t - nd.spawnTime
            if dt < 0 { continue }
            let p = dt / nd.travelTime
            if p > 1.18 { continue }
            var inten = Ui.clampF((p - 0.22) / 0.48, 0, 1)
            if p > 0.92 { inten *= Ui.clampF(1 - (p - 0.92) / 0.26, 0, 1) }
            if inten <= 0.01 { continue }
            let colv: UInt32 = nd.type == NoteData.TYPE_HOLD ? 0xFFF0C24A
                : (nd.type == NoteData.TYPE_FLICK ? 0xFFE06A8C
                : (nd.type == NoteData.TYPE_CATCH ? 0xFFC25CE0 : 0xFF4FD0F0))
            let base: Float = nd.type == NoteData.TYPE_CATCH ? 0.30 : 0.26
            drawWedge(c, nd.angle + rotation, uiColor(colv, alpha: CGFloat(base * inten)), 5.4)
        }

        // 轨道光柱（原版 TrackGuideManagerV2）：每枚 Tap/Both 一条楔形光束，
        // 顶角在圆心、宽度∝半径、张到判定圈全径（音符骑在光束上，官方实机实测），
        // 判定前 1.5s 出现、0.1s 淡入、判定（命中/MISS）后立即消失。
        // 轨道细线 = 贯穿整条直径（两端到判定圈，音符骑在线上；官方反向延长线同样存在）。
        // 画在所有音符之下（原版 sorting=-20001）。
        for nd in chart.notes {
            if nd.type != NoteData.TYPE_TAP && nd.type != NoteData.TYPE_BOTH { continue }
            if nd.state == NoteData.ST_DONE { continue }   // 已判定：轨道随音符一起消失
            let dtHit = nd.hitTime - t
            if dtHit > GameplayView.TRACK_GUIDE_APPEAR { continue }
            let fadeIn = Ui.clampF((GameplayView.TRACK_GUIDE_APPEAR - dtHit) / 0.1, 0, 1)
            if fadeIn <= 0.01 { continue }
            let aRad = CGFloat(nd.angle + rotation) * .pi / 180
            let half = CGFloat(GameplayView.GUIDE_HALF_DEG) * .pi / 180
            let wGlow = R * CGFloat(tan(Double(half)))
            // 官方实测（pg_6 逐像素）：楔形辉光 = 中性白蓝柔和渐变三层
            drawPillar(c, a: aRad, r1: 0, w1: 0, r2: R, w2: wGlow * 1.35,
                       col: uiColor(0xFFBFD0E4, alpha: CGFloat(0.08 * fadeIn)))
            drawPillar(c, a: aRad, r1: 0, w1: 0, r2: R, w2: wGlow * 0.8,
                       col: uiColor(0xFFC9D8EA, alpha: CGFloat(0.18 * fadeIn)))
            drawPillar(c, a: aRad, r1: 0, w1: 0, r2: R, w2: wGlow * 0.45,
                       col: uiColor(0xFFD5E2F0, alpha: CGFloat(0.30 * fadeIn)))
            // 轨道细线：一整条贯穿直径（含反向延长线），两端到判定圈外缘，恒定亮度
            let dx = sin(aRad), dy = -cos(aRad)
            let le = R + Ui.dp(6)
            Ui.line(c, x1: cx - dx * le, y1: cy - dy * le, x2: cx + dx * le, y2: cy + dy * le,
                    uiColor(0xFFEFF6FF, alpha: CGFloat(0.14 * fadeIn)), width: Ui.dp(4.5))
            Ui.line(c, x1: cx - dx * le, y1: cy - dy * le, x2: cx + dx * le, y2: cy + dy * le,
                    uiColor(0xFFEFF6FF, alpha: CGFloat(0.42 * fadeIn)), width: Ui.dp(2))
        }

        // 遮盖关系（原版）：大的盖小的——按半径从大到小排序绘制，外圈大音符压住内圈小音符
        var drawList: [(nd: NoteData, p: Float, r: CGFloat)] = []
        for nd in chart.notes {
            let dt = t - nd.spawnTime
            if dt < 0 { continue }
            let p = dt / nd.travelTime
            if p > 1.115 { continue }
            if nd.state == NoteData.ST_HOLDING { continue }
            // 已判定的 Tap/Both 按原版行为继续沿半径加速飞出（越飞越大，自然离屏）
            if nd.state == NoteData.ST_DONE && nd.type != NoteData.TYPE_TAP && nd.type != NoteData.TYPE_BOTH { continue }
            drawList.append((nd, p, perspectiveRadius(p)))
        }
        drawList.sort { $0.r > $1.r }
        for item in drawList {
            let nd = item.nd
            let p = item.p
            let r = item.r
            let screenAngle = nd.angle + rotation
            let a = CGFloat(screenAngle) * .pi / 180
            let x = cx + sin(a) * r
            let y = cy - cos(a) * r

            // 官方 pg_1 实测：音符从中心出生时半透明，随飞行渐显到不透明
            let alpha: CGFloat = 0.15 + 0.85 * CGFloat(Ui.clampF((p - 0.08) / 0.55, 0, 1))
            if nd.type == NoteData.TYPE_ROTATE {
                drawRotateNote(c, t, nd, p, Float(alpha))
                continue
            }
            // 近大远小：外白环直径 = NOTE_D_RATIO × r，与位置用同一个半径，比例与原版逐点一致
            // （贴图短边贴合框 S 里白环占 NOTE_RING_FILL，换算回 S）
            // 官方 Catch 音符明显小于 Tap（实机实测约 0.44 倍）
            var size = CGFloat(GameplayView.NOTE_D_RATIO) * r / CGFloat(GameplayView.NOTE_RING_FILL)
            if nd.type == NoteData.TYPE_CATCH { size *= 0.44 }
            let bmp: CGImage?
            switch nd.type {
            case NoteData.TYPE_BOTH: bmp = Sprites.both
            case NoteData.TYPE_HOLD: bmp = Sprites.hold
            case NoteData.TYPE_FLICK: bmp = Sprites.flick
            case NoteData.TYPE_CATCH: bmp = Sprites.catchNote
            default: bmp = Sprites.tap
            }
            // 音符辉光（官方：音符自带柔和光环，越靠近判定圈越亮）——径向渐变
            // Catch 用淡白粉辉光（官方为品红液滴+白环，无青色光）
            let glowA = (0.12 + 0.16 * CGFloat(Ui.clampF(p, 0, 1))) * alpha
            let g = size * 1.05
            let glowCol: UInt32 = nd.type == NoteData.TYPE_CATCH ? 0xFFF0CCE8 : 0xFF2FB8F0
            Ui.radialGradient(c, clip: CGRect(x: x - g, y: y - g, width: g * 2, height: g * 2),
                              colors: [uiColor(glowCol, alpha: glowA), uiColor(glowCol & 0x00FFFFFF)],
                              locations: [0, 1], center: CGPoint(x: x, y: y), radius: g)
            if nd.type == NoteData.TYPE_FLICK {
                // 光刃沿半径方向：盘面与 Tap 同径，上下光束探出绘制框
                Sprites.drawRot(c, bmp, cx: x, cy: y, size: size * CGFloat(GameplayView.FLICK_SCALE),
                                CGFloat(screenAngle), alpha: alpha)
            } else if nd.type == NoteData.TYPE_TAP || nd.type == NoteData.TYPE_BOTH {
                // 官方预制体缩放 (-1.7, 1.4)：径向 1.7 / 切向 1.4（白环宽高比 1.214）、X 镜像、随盘面旋转
                // 白环：径向 = 0.457·r、切向 = 0.457·r/1.2143，恒定不随 p 变化（官方 GetNoteScale 恒定）
                Sprites.drawAniso(c, bmp, cx: x, cy: y,
                                  w: -size, h: size / CGFloat(GameplayView.NOTE_STRETCH),
                                  CGFloat(screenAngle + 90), alpha: alpha)
            } else if nd.type == NoteData.TYPE_HOLD {
                // 官方 Slide 刀形：圆环对齐音符判定半径，光刃拖向圆心方向（sprite 白环占比 0.848）
                if let blade = Sprites.hudHoldBlade {
                    let box = size * CGFloat(0.927 / 0.848)
                    let off = box * 0.1466
                    Sprites.drawRot(c, blade, cx: x - sin(a) * off, cy: y + cos(a) * off,
                                    size: box, CGFloat(screenAngle), alpha: alpha)
                } else {
                    Sprites.draw(c, bmp, cx: x, cy: y, size: size, alpha: alpha)
                }
            } else {
                Sprites.draw(c, bmp, cx: x, cy: y, size: size, alpha: alpha)
            }
        }

        // BothTap 连接线
        for i in 0..<chart.notes.count {
            let nd = chart.notes[i]
            if nd.type != NoteData.TYPE_BOTH || nd.partner <= i || nd.partner >= chart.notes.count { continue }
            if nd.state == NoteData.ST_DONE { continue }
            let o = chart.notes[nd.partner]
            if o.state == NoteData.ST_DONE { continue }
            let dt = t - nd.spawnTime
            if dt < 0 { continue }
            let p = dt / nd.travelTime
            if p > 1.115 { continue }
            if GameplayView.angleDelta(nd.angle, o.angle) > 120 { continue }
            let r = perspectiveRadius(p)
            let a1 = CGFloat(nd.angle + rotation) * .pi / 180
            let a2 = CGFloat(o.angle + rotation) * .pi / 180
            let x1 = cx + sin(a1) * r, y1 = cy - cos(a1) * r
            let x2 = cx + sin(a2) * r, y2 = cy - cos(a2) * r
            Ui.line(c, x1: x1, y1: y1, x2: x2, y2: y2,
                    uiColor(0xFFF2ECE1, alpha: 0.45 * Ui.clamp(r / R, 0, 1)), width: Ui.dp(2))
        }

        // Hold 进度
        for nd in chart.notes {
            if nd.state != NoteData.ST_HOLDING { continue }
            let remain = max(0, nd.holdEndTime - t)
            let total = max(0.15, nd.holdDuration)
            let prog = 1 - remain / total
            let start = -90 + rotation + nd.angle
            Ui.strokePath(c, Ui.screenArcPath(cx: cx, cy: cy, rad: R, startDeg: CGFloat(start), sweepDeg: 360),
                          col(0x55FFFFFF), width: Ui.dp(9), cap: .round)
            Ui.strokePath(c, Ui.screenArcPath(cx: cx, cy: cy, rad: R, startDeg: CGFloat(start), sweepDeg: CGFloat(-360 * prog)),
                          col(0xFFE8DCC8), width: Ui.dp(9), cap: .round)
        }

        // MISS 标记：沿轨道显示在失误音符的角度位置（官方样式，灰色斜置文字）
        for mk in missMarks {
            let age = t - mk.t
            if age > 1.0 { continue }
            let a = CGFloat(mk.angle + rotation) * .pi / 180
            let rr = R * 0.62
            let x = cx + sin(a) * rr
            let y = cy - cos(a) * rr
            c.saveGState()
            c.translateBy(x: x, y: y)
            c.rotate(by: -a)   // 文字沿切向排布
            Ui.textCenter(c, "MISS", 0, 0, font: boldFont(Ui.dp(13)),
                          color: uiColor(0xFF8E8474, alpha: CGFloat(0.85 * (1 - age))))
            c.restoreGState()
        }
    }

    /// 串向光柱/楔形轨道：沿角度 a 的半径方向、从 r1 到 r2 的渐细四边形（w1/w2 为切向半宽）
    private func drawPillar(_ c: CGContext, a: CGFloat, r1: CGFloat, w1: CGFloat, r2: CGFloat, w2: CGFloat, col: UIColor) {
        if r2 <= r1 || w2 <= 0 { return }
        let ca = cos(a), sa = sin(a)
        func pt(_ rr: CGFloat, _ ww: CGFloat) -> CGPoint {
            CGPoint(x: cx + sa * rr + ca * ww, y: cy - ca * rr + sa * ww)
        }
        c.beginPath()
        c.move(to: pt(r1, w1))
        c.addLine(to: pt(r1, -w1))
        c.addLine(to: pt(r2, -w2))
        c.addLine(to: pt(r2, w2))
        c.closePath()
        c.setFillColor(col.cgColor)
        c.fillPath()
    }

    /// Rotate：从圆心向判定圈扩散的一圈人字箭头环（红=顺时针，蓝=逆时针）
    private func drawRotateNote(_ c: CGContext, _ t: Float, _ nd: NoteData, _ p: Float, _ al: Float) {
        let cw = nd.dir > 0
        // 官方 RotateNote 颜色（RotateNoteCreator）：右/顺时针 = #FF3380，左/逆时针 = #55DFFF
        let colv: UInt32 = cw ? 0xFFFF3380 : 0xFF55DFFF
        let r = max(Ui.dp(10), perspectiveRadius(p))

        // 细环底
        Ui.strokeCircle(c, cx: cx, cy: cy, r: r, uiColor(colv, alpha: CGFloat(0.32 * al)), width: Ui.dp(1.2))

        // 箭头环：官方 RotateRing 原图（103x200，尖端朝上）；_MainTex tiling Y=-30 → 全环 30 段，
        // 每段贴图 200px 对应切向弧长 2πr/30，103px 对应径向厚度；尖端指向旋转方向
        let cnt = 30
        let spin = t * (cw ? 55 : -55)
        let chev = cw ? Sprites.hudChevronRed : Sprites.hudChevronBlue
        if let chev = chev {
            let segLen = 2 * .pi * r / CGFloat(cnt)
            let sc = segLen / 200 * 1.12
            for k in 0..<cnt {
                let ang = spin + Float(k) * (360 / Float(cnt)) + rotation
                let ar = CGFloat(ang) * .pi / 180
                let px = cx + sin(ar) * r, py = cy - cos(ar) * r
                // 贴图尖端(上方)旋转后指向切向旋转方向：cw=ang+90，ccw=ang-90
                let deg = CGFloat(ang + (cw ? 90 : -90))
                Sprites.drawAniso(c, chev, cx: px, cy: py, w: 103 * sc, h: 200 * sc, deg, alpha: CGFloat(0.95 * al))
            }
        } else {
            let sz = Ui.dp(6.4) * CGFloat(0.62 + 0.55 * Ui.clampF(p, 0, 1))
            let colr = uiColor(colv, alpha: CGFloat(0.90 * al))
            let lw = Ui.dp(1.2) + sz * 0.30
            for k in 0..<cnt {
                let ang = spin + Float(k) * (360 / Float(cnt)) + rotation
                let ar = CGFloat(ang) * .pi / 180
                let cxp = cx + sin(ar) * r
                let cyp = cy - cos(ar) * r
                let ta = CGFloat(ang + (cw ? 90 : -90)) * .pi / 180   // 切向
                let tx = sin(ta), ty = -cos(ta)
                let nx = sin(ar), ny = -cos(ar)   // 径向
                let ax = cxp + tx * sz * 0.9, ay = cyp + ty * sz * 0.9
                Ui.line(c, x1: cxp - tx * sz * 0.5 + nx * sz * 0.75, y1: cyp - ty * sz * 0.5 + ny * sz * 0.75,
                        x2: ax, y2: ay, colr, width: lw)
                Ui.line(c, x1: cxp - tx * sz * 0.5 - nx * sz * 0.75, y1: cyp - ty * sz * 0.5 - ny * sz * 0.75,
                        x2: ax, y2: ay, colr, width: lw)
            }
        }

        // 与判定圈重叠前后：左右两侧浮出粗弧
        if p > 0.76 {
            var k = Ui.clampF((p - 0.76) / 0.24, 0, 1)
            if p > 1.0 { k *= Ui.clampF(1 - (p - 1.0) / 0.25, 0, 1) }
            let kk = CGFloat(0.80 * k * al)
            Ui.strokePath(c, Ui.screenArcPath(cx: cx, cy: cy, rad: R, startDeg: -44, sweepDeg: 88),
                          uiColor(colv, alpha: kk), width: Ui.dp(7), cap: .round)
            Ui.strokePath(c, Ui.screenArcPath(cx: cx, cy: cy, rad: R, startDeg: 180 - 44, sweepDeg: 88),
                          uiColor(colv, alpha: kk), width: Ui.dp(7), cap: .round)
        }
    }

    private func drawFx(_ c: CGContext) {
        // 与音符在判定圈（r = R）上的最终尺寸保持一致
        let base = CGFloat(GameplayView.NOTE_D_RATIO) * R / CGFloat(GameplayView.NOTE_RING_FILL)
        for f in fxList {
            let k = f.t / f.life
            let a = CGFloat(f.a + rotation) * .pi / 180
            let rr = f.r
            let x = cx + sin(a) * rr
            let y = cy - cos(a) * rr

            // 帧 1：本体弹起（0 → 0.24）
            if let bmp = f.bmp, k < 0.24 {
                let q = k / 0.24
                let alpha = CGFloat(1 - 0.34 * q)
                let sz = base * CGFloat(f.scale) * (1 + 0.48 * CGFloat(q * q))
                if f.radial { Sprites.drawRot(c, bmp, cx: x, cy: y, size: sz, CGFloat(f.a + rotation), alpha: alpha) }
                else { Sprites.draw(c, bmp, cx: x, cy: y, size: sz, alpha: alpha) }
            }
            // 帧 2：命中态贴图扩散成冲击环（0.22 → 0.62）
            if let bmp2 = f.bmp2, k > 0.22 && k < 0.62 {
                let q = (k - 0.22) / 0.40
                let alpha = CGFloat(150.0 / 255.0 * (1 - q) * (1 - q))
                let sz = base * CGFloat(f.scale) * (1.12 + 0.85 * CGFloat(q))
                if f.radial { Sprites.drawRot(c, bmp2, cx: x, cy: y, size: sz, CGFloat(f.a + rotation), alpha: alpha) }
                else { Sprites.draw(c, bmp2, cx: x, cy: y, size: sz, alpha: alpha) }
            }
            // 帧 3：星芒（0.26 → 1.00）
            if k > 0.26 {
                let q = (k - 0.26) / 0.74
                let sc = CGFloat(0.55 + q * 1.35) * CGFloat(f.scale)
                let qq = CGFloat(1 - q)
                if f.type == GameplayView.J_PP {
                    Sprites.draw(c, Sprites.starGold, cx: x, cy: y, size: min(W, H) * 0.24 * sc, alpha: qq)
                    Sprites.draw(c, Sprites.starAccent, cx: x, cy: y, size: min(W, H) * 0.14 * sc, alpha: CGFloat(200.0 / 255.0) * qq)
                } else if f.type == GameplayView.J_PERFECT {
                    Sprites.draw(c, Sprites.starAccent, cx: x, cy: y, size: min(W, H) * 0.24 * sc, alpha: qq * 0.9)
                } else {
                    Sprites.draw(c, Sprites.star, cx: x, cy: y, size: min(W, H) * 0.24 * sc, alpha: qq * 0.9)
                }
            }
            // 判定文字（原版：沿切向竖排的评级文本，入场弹大后随特效淡出）
            if k < 0.85 {
                let q = min(max((k - 0.10) / 0.16, 0), 1)   // 0.10 → 0.26 弹入
                let pop = CGFloat(1 + 0.5 * (1 - q) * (1 - q))
                let fade = CGFloat(1 - Ui.clampF((k - 0.55) / 0.30, 0, 1))
                let rating: (String, UIColor)
                switch f.type {
                case GameplayView.J_PP: rating = ("PERFECT+", UIColor(red: 1.00, green: 0.82, blue: 0.25, alpha: 1))
                case GameplayView.J_PERFECT: rating = ("PERFECT", UIColor(red: 0.92, green: 0.94, blue: 1.00, alpha: 1))
                case GameplayView.J_GOOD: rating = ("GREAT", UIColor(red: 0.55, green: 0.88, blue: 0.55, alpha: 1))
                default: rating = ("MISS", UIColor(red: 0.85, green: 0.45, blue: 0.45, alpha: 1))
                }
                drawRating(c, text: rating.0, color: rating.1, cx: x, cy: y,
                           size: min(W, H) * 0.058 * pop, alpha: fade)
            }
        }
    }

    /// 评级文字：沿切向竖排（自下而上），带描边阴影，模仿原版 PERFECT+ 观感
    private func drawRating(_ c: CGContext, text: String, color: UIColor, cx: CGFloat, cy: CGFloat, size: CGFloat, alpha: CGFloat) {
        guard alpha > 0.01 else { return }
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        let shadow = NSShadow()
        shadow.shadowColor = UIColor(red: 0, green: 0, blue: 0, alpha: 0.55)
        shadow.shadowOffset = CGSize(width: 1.5, height: 1.5)
        shadow.shadowBlurRadius = 2.5
        let attr: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: .heavy),
            .foregroundColor: color,
            .paragraphStyle: para,
            .shadow: shadow,
            .obliqueness: 0.18   // 斜体，贴近原版评级字型
        ]
        let ns = NSAttributedString(string: text, attributes: attr)
        let sz = ns.size()
        UIGraphicsPushContext(c)
        c.saveGState()
        c.translateBy(x: cx, y: cy)
        c.rotate(by: -.pi / 2)          // 竖排：文字自下而上
        c.setAlpha(alpha)
        ns.draw(at: CGPoint(x: -sz.width / 2, y: -sz.height / 2))
        c.restoreGState()
        UIGraphicsPopContext()
    }

    private func drawEdgeHints(_ c: CGContext, _ t: Float) {
        var shown = 0
        for nd in chart.notes {
            if nd.state != NoteData.ST_PENDING { continue }
            if nd.type == NoteData.TYPE_ROTATE { continue }   // 固定在屏幕内，不需要边缘提示
            let dt = nd.hitTime - t
            if dt < -0.05 { continue }
            if dt > 2.6 { break }
            let p = Ui.clampF((t - nd.spawnTime) / nd.travelTime, 0, 1.25)
            let a = CGFloat(nd.angle + rotation) * .pi / 180
            let x = cx + sin(a) * perspectiveRadius(p)
            let y = cy - cos(a) * perspectiveRadius(p)
            let m = Ui.dp(30)
            let safeL = insetLeft + m, safeR = W - insetRight - m
            let safeT = insetTop + m, safeB = H - insetBottom - m
            if x > safeL && x < safeR && y > safeT && y < safeB { continue }

            var dx = x - cx, dy = y - cy
            let len = (dx * dx + dy * dy).squareRoot()
            if len < 1 { continue }
            dx /= len
            dy /= len
            // 把方向投射到屏幕安全框
            let tx = dx > 0 ? (safeR - cx) / dx : (dx < 0 ? (safeL - cx) / dx : 1e9)
            let ty = dy > 0 ? (safeB - cy) / dy : (dy < 0 ? (safeT - cy) / dy : 1e9)
            let s = min(tx, ty)
            let px = cx + dx * s, py = cy + dy * s

            let sz = Ui.dp(7)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: px + dx * sz * 1.4, y: py + dy * sz * 1.4))
            path.addLine(to: CGPoint(x: px - dy * sz - dx * sz * 0.4, y: py + dx * sz - dy * sz * 0.4))
            path.addLine(to: CGPoint(x: px + dy * sz - dx * sz * 0.4, y: py - dx * sz - dy * sz * 0.4))
            path.closeSubpath()
            Ui.fillPath(c, path, uiColor(0xFFE8DCC8, alpha: 0.75))
            shown += 1
            if shown >= 4 { break }
        }
    }

    private func drawCenter(_ c: CGContext, _ t: Float) {
        // 中央菱形 = 官方样式：半透明菱形（pg_1 实测：描边可见、填充极淡，轨道线/音符从底下穿过仍可见）
        // 官方实机比例：菱形宽 ≈ 8.9% 屏宽 → half ≈ dp(38)
        let half = Ui.dp(38)
        let d = CGMutablePath()
        d.move(to: CGPoint(x: cx, y: cy - half))
        d.addLine(to: CGPoint(x: cx + half * 1.06, y: cy))
        d.addLine(to: CGPoint(x: cx, y: cy + half))
        d.addLine(to: CGPoint(x: cx - half * 1.06, y: cy))
        d.closeSubpath()
        Ui.fillPath(c, d, uiColor(0xFF0D1016, alpha: 0.28))
        Ui.strokePath(c, d, uiColor(0xFFFFFFFF, alpha: 0.30), width: Ui.dp(1.2), cap: .round)
        let bw = Ui.dp(4), bh = Ui.dp(18), gap = Ui.dp(6)
        Ui.fillRect(c, CGRect(x: cx - gap / 2 - bw, y: cy - bh / 2, width: bw, height: bh), uiColor(0xFFF2ECE1, alpha: 0.55))
        Ui.fillRect(c, CGRect(x: cx + gap / 2, y: cy - bh / 2, width: bw, height: bh), uiColor(0xFFF2ECE1, alpha: 0.55))
    }

    /// FC / AP 指示灯：菱形，满足条件实心，破一次变空心
    private func drawLamp(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ on: Bool, _ colv: UInt32) {
        let d = CGMutablePath()
        d.move(to: CGPoint(x: x, y: y - r))
        d.addLine(to: CGPoint(x: x + r, y: y))
        d.addLine(to: CGPoint(x: x, y: y + r))
        d.addLine(to: CGPoint(x: x - r, y: y))
        d.closeSubpath()
        if on {
            Ui.fillPath(c, d, col(colv))
        } else {
            Ui.strokePath(c, d, uiColor(colv, alpha: 0.5), width: Ui.dp(1.1), cap: .round)
        }
    }

    private func drawTopBar(_ c: CGContext) {
        // HUD 压暗带
        let scH = insetTop + Ui.dp(86)
        Ui.linearGradient(c, clip: CGRect(x: 0, y: 0, width: W, height: scH),
                          colors: [uiColor(0x00000000, alpha: 0xB3 / 255.0), uiColor(0x00000000, alpha: 0)],
                          locations: [0, 1], start: .zero, end: CGPoint(x: 0, y: scH))

        let y = insetTop + Ui.dp(34)
        let ds = Ui.dp(5.2)

        // 左：全连（FC）灯（避开刘海/灵动岛安全区）
        let fcOn = miss == 0
        let apOn = good == 0 && miss == 0
        let fSmall10 = boldFont(Ui.dp(10))
        let leftX = insetLeft + Ui.dp(24)
        Ui.drawText(c, "全连", x: leftX, y: y, font: fSmall10, color: fcOn ? col(0xFFE9E3D8) : col(0xFF6B6255), kern: 1.0)
        let lw = Ui.textWidth("全连", font: fSmall10, kern: 1.0)
        let lx = leftX
        drawLamp(c, lx + lw + Ui.dp(13), y - Ui.dp(4), ds, fcOn, 0xFF4FC8E8)

        // 右：完美演奏（AP）灯（左侧让位给官方暂停按钮）
        let rx = W - insetRight - Ui.dp(78)
        Ui.textRight(c, "完美演奏", rx, y, font: fSmall10, color: apOn ? col(0xFFE9E3D8) : col(0xFF6B6255), kern: 1.0)
        let rw = Ui.textWidth("完美演奏", font: fSmall10, kern: 1.0)
        drawLamp(c, rx - rw - Ui.dp(13), y - Ui.dp(4), ds, apOn, 0xFFE8C069)

        // 中：七位分数（官方 Score Back 底板）
        if let sback = Sprites.hudScoreBack {
            Sprites.draw(c, sback, cx: cx, cy: y - Ui.dp(1), size: Ui.dp(34), alpha: 0.85)
        }
        let digits = String(format: "%07d", max(0, score))
        var sb = ""
        for (i, ch) in digits.enumerated() {
            if i > 0 { sb.append("  ") }   // 官方：数字宽间距排开
            sb.append(ch)
        }
        Ui.textCenter(c, sb, cx, y - Ui.dp(1), font: numFont(Ui.dp(14)), color: col(0xFFF2ECE1),
                      shadow: (Ui.dp(8), uiColor(0x66000000)))

        // Clear Rate：分数正下方的细条，70% 处为通关线
        let bw = Ui.dp(236), bx0 = cx - bw / 2, bx1 = cx + bw / 2
        let by = y + Ui.dp(6)
        Ui.fillRect(c, CGRect(x: bx0, y: by, width: bw, height: Ui.dp(2.4)), col(0x38FFFFFF))
        let cr = Ui.clampF(clearRate / 100, 0, 1)
        let crOk = clearRate >= 70
        let flash = 0.62 + 0.38 * sin(Float(CACurrentMediaTime()) * 0.012)
        Ui.fillRect(c, CGRect(x: bx0, y: by, width: max(Ui.dp(1.5), bw * CGFloat(cr)), height: Ui.dp(2.4)),
                    crOk ? uiColor(0xFF4FC8E8, alpha: CGFloat(flash)) : col(0xFFF2ECE1))
        let tx = bx0 + bw * 0.7
        Ui.fillRect(c, CGRect(x: tx - 0.8, y: by - Ui.dp(2.2), width: 1.6, height: Ui.dp(6.8)), col(0xF2FFFFFF))
        Ui.drawText(c, "CLEAR", x: bx1 + Ui.dp(6), y: by + Ui.dp(3.6), font: medFont(Ui.dp(8)),
                    color: crOk ? col(0xFF4FC8E8) : col(0xFF6B6255))

        // 练习模式：倍速与段落，压在条下方
        if let cfg = practiceCfg {
            Ui.textCenter(c, "练习 " + cfg.speedLabel() + "   " + Ui.mmss(CGFloat(sectionStart)) + "–" + Ui.mmss(CGFloat(sectionEnd)),
                          cx, by + Ui.dp(17), font: medFont(Ui.dp(9)), color: col(0xFF8E8474), kern: 1.2)
        }

        // 判定提示：中心菱形正下方，描边 + 文字两层
        if judgeTimer > 0 {
            let k = Ui.clampF(judgeTimer / 0.6, 0, 1)
            let a = CGFloat(255 * min(1, k * 1.6)) / 255.0
            let jy = cy + Ui.dp(82)
            let jf = boldFont(Ui.dp(20))
            Ui.textCenter(c, judgeLabel, cx, jy, font: jf, color: uiColor(0xE60A0807, alpha: a),
                          stroke: (width: Ui.dp(2.6), color: uiColor(0xE60A0807, alpha: a)))
            Ui.textCenter(c, judgeLabel, cx, jy, font: jf, color: uiColor(judgeColor, alpha: a),
                          shadow: (Ui.dp(9), uiColor(0x99000000)))
        }
    }

    private func drawProgress(_ c: CGContext, _ t: Float) {
        let margin = Ui.dp(20)
        let leftX = insetLeft + margin
        let rightX = W - insetRight - margin
        let baseY = H - insetBottom
        let dur = max(0.1, chart.duration)
        let p = Ui.clampF(t / dur, 0, 1)

        // 底部：左曲名（官方标签底板）/ 右等级
        let fSmall = boldFont(Ui.dp(11))
        let titleY = baseY - Ui.dp(26)
        if let plate = Sprites.hudSongLabel {
            let ph = Ui.dp(44)
            Sprites.draw(c, plate, cx: leftX + Ui.dp(14), cy: titleY - Ui.dp(7), size: ph, alpha: 0.9)
        }
        Ui.drawText(c, song.title, x: leftX, y: titleY, font: fSmall, color: uiColor(0xD9F2ECE1))
        Ui.textRight(c, "Lv. \(song.level(diff))", rightX, baseY - Ui.dp(26), font: fSmall, color: col(Ui.DIFF_COLORS[diff]))

        // 右下：连击数（官方位置：右下角，约屏高 77% 处，右缘距边 ≈ dp(16)）
        if combo >= 2 {
            let f = numFont(Ui.dp(30) * (1 + CGFloat(comboPulse) * 0.06))
            Ui.textRight(c, String(combo), W - insetRight - Ui.dp(16), baseY - Ui.dp(72), font: f,
                         color: col(0xFFF2ECE1), shadow: (Ui.dp(10), uiColor(0x66000000)))
        }

        // 底部边缘：歌曲进度条（官方：屏幕最下沿的青色细条）
        let bh2 = Ui.dp(3.4)
        Ui.fillRect(c, CGRect(x: 0, y: H - insetBottom, width: W, height: bh2), col(0x22FFFFFF))
        Ui.fillRect(c, CGRect(x: 0, y: H - insetBottom, width: W * CGFloat(p), height: bh2), col(0xFF54D8F0))
    }

    private func drawPauseOverlay(_ c: CGContext) {
        Ui.fillRect(c, CGRect(x: 0, y: 0, width: W, height: H), col(0xCC0B0908))
        layoutPauseButtons()

        let pw = min((W - insetLeft - insetRight) * 0.82, Ui.dp(372))
        let ppr = CGRect(x: cx - pw / 2, y: btnA.minY - Ui.dp(84), width: pw,
                         height: (btnC.maxY + Ui.dp(30)) - (btnA.minY - Ui.dp(84)))
        Ui.fillCutRect(c, ppr, cut: Ui.dp(24), col(0xFA12100E))
        Ui.strokeCutRect(c, ppr, cut: Ui.dp(24), col(0x1FF0E8DC), width: Ui.dp(1.1))

        Ui.textCenter(c, "已暂停", cx, btnA.minY - Ui.dp(38), font: numFont(Ui.dp(22)), color: col(0xFFF2ECE1))
        Ui.textCenter(c, song.title + "  ·  " + Ui.DIFF_NAMES[diff], cx, btnA.minY - Ui.dp(17),
                      font: boldFont(Ui.dp(11)), color: col(0xFFA79D8D))

        drawBtn(c, btnA, "继续", 0xFFC8402A)
        drawBtn(c, btnB, "重新开始", 0x00000000)
        drawBtn(c, btnC, "返回选曲", 0x00000000)
    }

    private func drawBtn(_ c: CGContext, _ r: CGRect, _ label: String, _ color: UInt32) {
        let solid = (color >> 24) != 0
        if solid {
            // 主操作：直角 + 左端斜切，全页只有这一个实色块
            Ui.fillSkewLeft(c, r, skew: Ui.dp(11), col(color))
        } else {
            Ui.strokeRect(c, r, col(0x30F0E8DC), width: Ui.dp(1))
        }
        Ui.textCenter(c, label, r.midX, r.midY + Ui.dp(5), font: boldFont(Ui.dp(15)),
                      color: solid ? col(0xFFF8F0E6) : col(Ui.TEXT2), kern: solid ? 3.5 : 1.5)
    }

    // MARK: - 结算

    private func rankColor(_ r: String) -> UInt32 {
        switch r {
        case "EX+": return 0xFFE8BC6A
        case "EX": return 0xFFD9A24C
        case "S+": return 0xFFC25A6E
        case "S": return 0xFFB85A6E
        case "A+": return 0xFFB05E76
        case "A": return 0xFFD2452A
        case "B": return 0xFF7C9E63
        case "C": return 0xFFA79D8D
        case "D": return 0xFF7A7264
        case "E": return 0xFF6B6255
        default: return 0xFFCF4B39
        }
    }

    private func ringArc(_ c: CGContext, _ cx0: CGFloat, _ cy0: CGFloat, _ rad: CGFloat, _ fromDeg: CGFloat, _ sweepDeg: CGFloat, _ width: CGFloat, _ color: UIColor) {
        Ui.strokePath(c, Ui.ringArcPath(cx: cx0, cy: cy0, rad: rad, fromDeg: fromDeg, sweepDeg: sweepDeg), color, width: width, cap: .round)
    }

    /// 左右各留缺口的环
    private func brokenRing(_ c: CGContext, _ cx0: CGFloat, _ cy0: CGFloat, _ rad: CGFloat, _ gapDeg: CGFloat, _ width: CGFloat, _ color: UIColor) {
        let half = gapDeg * 0.5
        ringArc(c, cx0, cy0, rad, half, 360 - gapDeg, width, color)
    }

    /// 评级徽章：官方 RANK 徽章图 + 双圈缺口轨道 + 刻度
    private func drawRankBadge(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ rad: CGFloat) {
        let rk = rank()
        let colv = rankColor(rk)
        brokenRing(c, x, y, rad * 1.28, 26, Ui.dp(1.3), uiColor(colv, alpha: 0.30))
        brokenRing(c, x, y, rad, 52, Ui.dp(3), uiColor(colv, alpha: 0.88))
        Ui.strokeTickArc(c, cx: x, cy: y, rad: rad - Ui.dp(1), fromDeg: 34, sweepDeg: 292, count: 13,
                         len: rad * 0.13, width: Ui.dp(1.4), color: uiColor(colv, alpha: 0.55))

        if let badge = Sprites.hudRanks[rk] {
            // 官方 RANK 徽章图（EX+/EX、S+/S 共用官方 01/03 图）
            Sprites.draw(c, badge, cx: x, cy: y, size: rad * 1.72, alpha: 1)
        } else {
            let fsize = rk.count >= 3 ? rad * 0.46 : (rk.count == 2 ? rad * 0.56 : rad * 0.66)
            Ui.textCenter(c, rk, x, y + rad * 0.22, font: numFont(fsize), color: col(colv))
        }
    }

    /// 评级按分数划分
    private func rank() -> String {
        if judged == 0 { return "F" }
        if score >= 1008000 { return "EX+" }
        if score >= 1000000 { return "EX" }
        if score >= 980000 { return "S+" }
        if score >= 950000 { return "S" }
        if score >= 900000 { return "A+" }
        if score >= 850000 { return "A" }
        if score >= 800000 { return "B" }
        if score >= 700000 { return "C" }
        if score >= 600000 { return "D" }
        if score >= 500000 { return "E" }
        return "F"
    }

    /// 结算成就字样（官方五种）
    private func achievement() -> String {
        if totalNotes <= 0 || judged <= 0 { return "" }
        if miss == 0 && good == 0 && perfect == 0 { return "†All Perfect†" }
        if miss == 0 && good == 0 { return "All Perfect" }
        if miss == 0 { return "Full Combo" }
        return cleared ? "Clear" : "Fail"
    }

    private func drawResult(_ c: CGContext) {
        if W > H {
            drawResultLand(c)
            return
        }
        resultAnim = Ui.clampF(resultTime / 0.42, 0, 1)
        let ease = Ui.easeOutCubic(CGFloat(resultAnim))
        let ph = min(H * 0.86, Ui.dp(502))
        let panelTop = (H - ph) * 0.5 + Ui.dp(6)
        let panelBottom = panelTop + ph
        let offset = (1 - ease) * H * 0.9

        Ui.fillRect(c, CGRect(x: 0, y: 0, width: W, height: H), col(0xB30A0807))

        c.saveGState()
        c.translateBy(x: 0, y: offset)

        let pr = CGRect(x: Ui.dp(14), y: panelTop, width: W - Ui.dp(28), height: ph)
        Ui.fillCutRect(c, pr, cut: Ui.dp(26), col(0xFF12100E))
        Ui.strokeCutRect(c, pr, cut: Ui.dp(26), col(0x1FF0E8DC), width: Ui.dp(1.1))

        var y = panelTop + Ui.dp(32)
        Ui.textCenter(c, "结算", cx, y, font: boldFont(Ui.dp(11)), color: col(0xFFA79D8D))
        y += Ui.dp(20)
        if newRecord && resultTime > 0.9 {
            Ui.textCenter(c, "★ 新纪录", cx, y, font: medFont(Ui.dp(9)), color: col(0xFFDDA85B))
            y += Ui.dp(16)
        }
        y += Ui.dp(6)
        Ui.textCenter(c, song.title, cx, y, font: boldFont(Ui.dp(16)), color: col(0xFFF2ECE1),
                      shadow: (Ui.dp(10), uiColor(0x80D2452A)))
        y += Ui.dp(18)
        let pAch = achievement()
        let pTail = practice ? "练习模式" : (cleared ? "通关" : "未通关") + "  \(Int(clearRate))%"
        Ui.textCenter(c, Ui.DIFF_NAMES[diff] + "   ·   " + pTail + (pAch.count > 0 ? "   ·   " + pAch : ""),
                      cx, y, font: boldFont(Ui.dp(11)), color: col(Ui.DIFF_COLORS[diff]))

        // 分数递增
        let k = Ui.clampF((resultTime - 0.15) / 1.0, 0, 1)
        let shownScore = Int(Float(score) * Float(Ui.easeOutCubic(CGFloat(k))))
        y += Ui.dp(46)
        Ui.textCenter(c, String(shownScore), cx, y, font: numFont(Ui.dp(42)), color: col(0xFFF2ECE1),
                      kern: 0.02 * 42, shadow: (Ui.dp(6), uiColor(0xAA000000, alpha: 0xAA / 255.0)))

        // 评级
        y += Ui.dp(52)
        drawRankBadge(c, cx, y, Ui.dp(33))

        // 统计条
        y += Ui.dp(62)
        let names = ["完美+", "完美", "良好", "失误"]
        let vals = [pp, perfect, good, miss]
        let cols: [UInt32] = [0xFFDDA85B, 0xFFE8DCC8, 0xFF9E9484, 0xFFCF4B39]
        let maxV = max(1, max(max(pp, perfect), max(good, miss)))
        let barX = Ui.dp(34)
        let barW = W - barX * 2 - Ui.dp(64) - Ui.dp(46)
        for i in 0..<4 {
            let fSmall = boldFont(Ui.dp(10))
            Ui.drawText(c, names[i], x: barX, y: y + Ui.dp(3), font: fSmall, color: col(cols[i]))
            let bw = barW * CGFloat(vals[i]) / CGFloat(maxV)
            Ui.fillRoundRect(c, CGRect(x: barX + Ui.dp(64), y: y - Ui.dp(8), width: barW, height: Ui.dp(12)), radius: Ui.dp(3), col(0x22F0E8DC))
            Ui.fillRoundRect(c, CGRect(x: barX + Ui.dp(64), y: y - Ui.dp(8), width: max(Ui.dp(2), bw), height: Ui.dp(12)), radius: Ui.dp(3), col(cols[i]))
            Ui.textRight(c, String(vals[i]), W - Ui.dp(34), y + Ui.dp(3), font: fSmall, color: col(0xFFF2ECE1))
            y += Ui.dp(25)
        }

        // 按钮
        let bw2 = min(W * 0.72, Ui.dp(320))
        let bh = Ui.dp(50)
        let by = panelBottom - Ui.dp(18) - bh * 2 - Ui.dp(10)

        // 最大连击
        Ui.textCenter(c, "MAX COMBO  \(maxCombo)", cx, by - Ui.dp(22), font: boldFont(Ui.dp(11)), color: col(0xFFA79D8D))
        btnA = CGRect(x: (W - bw2) / 2, y: by, width: bw2, height: bh)
        btnB = CGRect(x: (W - bw2) / 2, y: by + bh + Ui.dp(10), width: bw2, height: bh)
        drawBtn(c, btnA, "重试", 0xFFC8402A)
        drawBtn(c, btnB, "返回选曲", 0x00000000)
        c.restoreGState()
    }

    /// 横屏结算：官方现行版布局（SongResultV2Window 实机截图逆向）——
    /// 大椭圆碟面（难度色环+刻度盘）+ 分数/下一评级差 + 评级徽章 + 左侧判定盒 +
    /// 底部 通关/全连/完美演奏 徽章行 + 曲名曲师 + 左右角 重试/返回 按钮
    private func drawResultLand(_ c: CGContext) {
        resultAnim = Ui.clampF(resultTime / 0.42, 0, 1)
        let ease = Ui.easeOutCubic(CGFloat(resultAnim))
        let offset = (1 - ease) * H * 0.9

        // 底：官方结算背景为曲绘全屏模糊，这里用暖暗色底
        Ui.fillRect(c, CGRect(x: 0, y: 0, width: W, height: H), col(0xE3201512))

        c.saveGState()
        c.translateBy(x: 0, y: offset)

        let dcol = Ui.DIFF_COLORS[diff]
        // 官方几何（1450×819 截图拟合）：盘面是正圆——圆心 (0.497W, 0.494H)、R=0.35W，
        // 上下出血到屏幕外被裁切（早期"扁椭圆"测量是把曲绘边缘辉光混进了检测）
        let ecx = W * 0.497
        let ecy = H * 0.494
        let R = W * 0.350
        let ePath = CGPath(ellipseIn: CGRect(x: ecx - R, y: ecy - R, width: R * 2, height: R * 2), transform: nil)

        // 圆外的暖色渐晕（官方为曲绘模糊外溢）+ 装饰外环
        Ui.radialGradient(c, clip: CGRect(x: 0, y: 0, width: W, height: H),
                          colors: [uiColor(0xFF4A4046, alpha: 0), uiColor(0xFF2A2326, alpha: 0.85)],
                          locations: [0.72, 1], center: CGPoint(x: ecx, y: ecy), radius: R * 1.35)
        let outerPath = CGPath(ellipseIn: CGRect(x: ecx - R * 1.10, y: ecy - R * 1.10, width: R * 2.20, height: R * 2.20), transform: nil)
        Ui.strokePath(c, outerPath, col(0x14F0E8DC), width: Ui.dp(1.2))

        // 碟面：伪曲绘（主题色斜带 + 圆环图案 + 星点 + 底部压暗），官方圈内是曲绘
        let ac: UInt32 = song.theme == 1 ? 0xFFC25A6E : (song.theme == 2 ? 0xFF7C9E63 : 0xFFC08A3E)
        let dir: CGFloat = song.theme % 2 == 0 ? 1 : -1
        c.saveGState()
        c.addPath(ePath)
        c.clip()
        Ui.fillRect(c, CGRect(x: ecx - R, y: ecy - R, width: R * 2, height: R * 2), col(0xFF141419))
        // 斜带 ×2（同选曲曲绘语言，放大版）
        let bandL = ecx - R * 1.15
        let bandW = R * 2.30
        let b1 = CGMutablePath()
        b1.move(to: CGPoint(x: bandL, y: ecy + R * 0.18))
        b1.addLine(to: CGPoint(x: bandL + bandW, y: ecy - R * 0.30))
        b1.addLine(to: CGPoint(x: bandL + bandW, y: ecy - R * 0.12))
        b1.addLine(to: CGPoint(x: bandL, y: ecy + R * 0.36))
        b1.closeSubpath()
        Ui.fillPath(c, b1, uiColor(ac, alpha: 0.30))
        let b2 = CGMutablePath()
        b2.move(to: CGPoint(x: bandL, y: ecy + R * 0.50))
        b2.addLine(to: CGPoint(x: bandL + bandW, y: ecy - R * 0.02))
        b2.addLine(to: CGPoint(x: bandL + bandW, y: ecy + R * 0.03))
        b2.addLine(to: CGPoint(x: bandL, y: ecy + R * 0.55))
        b2.closeSubpath()
        Ui.fillPath(c, b2, uiColor(ac, alpha: 0.44))
        // 大圆环图案
        Ui.strokeCircle(c, cx: ecx + (dir > 0 ? R * 0.28 : -R * 0.28), cy: ecy - R * 0.29,
                        r: R * 0.26, uiColor(ac, alpha: 0.34), width: Ui.dp(2))
        // 星点
        for i in 0..<46 {
            let sx = ecx - R + CGFloat((i * 97) % 100) / 100 * R * 2
            let sy = ecy - R + CGFloat((i * 53) % 100) / 100 * R * 2
            let dx = sx - ecx, dy = sy - ecy
            if dx * dx + dy * dy > R * R { continue }
            let tw = 0.5 + 0.5 * CGFloat(sin(Double(i) * 2.1))
            Ui.fillRect(c, CGRect(x: sx, y: sy, width: Ui.dp(1.6), height: Ui.dp(1.6)),
                        uiColor(0xFFF0E8DC, alpha: 0.14 + 0.30 * tw))
        }
        // 底部压暗，让白字可读
        Ui.linearGradient(c, clip: CGRect(x: ecx - R, y: ecy - R, width: R * 2, height: R * 2),
                          colors: [uiColor(0xFF100D18, alpha: 0), uiColor(0xFF100D18, alpha: 0.55)],
                          locations: [0, 1],
                          start: CGPoint(x: ecx, y: ecy + R * 0.15),
                          end: CGPoint(x: ecx, y: ecy + R))
        c.restoreGState()

        // 难度色环 + 外圈刻度盘（官方同款：90 根，每 5 根加长）
        Ui.strokePath(c, ePath, uiColor(dcol, alpha: 0.95), width: Ui.dp(4))
        for i in 0..<90 {
            let a = CGFloat(i) / 90 * 2 * .pi
            let c1 = cos(a), s1 = sin(a)
            let long = i % 5 == 0
            let len = long ? Ui.dp(9) : Ui.dp(5)
            let x1 = ecx + s1 * (R + Ui.dp(7))
            let y1 = ecy - c1 * (R + Ui.dp(7))
            let x2 = ecx + s1 * (R + Ui.dp(7) + len)
            let y2 = ecy - c1 * (R + Ui.dp(7) + len)
            Ui.line(c, x1: x1, y1: y1, x2: x2, y2: y2,
                    uiColor(dcol, alpha: long ? 0.55 : 0.30), width: Ui.dp(1.3))
        }

        // 分数（白，黑描边，左对齐）+ 下一评级分差（金，与分数左对齐）
        let k = Ui.clampF((resultTime - 0.15) / 1.0, 0, 1)
        let shownScore = Int(Float(score) * Float(Ui.easeOutCubic(CGFloat(k))))
        let scoreF = numFont(Ui.dp(34))
        let scoreStr = String(shownScore)
        let scoreW = Ui.textWidth(scoreStr, font: scoreF, kern: 0.02 * 34)
        let scoreX = W * 0.345 - scoreW / 2
        Ui.drawText(c, scoreStr, x: scoreX, y: H * 0.315, font: scoreF, color: col(0xFFF5F2EE),
                    kern: 0.02 * 34, shadow: (Ui.dp(7), uiColor(0xCC000000)))
        let thresholds: [Int] = [500000, 600000, 700000, 800000, 850000, 900000, 950000, 980000, 1000000, 1008000]
        var next: Int = 0
        for th in thresholds where score < th { next = th; break }
        if next > 0 && !practice {
            let delta = max(0, next - score)
            Ui.drawText(c, String(format: "+%07d", delta), x: scoreX + Ui.dp(2), y: H * 0.385,
                        font: numFont(Ui.dp(15)), color: col(0xFFE8BC4A), shadow: (Ui.dp(4), uiColor(0x99000000)))
        }

        // 评级徽章（官方 RANK 图）——圆内左中
        let rk = rank()
        if let badge = Sprites.hudRanks[rk] {
            Sprites.draw(c, badge, cx: W * 0.317, cy: H * 0.52, size: W * 0.145, alpha: 1)
        } else {
            Ui.textCenter(c, rk, W * 0.317, H * 0.52, font: numFont(Ui.dp(30)), color: col(rankColor(rk)))
        }

        // 难度 chip（圈内左上）：难度名（· Lv.n，谱面声明了等级才显示）
        let lv = diff < song.levelDecl.count ? song.levelDecl[diff] : 0
        let chipS = lv > 0 ? "\(Ui.DIFF_NAMES[diff]) · Lv.\(lv)" : Ui.DIFF_NAMES[diff]
        let chipF = boldFont(Ui.dp(10))
        let chipW = Ui.textWidth(chipS, font: chipF) + Ui.dp(16)
        let chipR = CGRect(x: W * 0.214, y: H * 0.185, width: chipW, height: Ui.dp(15))
        Ui.fillRoundRect(c, chipR, radius: Ui.dp(3), col(0x88000000))
        Ui.drawText(c, chipS, x: chipR.minX + Ui.dp(8), y: chipR.midY + chipF.capHeight * 0.5, font: chipF, color: col(0xFFF2ECE1))

        // Lv. chip（圈内左下，难度色底）——谱面声明了等级才显示
        if lv > 0 {
            let lvS = "Lv. \(lv)"
            let lvF = boldFont(Ui.dp(9.5))
            let lvW = Ui.textWidth(lvS, font: lvF) + Ui.dp(12)
            let lvR = CGRect(x: W * 0.245, y: H * 0.75, width: lvW, height: Ui.dp(14))
            Ui.fillRoundRect(c, lvR, radius: Ui.dp(3), col(dcol))
            Ui.drawText(c, lvS, x: lvR.minX + Ui.dp(6), y: lvR.midY + lvF.capHeight * 0.5, font: lvF, color: col(0xFFFFFFFF))
        }

        // 左侧判定盒（官方：Perfect+/Perfect/Good/Miss 英文，深色圆角块，青标签白数字）
        let jNames = ["Perfect+", "Perfect", "Good", "Miss"]
        let jVals = [pp, perfect, good, miss]
        let jCols: [UInt32] = [0xFF8FE8E0, 0xFF8FD0E8, 0xFFA8C8E0, 0xFFE88A8A]
        let jx = W * 0.012
        let jw = W * 0.108
        let jh = H * 0.043
        for i in 0..<4 {
            let jy = H * (0.514 + 0.0635 * CGFloat(i))
            let r = CGRect(x: jx, y: jy, width: jw, height: jh)
            Ui.fillRoundRect(c, r, radius: jh * 0.28, col(0x66000000))
            // 最高非零判定行左侧白色高亮条（官方同款）
            if jVals[i] > 0 && jVals.firstIndex(of: jVals.max() ?? 0) == i {
                Ui.fillRect(c, CGRect(x: r.minX + Ui.dp(3), y: r.minY + jh * 0.22, width: Ui.dp(2.4), height: jh * 0.56),
                            col(0xFFF2ECE1))
            }
            Ui.drawText(c, jNames[i], x: r.minX + Ui.dp(11), y: r.midY + Ui.dp(9.5) * 0.36, font: boldFont(Ui.dp(9.5)), color: col(jCols[i]))
            Ui.textRight(c, String(jVals[i]), r.maxX - Ui.dp(9), r.midY + Ui.dp(12) * 0.36,
                         font: numFont(Ui.dp(12)), color: col(0xFFF2ECE1))
        }

        // 底部徽章行：通关 / 全连 / 完美演奏（点亮带框，未点灰）
        let bY = H * 0.846
        let bH = H * 0.048
        let bW = W * 0.152
        let fc = judged > 0 && miss == 0 && good == 0
        let apf = fc && perfect == 0
        let badges: [(String, UInt32, Bool, UInt32)] = [
            ("通关", 0xFFF2ECE1, cleared, 0xFFF2ECE1),
            ("全连", 0xFF5FD8E8, fc, 0xFF5FD8E8),
            ("完美演奏", 0xFFE8C860, apf, 0xFFE8C860),
        ]
        for (i, b) in badges.enumerated() {
            let bx = W * (0.3065 + 0.19 * CGFloat(i)) - bW / 2
            let r = CGRect(x: bx, y: bY, width: bW, height: bH)
            let litCol = b.1
            if b.2 {
                Ui.strokeRoundRect(c, r, radius: bH * 0.2, uiColor(b.3, alpha: 0.9), width: Ui.dp(1.2))
                let ds = Ui.dp(7)
                let dm = CGPoint(x: r.minX + Ui.dp(15), y: r.midY)
                let dp3 = CGMutablePath()
                dp3.move(to: CGPoint(x: dm.x, y: dm.y - ds))
                dp3.addLine(to: CGPoint(x: dm.x + ds * 0.8, y: dm.y))
                dp3.addLine(to: CGPoint(x: dm.x, y: dm.y + ds))
                dp3.addLine(to: CGPoint(x: dm.x - ds * 0.8, y: dm.y))
                dp3.closeSubpath()
                Ui.fillPath(c, dp3, col(b.3))
            }
            Ui.textCenter(c, b.0, r.midX + (b.2 ? Ui.dp(5) : 0), r.midY + Ui.dp(12) * 0.36,
                          font: boldFont(Ui.dp(12)), color: col(b.2 ? litCol : 0xFF7A7268))
        }

        // 曲名 / 曲师
        Ui.textCenter(c, song.title, W * 0.497, H * 0.922, font: boldFont(Ui.dp(15)), color: col(0xFFF2ECE1))
        if song.artist.count > 0 {
            Ui.textCenter(c, song.artist, W * 0.497, H * 0.958, font: medFont(Ui.dp(9.5)), color: col(0xFF9A9288))
        }

        // 右上 分享（装饰）
        let shx = W * 0.935, shy = H * 0.14
        let shs = Ui.dp(11)
        let shp = CGMutablePath()
        shp.move(to: CGPoint(x: shx, y: shy - shs))
        shp.addLine(to: CGPoint(x: shx + shs * 0.8, y: shy))
        shp.addLine(to: CGPoint(x: shx, y: shy + shs))
        shp.addLine(to: CGPoint(x: shx - shs * 0.8, y: shy))
        shp.closeSubpath()
        Ui.strokePath(c, shp, col(0xCCF2ECE1), width: Ui.dp(1.4))
        Ui.textCenter(c, "分享", shx, shy + shs + Ui.dp(10), font: medFont(Ui.dp(9)), color: col(0xCCF2ECE1))

        // 按钮（官方位置）：左下 重试圆钮 (0.052W,0.851H) / 右下 返回 (0.922W,0.851H)
        let bs = W * 0.055
        btnA = CGRect(x: W * 0.052 - bs / 2, y: H * 0.851 - bs / 2, width: bs, height: bs)
        btnB = CGRect(x: W * 0.922 - bs / 2, y: H * 0.851 - bs / 2, width: bs, height: bs)
        drawBtn(c, btnA, "重试", Ui.ACCENT)
        drawBtn(c, btnB, "返回", 0x00000000)

        c.restoreGState()
    }
}
