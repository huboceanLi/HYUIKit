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

extension TransitionKitTests {
    private final class TapContent: CombinedComponent {
        typealias EnvironmentType = Empty
        let gesture: ComponentGesture

        init(gesture: ComponentGesture) {
            self.gesture = gesture
        }

        static func == (lhs: TapContent, rhs: TapContent) -> Bool { lhs === rhs }

        static var body: Body {
            let child = makeChild(Rectangle.self)
            return { context in
                let item = child.update(
                    component: Rectangle(color: .red), availableSize: context.availableSize,
                    transition: context.transition)
                context.add(item.gesture(context.component.gesture))
                return item.size
            }
        }
    }

    private struct StatefulContent: Component {
        typealias State = ComponentState
        let state: ComponentState
        func makeState() -> ComponentState { state }
        static func == (lhs: Self, rhs: Self) -> Bool { lhs.state === rhs.state }

        func update(
            view: UIView, availableSize: CGSize, state: ComponentState,
            environment: Environment<Empty>, transition: ComponentTransition
        ) -> CGSize {
            availableSize
        }
    }

    @discardableResult
    private func render<C: Component>(_ component: C, in host: ComponentHostView<Empty>) -> UIView?
    where C.EnvironmentType == Empty {
        _ = host.update(
            transition: .immediate, component: AnyComponent(component), environment: {},
            containerSize: CGSize(width: 100, height: 60))
        return host.componentView
    }

    func testLegacyTapReusesRecognizerAndUpdatesAction() throws {
        let host = ComponentHostView<Empty>()
        var calls: [Int] = []
        let initial = ComponentGesture.tap(action: { calls.append(1) })
        let root = try XCTUnwrap(render(TapContent(gesture: initial), in: host))
        let child = try XCTUnwrap(root.subviews.first)
        let tap = try XCTUnwrap(child.gestureRecognizers?.first as? UITapGestureRecognizer)
        render(TapContent(gesture: Gesture.tap { calls.append(2) }), in: host)
        XCTAssertEqual(child.gestureRecognizers?.count, 1)
        XCTAssertTrue(child.gestureRecognizers?.first === tap)
        // 直接调用识别器已注册的 target，避免单元测试依赖合成触摸事件。
        let selector = NSSelectorFromString("onAction")
        XCTAssertTrue(tap.responds(to: selector))
        if tap.responds(to: selector) { _ = tap.perform(selector) }
        XCTAssertEqual(calls, [2])
    }

    func testParabolicBounceUsesParametersAndLandsExactly() throws {
        let start = CGPoint(x: 5, y: 25)
        let end = CGPoint(x: 205, y: 25)
        func trajectory(damping: CGFloat) throws -> [CGPoint] {
            let layer = CALayer()
            let curve = ComponentTransition.Animation.Curve.bounce(stiffness: 220, damping: damping)
            let transition = ComponentTransition(animation: .curve(duration: 0.6, curve: curve))
            transition.animatePositionParabollic(layer: layer, from: start, to: end, additive: true)
            let animation = try XCTUnwrap(
                layer.animation(forKey: "position") as? CAKeyframeAnimation)
            XCTAssertTrue(animation.isAdditive)
            let points = try XCTUnwrap(animation.values as? [NSValue]).map { $0.cgPointValue }
            XCTAssertEqual(points.first, start)
            XCTAssertEqual(points.last, end)
            XCTAssertTrue(points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            XCTAssertTrue(points.contains { $0.y < start.y })
            return points
        }
        let soft = try trajectory(damping: 18)
        let firm = try trajectory(damping: 45)
        XCTAssertNotEqual(soft, firm)
    }

    func testSameViewClassDifferentComponentRejectsLateStateUpdates() throws {
        let host = ComponentHostView<Empty>()
        let state = ComponentState()
        let old = try XCTUnwrap(render(StatefulContent(state: state), in: host))
        let late = try XCTUnwrap(state._updated)
        let new = try XCTUnwrap(render(ZStack<Empty>([]), in: host))
        XCTAssertFalse(new === old)
        XCTAssertNil(old.superview)
        XCTAssertNil(state._updated)
        state.updated()
        late(.immediate, false)
        XCTAssertTrue(host.componentView === new)
        XCTAssertEqual(host.subviews.count, 1)
    }

    func testDetachedHostReplacesMountedViewAtSameIndex() throws {
        let host = ComponentView<Empty>()
        let container = UIView()
        let size = CGSize(width: 70, height: 40)
        _ = host.update(
            transition: .immediate, component: AnyComponent(Rectangle(color: .red)),
            environment: {}, containerSize: size)
        let old = try XCTUnwrap(host.view)
        old.frame = CGRect(origin: CGPoint(x: 4, y: 7), size: size)
        container.addSubview(old)
        container.addSubview(UIView())
        _ = host.update(
            transition: .immediate, component: AnyComponent(Image(image: nil)),
            environment: {}, containerSize: size)
        let new = try XCTUnwrap(host.view as? Image.View)
        XCTAssertNil(old.superview)
        XCTAssertTrue(container.subviews.first === new)
        XCTAssertEqual(new.frame, old.frame)
    }

    func testDirectAndKeyedChildrenReplaceOnlyIncompatibleViews() throws {
        let host = ComponentHostView<Empty>()
        let red = AnyComponent(Rectangle(color: .red))
        let image = AnyComponent(Image(image: nil))
        let direct = try XCTUnwrap(
            render(TransformContents(content: red, translation: .zero), in: host))
        let previous = try XCTUnwrap(direct.subviews.first)
        render(TransformContents(content: image, translation: .zero), in: host)
        XCTAssertNil(previous.superview)
        XCTAssertTrue(direct.subviews.first is Image.View)

        let first = AnyComponentWithIdentity(id: 1, component: red)
        let second = AnyComponentWithIdentity(id: 2, component: red)
        let stack = try XCTUnwrap(render(ZStack([first, second]), in: host))
        let retained = try XCTUnwrap(stack.subviews.first)
        let replaced = try XCTUnwrap(stack.subviews.last)
        render(ZStack([AnyComponentWithIdentity(id: 2, component: image), first]), in: host)
        XCTAssertEqual(stack.subviews.count, 2)
        XCTAssertTrue(stack.subviews.first is Image.View)
        XCTAssertTrue(stack.subviews.last === retained)
        XCTAssertNil(replaced.superview)
    }

    func testButtonInStackRebindsActionsAndKeepsContent() throws {
        let host = ComponentHostView<Empty>()
        var events: [Int] = []
        func bind(_ value: Int) {
            let button = Button(content: AnyComponent(Rectangle(color: .blue))) {
                events.append(value)
            }
            render(
                ZStack([AnyComponentWithIdentity(id: 1, component: AnyComponent(button))]), in: host
            )
        }
        bind(1)
        let button = try XCTUnwrap(host.componentView?.subviews.first as? Button.View)
        let content = try XCTUnwrap(button.content)
        bind(1)
        bind(2)
        XCTAssertTrue(host.componentView?.subviews.first === button)
        XCTAssertTrue(button.content === content)
        button.sendActions(for: .touchUpInside)
        XCTAssertEqual(events, [2])
    }

    func testButtonHitInsetsTreatAllFourEdgesIndependently() throws {
        let host = ComponentHostView<Empty>()
        let button = Button(content: AnyComponent(Rectangle(color: .black)), action: {})
        let insets = UIEdgeInsets(top: 5, left: -10, bottom: -12, right: 8)
        let view = try XCTUnwrap(render(button.withHitTestEdgeInsets(insets), in: host))
        XCTAssertTrue(view.point(inside: CGPoint(x: -9, y: 20), with: nil))
        XCTAssertFalse(view.point(inside: CGPoint(x: 93, y: 20), with: nil))
        XCTAssertFalse(view.point(inside: CGPoint(x: 50, y: 4), with: nil))
        XCTAssertTrue(view.point(inside: CGPoint(x: 50, y: 71), with: nil))
        render(button.withHitTestEdgeInsets(nil), in: host)
        XCTAssertFalse(view.point(inside: CGPoint(x: -9, y: 20), with: nil))
    }

    func testRectangleUpdatesTagWithoutReplacingView() throws {
        let host = ComponentHostView<Empty>()
        let first = NSObject()
        let second = NSObject()
        let view = try XCTUnwrap(render(Rectangle(color: .blue, tag: first), in: host))
        XCTAssertTrue(host.findTaggedView(tag: first) === view)
        render(Rectangle(color: .blue, tag: second), in: host)
        XCTAssertNil(host.findTaggedView(tag: first))
        XCTAssertTrue(host.findTaggedView(tag: second) === view)
    }

    func testStandaloneRectangleCenter() {
        XCTAssertEqual(CGRect(x: 5, y: 9, width: 10, height: 12).center, CGPoint(x: 10, y: 15))
    }
}
