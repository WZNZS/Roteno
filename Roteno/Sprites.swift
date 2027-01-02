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
    /// 旋转绘制用的行瓦片缓存（见 drawRot：高贴图按行切片绘制）
    private static var tileCache: [ObjectIdentifier: [CGImage]] = [:]
    /// 单块瓦片的源行高：32px（旋转后目标高度远小于真机上会丢行的阈值）
    private static let TILE_H = 32

    private static func loadImage(_ rel: String) -> CGImage? {
        guard let p = Res.bundlePath(rel) else { return nil }
        guard let img = UIImage(contentsOfFile: p) else { return nil }
        return img.cgImage
    }

    /// 一次性把贴图重绘为普通内存位图：强制完整解码，避免 ImageIO 懒加载图元
    /// 在旋转 ctx.draw 时丢行（真机实测 flick.png 顶部约 160 行在旋转绘制中不出现）。
    private static func normalized(_ img: CGImage?) -> CGImage? {
        guard let img = img else { return nil }
        let w = img.width, h = img.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return img }
        ctx.interpolationQuality = .none
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? img
    }

    static func initSprites() {
        if inited { return }
        inited = true
        tap = normalized(loadImage("notes/tap.png"))
        both = normalized(loadImage("notes/both.png"))
        hold = normalized(loadImage("notes/hold.png"))
        flick = normalized(loadImage("notes/flick.png"))
        catchNote = normalized(loadImage("notes/catch.png"))
        star = normalized(loadImage("notes/star.png"))
        starGold = normalized(loadImage("notes/star_gold.png")) ?? star
        starAccent = normalized(loadImage("notes/star_accent.png")) ?? star
        tapHit = normalized(loadImage("notes/tap_hit.png")) ?? tap
        bothHit = normalized(loadImage("notes/both_hit.png")) ?? both
        holdHit = normalized(loadImage("notes/hold_hit.png")) ?? hold
        flickHit = normalized(loadImage("notes/flick_hit.png")) ?? flick
        catchHit = normalized(loadImage("notes/catch_hit.png")) ?? catchNote
        // 官方 HUD 贴图（从官方 APK 提取）
        hudPauseButton = loadImage("hud/pause_button.png")
        hudPauseIcon = loadImage("hud/pause_icon.png")
        hudSongLabel = loadImage("hud/song_label.png")
        hudScoreBack = loadImage("hud/score_back.png")
        hudRatingBack = loadImage("hud/rating_back.png")
        hudRatingFill = loadImage("hud/rating_fill.png")
        hudHoldBlade = normalized(loadImage("hud/hold_blade.png"))
        // 官方 RANK 徽章：EX/S/A+/A 用 01/03/05（EX+/S+ 与 EX/S 同图），B/C/D/E/F 用 06~10
        let rankFiles = ["EX": "rank_01", "S": "rank_03", "A": "rank_05",
                         "B": "rank_06", "C": "rank_07", "D": "rank_08",
                         "E": "rank_09", "F": "rank_10"]
        for (key, file) in rankFiles {
            if let img = loadImage("hud/\(file).png") { hudRanks[key] = img }
        }
        // Rotate 雪佛龙：官方 RotateRing 原图（自带粉/青渐变，不做平涂染色）
        // 蓝版由红版按 #55DFFF 亮度映射生成；此前的 rotate_red/blue.png 切片 alpha 全 0（提取失败）已废弃
        hudChevronRed = loadImage("hud/rotate_ring_red.png")
        hudChevronBlue = loadImage("hud/rotate_ring_blue.png")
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

    /// 同上，但绕锚点顺时针转 deg 度（deg=谱面屏幕角时，贴图"上方"指向圆心外侧，Flick 光刃沿半径方向）。
    /// 真机实测：整张 200×384 的 Flick 贴图一次旋转 ctx.draw 只会画出下半 ~224 行（顶部 ~160 行丢失，
    /// 与具体屏幕尺寸无关、在贴图坐标系中固定），而方形小图（Tap 248×248）旋转绘制完整。
    /// 因此对高贴图按源行切成 TILE_H 高的瓦片逐片绘制：每片目标高度远小于阈值，拼回整张贴图。
    /// 像素映射与原整图绘制严格一致：贴图像素 (u,v) → 旋转坐标系 (u·k − hw, (y0+v)·k − hh)。
    static func drawRot(_ ctx: CGContext, _ img: CGImage?, cx: CGFloat, cy: CGFloat, size: CGFloat,
                        _ deg: CGFloat, alpha: CGFloat = 1, blend: CGBlendMode = .normal) {
        guard let img = img else { return }
        ctx.saveGState()
        ctx.translateBy(x: cx, y: cy)
        ctx.rotate(by: deg * .pi / 180)
        if img.height <= Sprites.TILE_H {
            draw(ctx, img, cx: 0, cy: 0, size: size, alpha: alpha, blend: blend)
            ctx.restoreGState()
            return
        }
        let bw = CGFloat(img.width), bh = CGFloat(img.height)
        let k = size / min(bw, bh)
        let hh = bh * k / 2
        let key = ObjectIdentifier(img)
        var tiles = tileCache[key]
        if tiles == nil {
            var arr: [CGImage] = []
            var yy = 0
            while yy < img.height {
                let ch = min(Sprites.TILE_H, img.height - yy)
                if let t = img.cropping(to: CGRect(x: 0, y: yy, width: img.width, height: ch)) { arr.append(t) }
                yy += ch
            }
            tiles = arr
            tileCache[key] = arr
        }
        var y0 = 0
        for tile in tiles ?? [] {
            let ch = CGFloat(tile.height)
            let tw = bw * k, th = ch * k
            ctx.saveGState()
            ctx.setAlpha(alpha)
            ctx.setBlendMode(blend)
            ctx.translateBy(x: 0, y: (CGFloat(y0) + ch / 2) * k - hh)
            ctx.translateBy(x: -tw / 2, y: th / 2)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(tile, in: CGRect(x: 0, y: 0, width: tw, height: th))
            ctx.restoreGState()
            y0 += tile.height
        }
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
