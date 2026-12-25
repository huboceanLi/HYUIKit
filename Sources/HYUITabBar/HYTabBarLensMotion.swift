import UIKit

/// 镜片的中心、抬起高度和形变分别积分。重新按下时沿用当前状态，避免快速反向拖动产生跳变。
struct HYTabBarLensMotion {
    private(set) var target = CGRect.zero
    private(set) var centerX: CGFloat = 0
    private(set) var lift: CGFloat = 0
    private(set) var stretch: CGFloat = 0
    private(set) var tracking = false
    private var velocity: CGFloat = 0
    private var liftVelocity: CGFloat = 0
    private var stretchVelocity: CGFloat = 0
    private var direction: CGFloat = 1
    private var liftUntil: CFTimeInterval = 0
    private var pressed = false
    private var lastTouch: CFTimeInterval = 0
    private var lastUpdate: CFTimeInterval = 0

    /// 选中背景静止时内收 4 点，按住时每侧比静止状态多出 8 点。
    var frame: CGRect {
        let width = target.width * (1 + stretch) + 16 * lift
        let height = target.height * (1 - stretch * 0.7) + 16 * lift
        // 拉伸主要留在运动方向的后方，让前缘保持跟手。
        let drift = -direction * stretch * target.width * 0.5
        return CGRect(x: centerX + drift - width / 2, y: target.midY - height / 2,
                      width: width, height: height)
    }

    mutating func reset(to rect: CGRect) {
        self = Self()
        target = rect
        centerX = rect.midX
    }

    mutating func press(_ rect: CGRect, at time: CFTimeInterval) {
        target = rect
        tracking = false
        pressed = true
        liftUntil = time + 0.22
        lastUpdate = time
        lastTouch = time
    }

    /// 跟手阶段只对速度做平滑。用速率的变化驱动伸缩，松手时继承最近的有效速度。
    mutating func drag(to x: CGFloat, at time: CFTimeInterval) {
        let elapsed = CGFloat(max(1.0 / 120, time - lastTouch))
        let previous = tracking ? velocity : 0
        let measured = (x - (tracking ? centerX : target.midX)) / elapsed
        velocity = max(-3000, min(3000, previous * 0.55 + measured * 0.45))
        if abs(velocity) > 5 { direction = velocity > 0 ? 1 : -1 }
        stretchVelocity += (abs(velocity) - abs(previous)) * 0.005
        stretchVelocity = min(6, max(-6, stretchVelocity))
        centerX = x
        tracking = true
        lastTouch = time
    }

    mutating func settle(on rect: CGRect, at time: CFTimeInterval, cancelled: Bool) {
        target = rect
        if tracking && time - lastTouch > 0.05 { velocity = 0 }
        if cancelled { velocity = 0; liftUntil = 0 }
        tracking = false
        pressed = false
        lastUpdate = time
    }

    func isRaised(at time: CFTimeInterval) -> Bool { pressed || time < liftUntil }

    /// 用小步长兼容不同刷新率。中心约半秒吸附，尺寸约四分之一秒回落。
    @discardableResult
    mutating func advance(to time: CFTimeInterval) -> Bool {
        let raised = isRaised(at: time)
        var remaining = CGFloat(max(0, min(0.1, time - lastUpdate)))
        lastUpdate = time
        while remaining > 0 {
            let dt = min(remaining, 1 / CGFloat(240))
            if !tracking {
                velocity += ((target.midX - centerX) * 280 - velocity * 27) * dt
                centerX += velocity * dt
            } else if time - lastTouch > 0.05 {
                velocity = 0
            }
            let desired: CGFloat = raised ? 1 : 0
            liftVelocity += ((desired - lift) * 625 - liftVelocity * 50) * dt
            lift += liftVelocity * dt
            stretchVelocity -= (stretch * 205 + stretchVelocity * 20) * dt
            stretch = min(0.15, max(-0.11, stretch + stretchVelocity * dt))
            remaining -= dt
        }
        if !raised, abs(centerX - target.midX) < 0.1, abs(velocity) < 1,
           lift < 0.001, abs(stretch) < 0.001, abs(stretchVelocity) < 0.01 {
            reset(to: target)
            return false
        }
        return true
    }
}
