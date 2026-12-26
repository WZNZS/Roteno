import UIKit
import QuartzCore

/**
 延迟校正助手（全屏页面）：
 1) 听音点击：打拍音效按固定节奏响起，用户听到后点击中央圆形按钮，累计 6 次；
 2) 自动按「点击时刻 − 音效触发时刻」取中间值算出音频延迟并写入设置；
 3) 结果页：两条竖线在重拍处重叠（重叠瞬间播放重音），可用 − / + 或拖动滑杆微调延迟，
    点「重试」重新测量，点「结束校正」保存并返回设置。
 交互与界面参考原版「延迟校正助手」。
 */
final class CalibrationView: UIView {

    var onClose: (() -> Void)?

    private let settings: Settings

    // 布局
    private var W: CGFloat = 0, H: CGFloat = 0
    private var insetTop: CGFloat = 0, insetBottom: CGFloat = 0, insetLeft: CGFloat = 0, insetRight: CGFloat = 0
    private var btnCenter = CGPoint.zero
    private var btnR: CGFloat = 46
    private var trackRect = CGRect.zero
    private var rMinus = CGRect.zero
    private var rPlus = CGRect.zero
    private var rRetry = CGRect.zero
    private var rDone = CGRect.zero
    private var rBack = CGRect.zero

    // 流程
    private static let TAPS_NEEDED = 6
    private static let BEAT: CFTimeInterval = 0.8
    private static let LAT_LIMIT_MS: Float = 300
    /// 0 = 听音点击测量；1 = 结果微调
    private var phase = 0

    private var samples: [Double] = []
    private var beats: [(t: CFTimeInterval, used: Bool)] = []
    private var nextBeat: CFTimeInterval = 0
    private var lastBeat: CFTimeInterval = 0
    private var tapFlash: CFTimeInterval = 0

    // 触摸状态
    private var btnPressed = false
    private var dragKnob = false
    private var pressRetry = false
    private var pressDone = false
    private var pressBack = false

    private var link: CADisplayLink?

    // MARK: - init

    init(frame: CGRect, settings: Settings) {
        self.settings = settings
        super.init(frame: frame)
        backgroundColor = uiColor(0xFF0B0A0C)
        contentScaleFactor = UIScreen.main.scale
        isOpaque = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { link?.invalidate() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            startLink()
            if nextBeat == 0 { nextBeat = CACurrentMediaTime() + 0.9 }
        } else {
            stopLink()
        }
    }

    private func startLink() {
        if link == nil {
            let l = CADisplayLink(target: self, selector: #selector(onFrame))
            l.add(to: .main, forMode: .common)
            link = l
        }
    }

    private func stopLink() {
        link?.invalidate()
        link = nil
    }

    @objc private func onFrame() {
        let now = CACurrentMediaTime()
        if now >= nextBeat {
            let t = CACurrentMediaTime()
            // 测量阶段：普通打击音；结果阶段：重叠时的重音
            Sfx.play(phase == 0 ? Sfx.TAP : Sfx.PERFECT, 1.0, 1.0)
            cutOldBeats(t)
            beats.append((t, false))
            lastBeat = t
            nextBeat = t + CalibrationView.BEAT
        }
        setNeedsDisplay()
    }

    private func cutOldBeats(_ now: CFTimeInterval) {
        while let f = beats.first, now - f.t > 2.0 { beats.removeFirst() }
    }

    // MARK: - 布局

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutMetrics()
        setNeedsDisplay()
    }

    private func layoutMetrics() {
        W = bounds.width
        H = bounds.height
        insetTop = safeAreaInsets.top
        insetBottom = safeAreaInsets.bottom
        insetLeft = safeAreaInsets.left
        insetRight = safeAreaInsets.right
        btnR = 46
        btnCenter = CGPoint(x: W / 2, y: H * 0.53)

        let cx = W / 2
        let trackW = min(W * 0.42, 380)
        let ty = H * 0.63
        trackRect = CGRect(x: cx - trackW / 2, y: ty - 1, width: trackW, height: 2)
        let br: CGFloat = 15
        rMinus = CGRect(x: trackRect.minX - 34 - br, y: ty - br, width: br * 2, height: br * 2)
        rPlus = CGRect(x: trackRect.maxX + 34, y: ty - br, width: br * 2, height: br * 2)

        let halfW = min(W * 0.28, 240)
        let by = H * 0.80, bh: CGFloat = 40
        rRetry = CGRect(x: cx - halfW - 4, y: by, width: halfW, height: bh)
        rDone = CGRect(x: cx + 4, y: by, width: halfW, height: bh)
        rBack = CGRect(x: insetLeft + 10, y: H - insetBottom - 36, width: 76, height: 30)
    }

    // MARK: - 流程

    /// 记录一次点击：与最近的未使用节拍配对，累计 6 次后结算
    private func registerTap(_ ts: CFTimeInterval) {
        guard phase == 0, samples.count < CalibrationView.TAPS_NEEDED else { return }
        let now = CACurrentMediaTime()
        cutOldBeats(now)
        var best = -1
        var bestD: CFTimeInterval = 0.34
        for i in 0..<beats.count {
            if beats[i].used { continue }
            let d = abs(ts - beats[i].t)
            if d <= bestD { bestD = d; best = i }
        }
        if best < 0 { return }
        beats[best].used = true
        samples.append(ts - beats[best].t)
        tapFlash = now
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if samples.count >= CalibrationView.TAPS_NEEDED { finishMeasure() }
        setNeedsDisplay()
    }

    private func finishMeasure() {
        guard !samples.isEmpty else { return }
        var sorted = samples.sorted()
        if sorted.count > 4 { sorted.removeFirst(); sorted.removeLast() }   // 去掉最快/最慢各一次，抗手滑
        let mean = sorted.reduce(0, +) / Double(sorted.count)
        let lim = Double(CalibrationView.LAT_LIMIT_MS) / 1000.0
        let v = max(-lim, min(lim, mean))
        settings.setAudioLatency(Float(v))
        phase = 1
        samples.removeAll()
        tapFlash = 0
        setNeedsDisplay()
    }

    private func restartMeasure() {
        phase = 0
        samples.removeAll()
        beats.removeAll()
        tapFlash = 0
        nextBeat = CACurrentMediaTime() + 0.9
        setNeedsDisplay()
    }

    private func close() {
        stopLink()
        onClose?()
    }

    private func setLatencyMs(_ ms: Float) {
        let lim = CalibrationView.LAT_LIMIT_MS
        let v = max(-lim, min(lim, ms))
        settings.setAudioLatency(v / 1000)
    }

    private func adjustLatency(_ deltaMs: Float) {
        let cur = (settings.audioLatency() * 1000).rounded()
        setLatencyMs(cur + deltaMs)
    }

    private func setLatencyFromX(_ x: CGFloat) {
        guard trackRect.width > 1 else { return }
        let f = Float((x - trackRect.minX) / trackRect.width)
        let c = max(0, min(1, f))
        let lim = CalibrationView.LAT_LIMIT_MS
        let v = (c * 2 * lim - lim).rounded()
        setLatencyMs(v)
    }

    // MARK: - 触摸

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        let p = t.location(in: self)
        if rBack.contains(p) { pressBack = true; setNeedsDisplay(); return }
        if phase == 0 {
            let d = hypot(p.x - btnCenter.x, p.y - btnCenter.y)
            if d <= btnR + 36 { btnPressed = true; setNeedsDisplay() }
            return
        }
        if rMinus.insetBy(dx: -8, dy: -12).contains(p) {
            adjustLatency(-5)
            Sfx.play(Sfx.UI, 0.5, 1.0)
            setNeedsDisplay()
            return
        }
        if rPlus.insetBy(dx: -8, dy: -12).contains(p) {
            adjustLatency(5)
            Sfx.play(Sfx.UI, 0.5, 1.0)
            setNeedsDisplay()
            return
        }
        if rRetry.contains(p) { pressRetry = true; setNeedsDisplay(); return }
        if rDone.contains(p) { pressDone = true; setNeedsDisplay(); return }
        let band = CGRect(x: trackRect.minX - 12, y: trackRect.midY - 24, width: trackRect.width + 24, height: 48)
        if band.contains(p) {
            dragKnob = true
            setLatencyFromX(p.x)
            setNeedsDisplay()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        if dragKnob {
            setLatencyFromX(t.location(in: self).x)
            setNeedsDisplay()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        let p = t.location(in: self)
        let wasBtn = btnPressed
        btnPressed = false
        if pressBack {
            pressBack = false
            Sfx.play(Sfx.UI, 0.7, 1.0)
            close()
            return
        }
        if phase == 0 {
            if wasBtn {
                let d = hypot(p.x - btnCenter.x, p.y - btnCenter.y)
                if d <= btnR + 48 { registerTap(t.timestamp) }
            }
            return
        }
        if dragKnob { dragKnob = false; return }
        if pressRetry {
            pressRetry = false
            if rRetry.insetBy(dx: -8, dy: -10).contains(p) {
                Sfx.play(Sfx.UI, 0.6, 1.0)
                restartMeasure()
            } else { setNeedsDisplay() }
            return
        }
        if pressDone {
            pressDone = false
            if rDone.insetBy(dx: -8, dy: -10).contains(p) {
                Sfx.play(Sfx.UI, 0.8, 1.0)
                close()
            } else { setNeedsDisplay() }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        btnPressed = false
        dragKnob = false
        pressRetry = false
        pressDone = false
        pressBack = false
        setNeedsDisplay()
    }

    // MARK: - 绘制

    private func boldFont(_ size: CGFloat) -> UIFont { UIFont.systemFont(ofSize: size, weight: .bold) }
    private func medFont(_ size: CGFloat) -> UIFont { UIFont.systemFont(ofSize: size, weight: .medium) }
    private func numFont(_ size: CGFloat) -> UIFont { Ui.nf(size, bold: true) }
    private func col(_ argb: UInt32) -> UIColor { uiColor(argb) }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext(), W > 0 else { return }
        let now = CACurrentMediaTime()
        layoutMetrics()

        // 背景
        Ui.radialGradient(c, clip: CGRect(x: 0, y: 0, width: W, height: H),
                          colors: [uiColor(0xFF16141B), uiColor(0xFF0A0A0D), uiColor(0xFF070709)],
                          locations: [0, 0.62, 1],
                          center: CGPoint(x: W / 2, y: H * 0.55), radius: max(W, H) * 0.85)

        drawHeader(c)
        if phase == 0 { drawMeasure(c, now) } else { drawResult(c, now) }
        drawBack(c)
    }

    private func drawHeader(_ c: CGContext) {
        let title = "延迟校正助手"
        let f = boldFont(21)
        let tw = Ui.textWidth(title, font: f, kern: 2)
        let baseY = H * 0.17
        let x0 = W / 2 - (tw + 34) / 2

        // 小行星图标
        let ix = x0 + 9, iy = baseY - 7
        Ui.fillCircle(c, cx: ix, cy: iy, r: 7, col(0xFFE2533F))
        c.saveGState()
        c.translateBy(x: ix, y: iy)
        c.rotate(by: -0.5)
        c.scaleBy(x: 1.0, y: 0.42)
        c.setStrokeColor(uiColor(0xFFF2ECE1).cgColor)
        c.setLineWidth(2)
        c.strokeEllipse(in: CGRect(x: -12, y: -12, width: 24, height: 24))
        c.restoreGState()

        Ui.drawText(c, title, x: x0 + 27, y: baseY, font: f, color: col(Ui.TEXT), kern: 2)

        // 标题下渐变线（左红 → 右绿）+ 点线
        let ly = baseY + 11
        let lx0 = W * 0.14, lx1 = W * 0.86
        Ui.linearGradient(c, clip: CGRect(x: lx0, y: ly - 1, width: lx1 - lx0, height: 3),
                          colors: [uiColor(0xCCE2533F), uiColor(0x18F2ECE1), uiColor(0xCC3DCB6E)],
                          locations: [0, 0.5, 1],
                          start: CGPoint(x: lx0, y: ly), end: CGPoint(x: lx1, y: ly))
        var dx = lx0
        while dx <= lx1 {
            Ui.fillCircle(c, cx: dx, cy: ly + 10, r: 1.0, uiColor(0x3CF2ECE1))
            dx += 9
        }
    }

    private func drawBack(_ c: CGContext) {
        let on = pressBack
        Ui.drawText(c, "‹ 返回", x: rBack.midX, y: rBack.midY + 4.5, font: medFont(12.5),
                    color: on ? col(Ui.TEXT) : col(Ui.TEXT2), align: .center)
    }

    // MARK: 测量阶段

    private func drawMeasure(_ c: CGContext, _ now: CFTimeInterval) {
        Ui.textCenter(c, "当你听到打击音效时，点击下方按钮", W / 2, H * 0.285,
                      font: medFont(12.5), color: col(0xFFB9AFA0))
        Ui.textCenter(c, "重复直到校正结束", W / 2, H * 0.33,
                      font: medFont(12.5), color: col(0xFF9A9082))

        // 中央圆形按钮
        let flash = max(0, 1 - (now - tapFlash) / 0.28)
        let breathe = 1 + 0.018 * sin(CGFloat(now) * 2.4)
        let r = btnR * (btnPressed ? 0.93 : 1) * breathe
        let cx = btnCenter.x, cy = btnCenter.y
        Ui.fillCircle(c, cx: cx, cy: cy, r: r * (1.30 + 0.12 * CGFloat(flash)),
                      uiColor(0xFF2BD3E8, alpha: CGFloat(0.08 + 0.20 * flash)))
        Ui.strokeCircle(c, cx: cx, cy: cy, r: r + 7, uiColor(0xFF2BD3E8, alpha: 0.28 + 0.30 * CGFloat(flash)), width: 1.2)
        Ui.fillCircle(c, cx: cx, cy: cy, r: r, col(0xFF07202B))
        Ui.strokeCircle(c, cx: cx, cy: cy, r: r, uiColor(0xFF3FE0F2, alpha: 0.95), width: 3.2)

        // 刻度圈
        for i in 0..<12 {
            let a = CGFloat(i) * .pi / 6
            let r1 = r * 0.80, r2 = r * 0.90
            Ui.line(c, x1: cx + cos(a) * r1, y1: cy + sin(a) * r1,
                    x2: cx + cos(a) * r2, y2: cy + sin(a) * r2,
                    uiColor(0xFF7FE4F2, alpha: 0.45), width: 1.2, cap: .butt)
        }

        // 中央指针（菱形针）
        let nh = r * 0.62, nw = r * 0.11
        let needle = CGMutablePath()
        needle.move(to: CGPoint(x: cx, y: cy - nh))
        needle.addLine(to: CGPoint(x: cx + nw, y: cy))
        needle.addLine(to: CGPoint(x: cx, y: cy + nh))
        needle.addLine(to: CGPoint(x: cx - nw, y: cy))
        needle.closeSubpath()
        Ui.fillPath(c, needle, uiColor(0xFF2BD3E8, alpha: 0.92))
        let inner = CGMutablePath()
        inner.move(to: CGPoint(x: cx, y: cy - nh * 0.62))
        inner.addLine(to: CGPoint(x: cx + nw * 0.48, y: cy))
        inner.addLine(to: CGPoint(x: cx, y: cy + nh * 0.62))
        inner.addLine(to: CGPoint(x: cx - nw * 0.48, y: cy))
        inner.closeSubpath()
        Ui.fillPath(c, inner, uiColor(0xFFEAFBFF))

        // 计数 n/6
        let n = min(samples.count, CalibrationView.TAPS_NEEDED)
        Ui.textCenter(c, "\(n)/\(CalibrationView.TAPS_NEEDED)", W / 2, H * 0.725,
                      font: numFont(12), color: col(Ui.TEXT2))

        // 进度线
        let pw = min(W * 0.42, 360)
        let py = H * 0.77
        Ui.line(c, x1: W / 2 - pw / 2, y1: py, x2: W / 2 + pw / 2, y2: py, uiColor(0x30F2ECE1), width: 2)
        if n > 0 {
            let fw = pw * CGFloat(n) / CGFloat(CalibrationView.TAPS_NEEDED)
            Ui.line(c, x1: W / 2 - pw / 2, y1: py, x2: W / 2 - pw / 2 + fw, y2: py, col(0xFF4FD0F0), width: 2)
        }
    }

    // MARK: 结果阶段

    private func drawResult(_ c: CGContext, _ now: CFTimeInterval) {
        Ui.textCenter(c, "重音会在两条线重叠时响起。", W / 2, H * 0.25,
                      font: medFont(12.5), color: col(0xFFB9AFA0))
        Ui.textCenter(c, "若时机不准，请调整延迟数值或重试校准。", W / 2, H * 0.295,
                      font: medFont(12.5), color: col(0xFF9A9082))

        // 两条竖线：每拍在中心重叠一次，半拍时分离最远
        var frac: CGFloat = 0
        if lastBeat > 0 {
            let u = CGFloat((now - lastBeat) / CalibrationView.BEAT)
            frac = max(0, min(1, u))
        }
        let D = min(W * 0.15, 130)
        let off = D * sin(frac * .pi)
        let near = max(0, 1 - off / 20)
        let lt = H * 0.355, lb = H * 0.535
        let a1 = 0.55 + 0.40 * near
        let a2 = 0.82 + 0.18 * near
        Ui.line(c, x1: W / 2 - off, y1: lt, x2: W / 2 - off, y2: lb,
                uiColor(0xFFF2ECE1, alpha: a1), width: 1.6, cap: .butt)
        Ui.line(c, x1: W / 2 + off, y1: lt, x2: W / 2 + off, y2: lb,
                uiColor(0xFFF2ECE1, alpha: a2), width: 1.6, cap: .butt)
        if near > 0.05 {
            Ui.line(c, x1: W / 2, y1: lt, x2: W / 2, y2: lb,
                    uiColor(0xFF7FE4F2, alpha: 0.35 * near), width: 5, cap: .butt)
        }

        // 延迟滑杆
        let latMs = settings.audioLatency() * 1000
        let lim = CalibrationView.LAT_LIMIT_MS
        let ty = trackRect.midY
        Ui.textCenter(c, "音效延迟校正", W / 2, ty - 18, font: medFont(10.5), color: col(Ui.TEXT2))

        // − / + 圆钮
        Ui.strokeCircle(c, cx: rMinus.midX, cy: rMinus.midY, r: 14, uiColor(0xCCF2ECE1), width: 1.6)
        Ui.textCenter(c, "−", rMinus.midX, rMinus.midY + 5.5, font: boldFont(17), color: col(Ui.TEXT))
        Ui.strokeCircle(c, cx: rPlus.midX, cy: rPlus.midY, r: 14, uiColor(0xCCF2ECE1), width: 1.6)
        Ui.textCenter(c, "+", rPlus.midX, rPlus.midY + 5.5, font: boldFont(17), color: col(Ui.TEXT))

        // 轨道
        Ui.line(c, x1: trackRect.minX, y1: ty, x2: trackRect.maxX, y2: ty, uiColor(0x50F2ECE1), width: 2, cap: .butt)
        let nf = max(0, min(1, (latMs + lim) / (2 * lim)))
        let kx = trackRect.minX + trackRect.width * CGFloat(nf)
        Ui.line(c, x1: trackRect.minX, y1: ty, x2: kx, y2: ty, uiColor(0xFFF2ECE1), width: 2, cap: .butt)
        // 刻度（每 5% 一格，整百毫秒略长）
        for i in 0...40 {
            let tx = trackRect.minX + trackRect.width * CGFloat(i) / 40
            let major = i % 10 == 0
            Ui.line(c, x1: tx, y1: ty + 5, x2: tx, y2: ty + (major ? 9 : 7),
                    uiColor(major ? 0x70F2ECE1 : 0x38F2ECE1), width: 1, cap: .butt)
        }
        Ui.fillCircle(c, cx: kx, cy: ty, r: 6, uiColor(0xFFF2ECE1))

        let ms = Int(latMs.rounded())
        Ui.textCenter(c, "\(ms)ms", W / 2, ty + 36, font: numFont(15), color: col(Ui.TEXT))

        // 底部按钮：重试（红）/ 结束校正（绿）
        let rr = rRetry, rd = rDone
        let sk = CGFloat(10)
        Ui.fillPath(c, Ui.skewRectPath(rr.offsetBy(dx: 0, dy: pressRetry ? 1 : 0), skew: sk),
                    uiColor(0x38CF4B39))
        Ui.strokePath(c, Ui.skewRectPath(rr.offsetBy(dx: 0, dy: pressRetry ? 1 : 0), skew: sk),
                      col(0xFFE2533F), width: 1.6)
        Ui.textCenter(c, "重试", rr.midX, rr.midY + 5 + (pressRetry ? 1 : 0), font: boldFont(13.5),
                      color: col(0xFFEBD3CD), kern: 2)

        Ui.fillPath(c, Ui.skewRectPath(rd.offsetBy(dx: 0, dy: pressDone ? 1 : 0), skew: sk),
                    col(pressDone ? 0xFF149A40 : 0xFF19B34D))
        Ui.textCenter(c, "结束校正", rd.midX, rd.midY + 5 + (pressDone ? 1 : 0), font: boldFont(13.5),
                      color: col(0xFFFFF6EC), kern: 2)
    }
}
