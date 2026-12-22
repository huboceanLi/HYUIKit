import Foundation
import ObjectiveC
import UIKit

public class ComponentLayoutResult {
    var availableSize: CGSize?
    var size: CGSize?
}

public protocol _TypeErasedComponentContext: AnyObject {
    var erasedEnvironment: _Environment { get }
    var erasedState: ComponentState { get }

    var layoutResult: ComponentLayoutResult { get }
}

class AnyComponentContext<EnvironmentType>: _TypeErasedComponentContext {
    var erasedComponent: AnyComponent<EnvironmentType>
    let erasedState: ComponentState
    var environment = Environment<EnvironmentType>()
    var erasedEnvironment: _Environment { environment }
    let layoutResult = ComponentLayoutResult()

    init(component: AnyComponent<EnvironmentType>, state: ComponentState) {
        erasedComponent = component
        erasedState = state
    }
}

final class ComponentContext<ComponentType: Component>:
    AnyComponentContext<ComponentType.EnvironmentType>
{
    let state: ComponentType.State

    init(component: ComponentType) {
        let state = component.makeState()
        self.state = state
        super.init(component: AnyComponent(component), state: state)
    }
}

private var typeErasedComponentContextKey: UInt8 = 0

extension UIView {
    private var componentContext: _TypeErasedComponentContext? {
        objc_getAssociatedObject(self, &typeErasedComponentContextKey)
            as? _TypeErasedComponentContext
    }

    // 两个组件可能使用相同的 UIView，状态和布局缓存仍然只能归原组件类型所有。
    func canReuse<EnvironmentType>(for component: AnyComponent<EnvironmentType>) -> Bool {
        guard let context = componentContext as? AnyComponentContext<EnvironmentType> else {
            return false
        }
        return type(of: context.erasedComponent.wrapped) == type(of: component.wrapped)
    }

    func disconnectComponentState() {
        componentContext?.erasedState._updated = nil
    }

    func context<EnvironmentType>(component: AnyComponent<EnvironmentType>) -> AnyComponentContext<
        EnvironmentType
    > {
        component.resolveContext(self)
    }

    func context<ComponentType: Component>(component: ComponentType) -> ComponentContext<
        ComponentType
    > {
        if let current = componentContext as? ComponentContext<ComponentType> {
            return current
        }
        disconnectComponentState()
        let context = ComponentContext(component: component)
        objc_setAssociatedObject(
            self, &typeErasedComponentContextKey, context, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return context
    }
}

open class ComponentState {
    open var _updated: ((ComponentTransition, Bool) -> Void)?
    var isUpdated: Bool = false

    public init() {
    }

    public final func updated(transition: ComponentTransition = .immediate, isLocal: Bool = false) {
        self.isUpdated = true
        self._updated?(transition, isLocal)
    }
}

public final class EmptyComponentState: ComponentState {
}

public protocol _TypeErasedComponent {
    func _makeView() -> UIView
    func _makeContext() -> _TypeErasedComponentContext
    func _update(
        view: UIView, availableSize: CGSize, environment: Any, transition: ComponentTransition
    ) -> CGSize
    func _isEqual(to other: _TypeErasedComponent) -> Bool
}

public protocol ComponentTaggedView: UIView {
    func matches(tag: Any) -> Bool
}

public final class GenericComponentViewTag {
    public init() {
    }
}

public protocol Component: _TypeErasedComponent, Equatable {
    associatedtype EnvironmentType = Empty
    associatedtype View: UIView = UIView
    associatedtype State: ComponentState = EmptyComponentState

    func makeView() -> View
    func makeState() -> State
    func update(
        view: View, availableSize: CGSize, state: State, environment: Environment<EnvironmentType>,
        transition: ComponentTransition
    ) -> CGSize
}

extension Component {
    public func _makeView() -> UIView {
        return self.makeView()
    }

    public func _makeContext() -> _TypeErasedComponentContext {
        return ComponentContext(component: self)
    }

    public func _update(
        view: UIView, availableSize: CGSize, environment: Any, transition: ComponentTransition
    ) -> CGSize {
        guard let view = view as? Self.View,
            let environment = environment as? Environment<EnvironmentType>
        else { return .zero }

        return self.update(
            view: view, availableSize: availableSize, state: view.context(component: self).state,
            environment: environment, transition: transition)
    }

    public func _isEqual(to other: _TypeErasedComponent) -> Bool {
        if let other = other as? Self {
            return self == other
        } else {
            return false
        }
    }
}

extension Component where Self.View == UIView {
    public func makeView() -> UIView {
        return UIView()
    }
}

extension Component where Self.State == EmptyComponentState {
    public func makeState() -> State {
        return EmptyComponentState()
    }
}

/// 旧版手势名称。与 Gesture 共用识别器及回调更新逻辑。
public typealias ComponentGesture = Gesture

public class AnyComponent<EnvironmentType>: _TypeErasedComponent, Equatable {
    public let wrapped: _TypeErasedComponent
    fileprivate let resolveContext: (UIView) -> AnyComponentContext<EnvironmentType>

    public init<ComponentType: Component>(_ component: ComponentType)
    where ComponentType.EnvironmentType == EnvironmentType {
        self.wrapped = component
        resolveContext = { $0.context(component: component) }
    }

    public static func == (lhs: AnyComponent<EnvironmentType>, rhs: AnyComponent<EnvironmentType>)
        -> Bool
    {
        return lhs.wrapped._isEqual(to: rhs.wrapped)
    }

    public func _makeView() -> UIView {
        return self.wrapped._makeView()
    }

    public func _makeContext() -> _TypeErasedComponentContext {
        return self.wrapped._makeContext()
    }

    public func _update(
        view: UIView, availableSize: CGSize, environment: Any, transition: ComponentTransition
    ) -> CGSize {
        return self.wrapped._update(
            view: view, availableSize: availableSize,
            environment: environment, transition: transition)
    }

    public func _isEqual(to other: _TypeErasedComponent) -> Bool {
        return self.wrapped._isEqual(to: other)
    }
}

public final class AnyComponentWithIdentity<Environment>: Equatable {
    public let id: AnyHashable
    public let component: AnyComponent<Environment>

    public init<IdType: Hashable>(id: IdType, component: AnyComponent<Environment>) {
        self.id = AnyHashable(id)
        self.component = component
    }

    public static func == (
        lhs: AnyComponentWithIdentity<Environment>, rhs: AnyComponentWithIdentity<Environment>
    ) -> Bool {
        if lhs.id != rhs.id {
            return false
        }
        if lhs.component != rhs.component {
            return false
        }
        return true
    }
}
