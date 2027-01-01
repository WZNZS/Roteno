import UIKit
import CoreGraphics

/**
 音符与特效精灵：从 Resources/notes 目录的 png 载入（解析式光栅化，可无级缩放）。
 */
enum Sprites {
    static var tap: CGImage?
    static var both: CGImage?
    static var hold: CGImage?
    static var flick: CGImage?
    static var star: CGImage?
    static var starGold: CGImage?
    static var starAccent: CGImage?
    static var catchNote: CGImage?
    /// 命中帧：点下去瞬间换的亮态贴图
    static var tapHit: CGImage?
    static var bothHit: CGImage?
    static var holdHit: CGImage?
    static var flickHit: CGImage?
    static var catchHit: CGImage?
    /// 官方 HUD 贴图（官方 APK 提取）
    static var hudPauseButton: CGImage?
    static var hudPauseIcon: CGImage?
    static var hudSongLabel: CGImage?
    static var hudScoreBack: CGImage?
    static var hudRatingBack: CGImage?
    static var hudRatingFill: CGImage?
    /// 官方 RANK 徽章（RANK-01/03/05~10）
    static var hudRanks: [String: CGImage] = [:]
    /// 官方 Slide（Hold）刀形：圆环+朝内光刃（Note Skin Circular 的 LargeSlide）
    static var hudHoldBlade: CGImage?
    /// 官方白模染色后的 Rotate 雪佛龙与中央菱形
    static var hudChevronRed: CGImage?
    static var hudChevronBlue: CGImage?
    static var hudDiamondCyan: CGImage?
    static var hudDiamondGold: CGImage?

    /// 白模染色：把白色遮罩贴图的可见部分替换为指定颜色（sourceAtop，保留 alpha）
    static func tinted(_ img: CGImage?, _ color: UIColor) -> CGImage? {
        guard let img = img else { return nil }
        let w = img.width, h = img.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        ctx.draw(img, in: rect)
        ctx.setBlendMode(.sourceAtop)
        ctx.setFillColor(color.cgColor)
        ctx.fill(rect)
        return ctx.makeImage()
    }

    private static var inited = false

    private static func loadImage(_ rel: String) -> CGImage? {
        guard let p = Res.bundlePath(rel) else { return nil }
        guard let img = UIImage(contentsOfFile: p) else { return nil }
        return img.cgImage
    }

    static func initSprites() {
        if inited { return }
        inited = true
        tap = loadImage("notes/tap.png")
        both = loadImage("notes/both.png")
        hold = loadImage("notes/hold.png")
        flick = loadImage("notes/flick.png")
        catchNote = loadImage("notes/catch.png")
        star = loadImage("notes/star.png")
        starGold = loadImage("notes/star_gold.png") ?? star
        starAccent = loadImage("notes/star_accent.png") ?? star
        tapHit = loadImage("notes/tap_hit.png") ?? tap
        bothHit = loadImage("notes/both_hit.png") ?? both
        holdHit = loadImage("notes/hold_hit.png") ?? hold
        flickHit = loadImage("notes/flick_hit.png") ?? flick
        catchHit = loadImage("notes/catch_hit.png") ?? catchNote
        // 官方 HUD 贴图（从官方 APK 提取）
        hudPauseButton = loadImage("hud/pause_button.png")
        hudPauseIcon = loadImage("hud/pause_icon.png")
        hudSongLabel = loadImage("hud/song_label.png")
        hudScoreBack = loadImage("hud/score_back.png")
        hudRatingBack = loadImage("hud/rating_back.png")
        hudRatingFill = loadImage("hud/rating_fill.png")
        hudHoldBlade = loadImage("hud/hold_blade.png")
        // 官方 RANK 徽章：EX/S/A+/A 用 01/03/05（EX+/S+ 与 EX/S 同图），B/C/D/E/F 用 06~10
        let rankFiles = ["EX": "rank_01", "S": "rank_03", "A": "rank_05",
                         "B": "rank_06", "C": "rank_07", "D": "rank_08",
                         "E": "rank_09", "F": "rank_10"]
        for (key, file) in rankFiles {
            if let img = loadImage("hud/\(file).png") { hudRanks[key] = img }
        }
        // 官方白模染色：Rotate 雪佛龙（红/蓝）与中央菱形（青/金）
        // 颜色取自官方 RotateNoteCreator：rightColor #FF3380、leftColor #55DFFF
        hudChevronRed = tinted(loadImage("hud/rotate_red.png"), UIColor(red: 1.0, green: 0.20, blue: 0.506, alpha: 1))
        hudChevronBlue = tinted(loadImage("hud/rotate_blue.png"), UIColor(red: 0.333, green: 0.875, blue: 1.0, alpha: 1))
        hudDiamondCyan = tinted(loadImage("hud/pause_button.png"), UIColor(red: 0.36, green: 0.81, blue: 0.91, alpha: 1))
        hudDiamondGold = tinted(loadImage("hud/pause_button.png"), UIColor(red: 0.91, green: 0.75, blue: 0.41, alpha: 1))
    }

    /**
     把贴图「短边」贴合到 size 绘制框里并居中：方形贴图与旧行为一致；
     Flick（200×384）短边是宽度 → 盘面直径与 Tap 相同、光刃上下探出。
     在翻转后的（y 向下）CGContext 中绘制，自动处理 CGImage 上下翻转。
     */
    static func draw(_ ctx: CGContext, _ img: CGImage?, cx: CGFloat, cy: CGFloat, size: CGFloat,
                     alpha: CGFloat = 1, blend: CGBlendMode = .normal) {
        guard let img = img, alpha > 0.001 else { return }
        let bw = CGFloat(img.width), bh = CGFloat(img.height)
        let k = size / min(bw, bh)
        let hw = bw * k / 2, hh = bh * k / 2
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.setBlendMode(blend)
        ctx.translateBy(x: cx - hw, y: cy + hh)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: hw * 2, height: hh * 2))
        ctx.restoreGState()
    }

    /// 同上，但绕锚点顺时针转 deg 度（deg=谱面屏幕角时，贴图"上方"指向圆心外侧，Flick 光刃沿半径方向）
    static func drawRot(_ ctx: CGContext, _ img: CGImage?, cx: CGFloat, cy: CGFloat, size: CGFloat,
                        _ deg: CGFloat, alpha: CGFloat = 1, blend: CGBlendMode = .normal) {
        guard let img = img else { return }
        ctx.saveGState()
        ctx.translateBy(x: cx, y: cy)
        ctx.rotate(by: deg * .pi / 180)
        draw(ctx, img, cx: 0, cy: 0, size: size, alpha: alpha, blend: blend)
        ctx.restoreGState()
    }

    /// 各向异性绘制：绕锚点顺时针转 deg 度后按给定宽高绘制（原版音符沿半径方向拉伸用）。
    /// 可见白环宽 = 0.927 × w、高 = 0.927 × h。
    static func drawAniso(_ ctx: CGContext, _ img: CGImage?, cx: CGFloat, cy: CGFloat,
                          w: CGFloat, h: CGFloat, _ deg: CGFloat, alpha: CGFloat = 1) {
        guard let img = img, alpha > 0.001, abs(w) > 0.5, h > 0.5 else { return }
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.translateBy(x: cx, y: cy)
        ctx.rotate(by: deg * .pi / 180)
        ctx.translateBy(x: -w / 2, y: h / 2)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.restoreGState()
    }
}
