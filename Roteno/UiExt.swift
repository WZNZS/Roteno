import UIKit
import CoreGraphics
import CoreText

extension Ui {
    /// 颜色加透明度（等价于 Android Ui.alpha(color, a)）
    @inline(__always) static func alphaColor(_ argb: UInt32, _ a: CGFloat) -> UIColor {
        return uiColor(argb, alpha: a)
    }

    @inline(__always) static func clampF(_ v: Float, _ a: Float, _ b: Float) -> Float {
        return v < a ? a : (v > b ? b : v)
    }

    // ---------- 路径填充 ----------
    static func fillCutRect(_ ctx: CGContext, _ r: CGRect, cut: CGFloat, _ color: UIColor) {
        fillPath(ctx, cutPath(r, cut: cut), color)
    }

    static func strokeCutRect(_ ctx: CGContext, _ r: CGRect, cut: CGFloat, _ color: UIColor, width: CGFloat) {
        strokePath(ctx, cutPath(r, cut: cut), color, width: width, cap: .round)
    }

    static func fillSkewLeft(_ ctx: CGContext, _ r: CGRect, skew: CGFloat, _ color: UIColor) {
        fillPath(ctx, skewLeftPath(r, skew: skew), color)
    }

    /// 描边切角矩形（虚线）
    static func strokeCutRectDash(_ ctx: CGContext, _ r: CGRect, cut: CGFloat, _ color: UIColor, width: CGFloat, dash: [CGFloat]) {
        strokePath(ctx, cutPath(r, cut: cut), color, width: width, cap: .butt, dash: dash)
    }

    // ---------- 文本对齐 ----------
    @discardableResult
    static func textCenter(_ ctx: CGContext, _ text: String, _ x: CGFloat, _ y: CGFloat,
                           font: UIFont, color: UIColor, kern: CGFloat = 0,
                           maxWidth: CGFloat? = nil,
                           shadow: (blur: CGFloat, color: UIColor)? = nil,
                           stroke: (width: CGFloat, color: UIColor)? = nil) -> CGFloat {
        return drawText(ctx, text, x: x, y: y, font: font, color: color, kern: kern, align: .center,
                        maxWidth: maxWidth, shadow: shadow, stroke: stroke)
    }

    @discardableResult
    static func textRight(_ ctx: CGContext, _ text: String, _ x: CGFloat, _ y: CGFloat,
                          font: UIFont, color: UIColor, kern: CGFloat = 0,
                          maxWidth: CGFloat? = nil,
                          shadow: (blur: CGFloat, color: UIColor)? = nil,
                          stroke: (width: CGFloat, color: UIColor)? = nil) -> CGFloat {
        return drawText(ctx, text, x: x, y: y, font: font, color: color, kern: kern, align: .right,
                        maxWidth: maxWidth, shadow: shadow, stroke: stroke)
    }

    @discardableResult
    static func textLeft(_ ctx: CGContext, _ text: String, _ x: CGFloat, _ y: CGFloat,
                         font: UIFont, color: UIColor, kern: CGFloat = 0,
                         maxWidth: CGFloat? = nil,
                         shadow: (blur: CGFloat, color: UIColor)? = nil,
                         stroke: (width: CGFloat, color: UIColor)? = nil) -> CGFloat {
        return drawText(ctx, text, x: x, y: y, font: font, color: color, kern: kern, align: .left,
                        maxWidth: maxWidth, shadow: shadow, stroke: stroke)
    }

    /// 单行截断（直接包一层，省略号规则同 Ui.fit）
    static func fitText(_ text: String, font: UIFont, kern: CGFloat = 0, maxWidth: CGFloat) -> String {
        return fit(text, font: font, kern: kern, maxWidth: maxWidth)
    }
}
