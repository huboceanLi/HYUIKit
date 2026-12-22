import TransitionKit
import UIKit
import XCTest

/// 使用真实图层与节点，约束迁移后最容易丢失的底层行为。
@MainActor
final class TransitionKitTests: XCTestCase {
    func testImmediateFrameRemovesPreviousAnimationsAndCompletes() {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 20, height: 20))
        view.layer.add(CABasicAnimation(keyPath: "position"), forKey: "position")
        view.layer.add(CABasicAnimation(keyPath: "bounds"), forKey: "bounds")
        var results: [Bool] = []
        let target = CGRect(x: 40, y: 80, width: 60, height: 90)
        ComponentTransition.immediate.setFrame(view: view, frame: target) { results.append($0) }
        XCTAssertEqual(view.frame, target)
        XCTAssertNil(view.layer.animation(forKey: "position"))
        XCTAssertNil(view.layer.animation(forKey: "bounds"))
        XCTAssertEqual(results, [true])
    }

    func testCustomSpringRetainsAllPhysicalParameters() throws {
        let animation = CALayer().makeAnimation(
            from: 0, to: 1, keyPath: "opacity",
            timingFunction: "\(kCAMediaTimingFunctionCustomSpringPrefix)_2.0_320.0_21.0_0.7",
            duration: 0.8)
        let spring = try XCTUnwrap(animation as? CASpringAnimation)
        XCTAssertEqual(spring.mass, 2)
        XCTAssertEqual(spring.stiffness, 320)
        XCTAssertEqual(spring.damping, 21)
        XCTAssertEqual(spring.initialVelocity, 0.7, accuracy: 0.0001)
        // 动画通过 speed 压缩到请求时长；运行时的 settlingDuration 读取会受 speed 影响。
        XCTAssertEqual(
            spring.duration / Double(spring.speed), 0.8 * UIView.animationDurationFactor(),
            accuracy: 0.000001)
    }

    func testSystemCurveUsesOriginalRuntimeSpringSolver() {
        let spring = makeSpringAnimation("", duration: 0.5)
        for t: CGFloat in [0.0, 0.1, 0.35, 0.7, 1.0] {
            XCTAssertEqual(
                listViewAnimationCurveSystem(t), springAnimationValueAt(spring, t),
                accuracy: 0.00001)
        }
    }

    func testControlledProgressAndFinishRemovePausedAnimations() throws {
        let layer = CALayer()
        layer.position = CGPoint(x: 0, y: 20)
        let transition = ControlledTransition(duration: 1, curve: .linear, interactive: true)
        var results: [Bool] = []
        transition.animator.updatePosition(
            layer: layer, position: CGPoint(x: 100, y: 120), completion: { results.append($0) })
        transition.animator.setAnimationProgress(0.25)
        let key = try XCTUnwrap(layer.animationKeys()?.first)
        let animation = try XCTUnwrap(layer.animation(forKey: key) as? CABasicAnimation)
        XCTAssertEqual((animation.fromValue as? NSValue)?.cgPointValue, CGPoint(x: 25, y: 45))
        XCTAssertEqual(animation.speed, 0)
        XCTAssertEqual(layer.position, CGPoint(x: 100, y: 120))
        transition.animator.finishAnimation()
        XCTAssertTrue(layer.animationKeys()?.isEmpty ?? true)
        XCTAssertEqual(results, [true])
    }

    func testControlledReplacementCancelsPriorProperty() {
        let layer = CALayer()
        let transition = ControlledTransition(duration: 1, curve: .linear, interactive: true)
        var oldResults: [Bool] = []
        var newResults: [Bool] = []
        transition.animator.updateAlpha(
            layer: layer, alpha: 0.4, completion: { oldResults.append($0) })
        transition.animator.updateAlpha(
            layer: layer, alpha: 0.8, completion: { newResults.append($0) })
        XCTAssertEqual(oldResults, [false])
        transition.animator.finishAnimation()
        XCTAssertEqual(newResults, [true])
        XCTAssertTrue(layer.animationKeys()?.isEmpty ?? true)
    }

    func testRasterizationRemainsEnabledUntilAllAnimationsEnd() {
        let layer = CALayer()
        let first = layer.beginRasterizedAnimation()
        let second = layer.beginRasterizedAnimation()
        XCTAssertTrue(layer.shouldRasterize)
        first(true)
        first(false)
        XCTAssertTrue(layer.shouldRasterize)
        second(false)
        XCTAssertFalse(layer.shouldRasterize)
    }

    func testRealNodeAndCombinedTransitionImmediatePaths() {
        let node = ASDisplayNode()
        let target = CGRect(x: 24, y: 36, width: 80, height: 100)
        var results: [Bool] = []
        CombinedTransition(horizontal: .immediate, vertical: .immediate)
            .updateFrame(node: node, frame: target, completion: { results.append($0) })
        XCTAssertEqual(node.frame, target)
        XCTAssertEqual(results, [true])
        ContainedViewLayoutTransition.immediate.updateAlpha(node: node, alpha: 0.5)
        XCTAssertEqual(node.alpha, 0.5)
    }

    func testUserDataPropagationDoesNotMutateParentTransition() {
        struct Token { let value: Int }
        let parent = ComponentTransition.spring(duration: 0.3)
        let child = parent.withUserData(Token(value: 42)).withAnimationIfAnimated(
            .curve(duration: 0.8, curve: .linear))
        XCTAssertNil(parent.userData(Token.self))
        XCTAssertEqual(child.userData(Token.self)?.value, 42)
        XCTAssertTrue(
            ComponentTransition.immediate.withAnimationIfAnimated(
                .curve(duration: 1, curve: .spring)
            ).animation.isImmediate)
    }

    func testBounceKeyframesUseTheSameSpringAsLayout() {
        let curve = ComponentTransition.Animation.Curve.bounce(stiffness: 220, damping: 18)
        let layoutCurve = ContainedViewLayoutTransitionCurve.customSpring(
            mass: 5, stiffness: 220, damping: 18, initialVelocity: 0)
        for offset: CGFloat in [0, 0.25, 0.5, 0.75, 1] {
            XCTAssertEqual(
                curve.solve(at: offset), layoutCurve.solve(at: offset), accuracy: 0.00001)
        }
    }

    func testNativeCurveIsLimitedToTheCurrentSubmission() throws {
        let layer = CALayer()
        let spring = CASpringAnimation(keyPath: "opacity")
        spring.fromValue = 0
        spring.toValue = 1
        spring.duration = 1
        spring.stiffness = 90
        let bounce = ComponentTransition(
            animation: .curve(duration: 1, curve: .bounce(stiffness: 220, damping: 18)))
        let custom = ComponentTransition(
            animation: .curve(duration: 1, curve: .custom(0.1, 0.2, 0.8, 1)))

        bounce.animateView {
            layer.add(spring, forKey: "outer")
            custom.animateView {
                layer.add(spring, forKey: "inner")
            }
            layer.add(spring, forKey: "restored")
        }
        layer.add(spring, forKey: "outside")

        for key in ["outer", "restored"] {
            let animation = try XCTUnwrap(layer.animation(forKey: key) as? CASpringAnimation)
            XCTAssertEqual(animation.stiffness, 220)
            XCTAssertEqual(animation.damping, 18)
        }
        let inner = try XCTUnwrap(layer.animation(forKey: "inner") as? CABasicAnimation)
        XCTAssertFalse(inner is CASpringAnimation)
        XCTAssertNotNil(inner.timingFunction)
        let outside = try XCTUnwrap(layer.animation(forKey: "outside") as? CASpringAnimation)
        XCTAssertEqual(outside.stiffness, 90)
    }

    func testImmediateViewChangesCompleteOnce() {
        var events: [String] = []
        ComponentTransition.immediate.animateView {
            events.append("change")
        } completion: { finished in
            XCTAssertTrue(finished)
            events.append("done")
        }
        XCTAssertEqual(events, ["change", "done"])
    }
}
