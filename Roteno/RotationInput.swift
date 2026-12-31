import Foundation
import CoreMotion

/**
 陀螺仪视口控制：手机绕「屏幕法线」旋转（像转方向盘）→ 谱面旋转。

 用设备姿态四元数的相对扭转角（swing-twist 分解）而不是「绕重力轴的偏航角」：
 - 手机平放时两者完全等价（屏幕法线 ≈ 重力轴，指南针式水平旋转）；
 - 手机立起来 / 倾斜握持时，绕屏幕法线仍然是 1:1；旧实现取绕重力轴的偏航角，
   有效角速度会乘 cos(倾角) —— 越接近垂直越慢，接近垂直时还有万向节锁会跳变。
 - 相对起始姿态求扭转角，不靠陀螺仪积分，长时间游玩不会漂移。

 无陀螺仪设备可用手指拖动作为等效输入。（Android 版 GyroController 的 iOS 实现）
 */
final class RotationInput {
    private let mgr = CMMotionManager()
    private var active = false
    private(set) var available = false

    private var q0: (w: Float, x: Float, y: Float, z: Float)?   // 起始姿态（参考→设备）
    private var lastTwist: Float = Float.nan                    // 上一帧扭转角（弧度，未展开）

    private var target: Float = 0      // 目标旋转角（度，顺时针为正）
    private var smooth: Float = 0      // 平滑输出
    private var invert = false
    private var totalDelta: Float = 0  // 传感器累计变化量，用于检测是否真的在动
    private var rawSpin: Float = 0     // 设备顺时针角速度（度/秒，正 = 顺时针）

    init() {
        available = mgr.isDeviceMotionAvailable
    }

    func setInvert(_ b: Bool) { invert = b }

    func start() {
        if !available || active { return }
        active = true
        q0 = nil
        lastTwist = Float.nan
        totalDelta = 0
        rawSpin = 0
        mgr.deviceMotionUpdateInterval = 1.0 / 120.0
        mgr.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] dm, _ in
            guard let self = self, let att = dm?.attitude else { return }
            let q = (w: Float(att.quaternion.w), x: Float(att.quaternion.x),
                     y: Float(att.quaternion.y), z: Float(att.quaternion.z))

            // 设备绕自身屏幕法线（z 轴）的角速度，顺时针为正
            if let rate = dm?.rotationRate {
                self.rawSpin = Float(-rate.z) * 180 / .pi
            }

            guard let q0 = self.q0 else {
                self.q0 = q
                self.lastTwist = 0
                return
            }
            // 相对旋转（起始设备系 → 当前设备系）：q ⊗ q0⁻¹
            let inv = (w: q0.w, x: -q0.x, y: -q0.y, z: -q0.z)
            let rel = RotationInput.mul(q, inv)
            // swing-twist 分解：绕 z 轴的扭转角 = 2·atan2(z, w)
            let twist = 2 * atan2(rel.z, rel.w)
            if self.lastTwist.isNaN { self.lastTwist = twist; return }
            var d = twist - self.lastTwist
            while d > .pi { d -= 2 * .pi }
            while d < -.pi { d += 2 * .pi }
            self.lastTwist = twist
            let deg = d * 180 / .pi
            if abs(deg) < 0.0005 { return }
            self.totalDelta += abs(deg)
            self.target += (self.invert ? deg : -deg)
        }
    }

    private static func mul(_ a: (w: Float, x: Float, y: Float, z: Float),
                            _ b: (w: Float, x: Float, y: Float, z: Float)) -> (w: Float, x: Float, y: Float, z: Float) {
        return (a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
                a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
                a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
                a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w)
    }

    func stop() {
        if active {
            mgr.stopDeviceMotionUpdates()
            active = false
        }
    }

    /// 手指拖动（等效旋转），dx 为像素位移
    func addDrag(_ dx: CGFloat, _ density: CGFloat) {
        let v = Float(dx) / Float(max(1, density)) * 0.55 * (invert ? -1 : 1)
        target += v
    }

    func update(_ dt: Float) {
        // 轻量一阶平滑：时间常数约 12ms（原来 45ms 会明显拖手），既压掉传感器抖动又几乎不增加延迟
        let k = 1 - exp(-dt / 0.012)
        smooth += (target - smooth) * k
    }

    /// 当前用于渲染与判定的旋转角（度，顺时针为正）
    func getDegrees() -> Float { smooth }

    /// 设备顺时针角速度（度/秒，正 = 顺时针），不受 invert 影响，用于 Rotate 音符判定
    func spinRate() -> Float { rawSpin }

    func setDegrees(_ v: Float) {
        target = v
        smooth = v
    }

    func reset() {
        target = 0
        smooth = 0
        q0 = nil
        lastTwist = Float.nan
        totalDelta = 0
        rawSpin = 0
    }

    func gyroActive() -> Bool {
        return active && totalDelta > 2
    }
}
