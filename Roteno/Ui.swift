import UIKit
import CoreText

/// 颜色工具：与 Android 版一致用 ARGB 十六进制书写
@inline(__always) func uiColor(_ argb: UInt32) -> UIColor {
    let a = CGFloat((argb >> 24) & 0xFF) / 255.0
    let r = CGFloat((argb >> 16) & 0xFF) / 255.0
    let g = CGFloat((argb >> 8) & 0xFF) / 255.0
    let b = CGFloat(argb & 0xFF) / 255.0
    return UIColor(red: r, green: g, blue: b, alpha: a)
}

@inline(__always) func uiColor(_ argb: UInt32, alpha: CGFloat) -> UIColor {
    let r = CGFloat((argb >> 16) & 0xFF) / 255.0
    let g = CGFloat((argb >> 8) & 0xFF) / 255.0
    let b = CGFloat(argb & 0xFF) / 255.0
    let a = max(0, min(1, alpha))
    return UIColor(red: r, green: g, blue: b, alpha: a)
}

enum TKAlign { case left, center, right }

/// 绘制与数学小工具 + 视觉规范（配色/字重/圆角）
/// 与 Android 版 Ui.java 一一对应；iOS 下 1pt = 1dp。
enum Ui {
    static let density: CGFloat = 1.0

    // ---------- 配色（与 Android 完全一致） ----------
    static let BG0: UInt32 = 0xFF0C0C0D
    static let BG1: UInt32 = 0xFF131315
    static let PANEL: UInt32 = 0xFF161618
    static let PANEL_HI: UInt32 = 0xFF202023
    static let LINE: UInt32 = 0x1FF0E8DC
    static let TEXT: UInt32 = 0xFFF2ECE1
    static let TEXT2: UInt32 = 0xFFA79D8D
    static let TEXT3: UInt32 = 0xFF6B6255
    static let ACCENT: UInt32 = 0xFFD2452A
    static let ACCENT2: UInt32 = 0xFFC08A3E
    static let GOLD: UInt32 = 0xFFDDA85B
    static let RED: UInt32 = 0xFFCF4B39
    static let SURF: UInt32 = 0xFF17171A

    /// 判定色：金 / 米白 / 雾蓝 / 暗赭
    static let JUDGE_COLORS: [UInt32] = [0xFFE8C069, 0xFFE8E2D6, 0xFF7FA3B8, 0xFF9E4B42]
    /// 难度色：苔绿 / 雾青 / 赭黄 / 绛红
    static let DIFF_COLORS: [UInt32] = [0xFF7C9E63, 0xFF6C8F93, 0xFFC4883C, 0xFFB45C74]
    static let DIFF_NAMES = ["简单", "普通", "困难", "专家"]
    static let DIFF_ROMAN = ["I", "II", "III", "IV"]

    @inline(__always) static func dp(_ v: CGFloat) -> CGFloat { v * density }

    // ---------- 字体 ----------
    // 正文：系统字体（拉丁 SF + 中文苹方，粗体/中等字重与 Android 的 sans-serif / sans-serif-medium 对应）
    // 数字：内嵌 Roboto Condensed（与 Android sans-serif-condensed 同一套字形）
    static func tf(_ size: CGFloat, bold: Bool = false, medium: Bool = false) -> UIFont {
        let s = size * density
        if bold { return UIFont.systemFont(ofSize: s, weight: .bold) }
        if medium { return UIFont.systemFont(ofSize: s, weight: .medium) }
        return UIFont.systemFont(ofSize: s, weight: .regular)
    }

    static func nf(_ size: CGFloat, bold: Bool = true) -> UIFont {
        let s = size * density
        let name = bold ? "RobotoCondensed-Bold" : "RobotoCondensed-Regular"
        if let f = UIFont(name: name, size: s) { return f }
        return UIFont.systemFont(ofSize: s, weight: bold ? .bold : .regular)
    }

    // ---------- 文本 ----------
    private static func makeLine(_ text: String, font: UIFont, color: UIColor, kern: CGFloat) -> CTLine {
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if kern != 0 { attrs[.kern] = kern }
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    }

    static func textWidth(_ text: String, font: UIFont, kern: CGFloat = 0) -> CGFloat {
        if text.isEmpty { return 0 }
        let line = makeLine(text, font: font, color: .black, kern: kern)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    /// 按最大宽度截断（超宽加省略号），对应 Android fit(Paint, String, float)
    static func fit(_ text: String, font: UIFont, kern: CGFloat = 0, maxWidth: CGFloat) -> String {
        if text.isEmpty { return text }
        if textWidth(text, font: font, kern: kern) <= maxWidth { return text }
        let ell = "…"
        let ellW = textWidth(ell, font: font, kern: kern)
        let ns = text as NSString
        var len = ns.length
        while len > 1 && textWidth(ns.substring(to: len), font: font, kern: kern) + ellW > maxWidth { len -= 1 }
        return ns.substring(to: max(1, len)) + ell
    }

    /// 基线对齐绘制文本。x/y 语义同 Android Canvas.drawText：y 为基线；align 只决定 x 是左端/中心/右端。
    @discardableResult
    static func drawText(_ ctx: CGContext, _ text: String, x: CGFloat, y: CGFloat,
                         font: UIFont, color: UIColor, kern: CGFloat = 0,
                         align: TKAlign = .left, maxWidth: CGFloat? = nil,
                         shadow: (blur: CGFloat, color: UIColor)? = nil,
                         stroke: (width: CGFloat, color: UIColor)? = nil) -> CGFloat {
        if text.isEmpty { return 0 }
        let s: String
        if let mw = maxWidth { s = fit(text, font: font, kern: kern, maxWidth: mw) } else { s = text }
        let w = textWidth(s, font: font, kern: kern)
        var px = x
        switch align {
        case .left: break
        case .center: px = x - w / 2
        case .right: px = x - w
        }
        let line = makeLine(s, font: font, color: color, kern: kern)
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 0)  // UIKit 上下文 y 轴向下，翻转字形矩阵，否则文字上下颠倒
        if let st = stroke {
            let sline = makeLine(s, font: font, color: st.color, kern: kern)
            ctx.setTextDrawingMode(.stroke)
            ctx.setStrokeColor(st.color.cgColor)
            ctx.setLineWidth(st.width)
            ctx.setLineJoin(.round)
            ctx.textPosition = CGPoint(x: px, y: y)
            CTLineDraw(sline, ctx)
            ctx.setTextDrawingMode(.fill)
        }
        if let sh = shadow {
            ctx.setShadow(offset: .zero, blur: sh.blur, color: sh.color.cgColor)
        }
        ctx.textPosition = CGPoint(x: px, y: y)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
        return w
    }

    // ---------- 路径构造 ----------
    /// 切角矩形：四个角各切掉 cut
    static func cutPath(_ r: CGRect, cut: CGFloat) -> CGPath {
        let k = min(cut, min(r.width, r.height) * 0.42)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: r.minX + k, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - k, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + k))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - k))
        p.addLine(to: CGPoint(x: r.maxX - k, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + k, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - k))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + k))
        p.closeSubpath()
        return p
    }

    /// 只切左端的梯形：左边缘向内斜（"/" 斜切）
    static func skewLeftPath(_ r: CGRect, skew: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: r.minX + skew, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }

    /// 整条斜切平行四边形
    static func skewRectPath(_ r: CGRect, skew: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: r.minX + skew, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - skew, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }

    static func diamondPath(cx: CGFloat, cy: CGFloat, rad: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: cx, y: cy - rad))
        p.addLine(to: CGPoint(x: cx + rad, y: cy))
        p.addLine(to: CGPoint(x: cx, y: cy + rad))
        p.addLine(to: CGPoint(x: cx - rad, y: cy))
        p.closeSubpath()
        return p
    }

    /// 环形弧（角度制，0° = 12 点方向顺时针）
    static func ringArcPath(cx: CGFloat, cy: CGFloat, rad: CGFloat, fromDeg: CGFloat, sweepDeg: CGFloat) -> CGPath {
        let p = CGMutablePath()
        let steps = max(8, Int(abs(sweepDeg) / 2.5))
        for i in 0...steps {
            let a = (fromDeg + sweepDeg * CGFloat(i) / CGFloat(steps)) * .pi / 180
            let x = cx + sin(a) * rad
            let y = cy - cos(a) * rad
            if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
        }
        return p
    }

    /// Android Canvas.drawArc 角度约定（0° = 3 点方向，顺时针为正）→ 屏幕方位角路径
    static func screenArcPath(cx: CGFloat, cy: CGFloat, rad: CGFloat, startDeg: CGFloat, sweepDeg: CGFloat) -> CGPath {
        ringArcPath(cx: cx, cy: cy, rad: rad, fromDeg: startDeg + 90, sweepDeg: sweepDeg)
    }

    /// 沿弧线均分画短刻度（0° = 12 点顺时针）
    static func strokeTickArc(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, rad: CGFloat,
                              fromDeg: CGFloat, sweepDeg: CGFloat, count: Int, len: CGFloat,
                              width: CGFloat, color: UIColor) {
        let p = CGMutablePath()
        for i in 0...count {
            let a = (fromDeg + sweepDeg * CGFloat(i) / CGFloat(count) - 90) * .pi / 180
            let cs = cos(a), sn = sin(a)
            let l0 = rad - len * 0.5, l1 = rad + len * 0.5
            p.move(to: CGPoint(x: cx + cs * l0, y: cy + sn * l0))
            p.addLine(to: CGPoint(x: cx + cs * l1, y: cy + sn * l1))
        }
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineCap(.butt)
        ctx.addPath(p)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // ---------- 基础绘制 ----------
    @inline(__always) static func fillRect(_ ctx: CGContext, _ r: CGRect, _ color: UIColor) {
        ctx.saveGState()
        ctx.setFillColor(color.cgColor)
        ctx.fill(r)
        ctx.restoreGState()
    }

    static func strokeRect(_ ctx: CGContext, _ r: CGRect, _ color: UIColor, width: CGFloat) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        let inset = width * 0.5
        // Android drawRect stroke 以矩形边缘为中心线：CoreGraphics stroke 同样居中
        _ = inset
        ctx.stroke(r)
        ctx.restoreGState()
    }

    static func fillRoundRect(_ ctx: CGContext, _ r: CGRect, radius: CGFloat, _ color: UIColor) {
        ctx.saveGState()
        ctx.setFillColor(color.cgColor)
        let path = UIBezierPath(roundedRect: r, cornerRadius: radius)
        ctx.addPath(path.cgPath)
        ctx.fillPath()
        ctx.restoreGState()
    }

    static func strokeRoundRect(_ ctx: CGContext, _ r: CGRect, radius: CGFloat, _ color: UIColor, width: CGFloat) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        let path = UIBezierPath(roundedRect: r, cornerRadius: radius)
        ctx.addPath(path.cgPath)
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func fillPath(_ ctx: CGContext, _ path: CGPath, _ color: UIColor) {
        ctx.saveGState()
        ctx.setFillColor(color.cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
    }

    static func strokePath(_ ctx: CGContext, _ path: CGPath, _ color: UIColor, width: CGFloat,
                           cap: CGLineCap = .round, dash: [CGFloat]? = nil) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineCap(cap)
        ctx.setLineJoin(.round)
        if let d = dash { ctx.setLineDash(phase: 0, lengths: d) }
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func fillCircle(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, r: CGFloat, _ color: UIColor) {
        ctx.saveGState()
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        ctx.restoreGState()
    }

    static func strokeCircle(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, r: CGFloat, _ color: UIColor, width: CGFloat, dash: [CGFloat]? = nil) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        if let d = dash { ctx.setLineDash(phase: 0, lengths: d) }
        ctx.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        ctx.restoreGState()
    }

    static func line(_ ctx: CGContext, x1: CGFloat, y1: CGFloat, x2: CGFloat, y2: CGFloat, _ color: UIColor, width: CGFloat, cap: CGLineCap = .round) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineCap(cap)
        ctx.move(to: CGPoint(x: x1, y: y1))
        ctx.addLine(to: CGPoint(x: x2, y: y2))
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 实心三角弧 wedge：圆心 → 两半径端点（对应 drawWedge）
    static func fillWedge(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, r: CGFloat, screenAngle: CGFloat, halfDeg: CGFloat, color: UIColor) {
        let a0 = (screenAngle - halfDeg) * .pi / 180
        let a1 = (screenAngle + halfDeg) * .pi / 180
        let p = CGMutablePath()
        p.move(to: CGPoint(x: cx, y: cy))
        p.addLine(to: CGPoint(x: cx + sin(a0) * r, y: cy - cos(a0) * r))
        p.addLine(to: CGPoint(x: cx + sin(a1) * r, y: cy - cos(a1) * r))
        p.closeSubpath()
        fillPath(ctx, p, color)
    }

    // ---------- 渐变 ----------
    private static func cgGradient(_ colors: [UIColor], _ locations: [CGFloat]) -> CGGradient? {
        let arr = colors.map { $0.cgColor } as CFArray
        return CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: arr, locations: locations)
    }

    static func linearGradient(_ ctx: CGContext, clip: CGRect, colors: [UIColor], locations: [CGFloat],
                               start: CGPoint, end: CGPoint) {
        guard let g = cgGradient(colors, locations) else { return }
        ctx.saveGState()
        ctx.clip(to: clip)
        ctx.drawLinearGradient(g, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    static func radialGradient(_ ctx: CGContext, clip: CGRect, colors: [UIColor], locations: [CGFloat],
                               center: CGPoint, radius: CGFloat, startRadius: CGFloat = 0) {
        guard let g = cgGradient(colors, locations) else { return }
        ctx.saveGState()
        ctx.clip(to: clip)
        ctx.drawRadialGradient(g, startCenter: center, startRadius: startRadius,
                               endCenter: center, endRadius: radius,
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    // ---------- 数学 ----------
    @inline(__always) static func clamp(_ v: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
        return v < a ? a : (v > b ? b : v)
    }

    static func easeOutCubic(_ t: CGFloat) -> CGFloat {
        let f = 1 - t
        return 1 - f * f * f
    }

    static func easeOutBack(_ t: CGFloat) -> CGFloat {
        let c1: CGFloat = 1.70158
        let c3 = c1 + 1
        let f = t - 1
        return 1 + c3 * f * f * f + c1 * f * f
    }

    static func mmss(_ sec: CGFloat) -> String {
        let s = Int(max(0, sec).rounded(.down))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    static func scoreText(_ score: Int) -> String { String(max(0, score)) }
}
