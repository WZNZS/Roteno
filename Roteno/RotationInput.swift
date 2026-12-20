import Foundation
import CoreMotion

/**
 陀螺仪视口控制：手机水平旋转（绕重力轴）→ 谱面旋转。
 无陀螺仪设备可用手指拖动作为等效输入。（Android 版 GyroController 的 iOS 实现）
 */
final class RotationInput {
    private let mgr = CMMotionManager()
    private var active = false
    private(set) var available = false
    private var lastYaw: Float = Float.nan

    private var target: Float = 0      // 目标旋转角（度）
    private var smooth: Float = 0      // 平滑输出
    private var sensitivity: Float = 1
    private var invert = false
    private var totalDelta: Float = 0  // 传感器累计变化量，用于检测是否真的在动

    init() {
        available = mgr.isDeviceMotionAvailable
    }

    func setSensitivity(_ s: Float) { sensitivity = s }
    func setInvert(_ b: Bool) { invert = b }

    func start() {
        if !available || active { return }
        active = true
        lastYaw = Float.nan
        totalDelta = 0
        mgr.deviceMotionUpdateInterval = 1.0 / 60.0
        mgr.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: .main) { [weak self] dm, _ in
            guard let self = self, let q = dm?.attitude.quaternion else { return }
            // 绕重力轴（Z 轴）的偏航角
            let qw = Float(q.w), qx = Float(q.x), qy = Float(q.y), qz = Float(q.z)
            let yaw = atan2(2 * (qw * qz + qx * qy), 1 - 2 * (qy * qy + qz * qz))
            if self.lastYaw.isNaN {
                self.lastYaw = yaw
                return
            }
            var d = yaw - self.lastYaw
            while d > .pi { d -= 2 * .pi }
            while d < -.pi { d += 2 * .pi }
            self.lastYaw = yaw
            let deg = d * 180 / .pi
            if abs(deg) < 0.001 { return }
            self.totalDelta += abs(deg)
            self.target += (self.invert ? deg : -deg) * self.sensitivity
        }
    }

    func stop() {
        if active {
            mgr.stopDeviceMotionUpdates()
            active = false
        }
    }

    /// 手指拖动（等效旋转），dx 为像素位移
    func addDrag(_ dx: CGFloat, _ density: CGFloat) {
        let v = Float(dx) / Float(max(1, density)) * 0.55 * sensitivity * (invert ? -1 : 1)
        target += v
    }

    func update(_ dt: Float) {
        let k = min(1, dt * 22)
        smooth += (target - smooth) * k
    }

    /// 当前用于渲染与判定的旋转角（度，顺时针为正）
    func getDegrees() -> Float { smooth }

    func setDegrees(_ v: Float) {
        target = v
        smooth = v
    }

    func reset() {
        target = 0
        smooth = 0
        lastYaw = Float.nan
        totalDelta = 0
    }

    func gyroActive() -> Bool {
        return active && totalDelta > 2
    }
}
