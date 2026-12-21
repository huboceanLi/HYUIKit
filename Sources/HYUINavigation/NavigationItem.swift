import UIKit
import HYUIDesign
import HYUIPresentation

public extension HYNavigation {
    /// 内置的导航操作图标。返回箭头随界面书写方向镜像。
    enum Icon: String {
        case back = "Back", close = "Close", done = "Done"

        @MainActor func image(scale: CGFloat) -> UIImage? {
            for host in [Bundle(for: NavigationAction.self), Bundle.main] {
                guard let url = host.url(forResource: "HYUINavigationResources", withExtension: "bundle"),
                      let bundle = Bundle(url: url) else { continue }
                for factor in (scale >= 3 ? [3, 2] : [2, 3]) {
                    guard let path = bundle.path(forResource: "HYNavigation\(rawValue)@\(factor)x", ofType: "png"),
                          let image = UIImage(contentsOfFile: path) else { continue }
                    return self == .back ? image.imageFlippedForRightToLeftLayoutDirection() : image
                }
            }
            switch self {
            case .back: return UIImage(systemName: "chevron.backward")
            case .close: return UIImage(systemName: "xmark")
            case .done: return UIImage(systemName: "checkmark")
            }
        }
    }

    /// 同一页面两侧共用一组唯一标识。重复配置相同标识会复用按钮并更新回调。
    struct Item {
        enum Content {
            case title, symbol(String), image(UIImage), icon(Icon)
        }
        let id: String
        let content: Content
        let label: String
        let handler: ((HYPresentationSource) -> Void)?
        let menu: UIMenu?
        /// 强调主操作，使用页面主题色。
        public var prominent = false
        /// 默认同一个操作在 0.5 秒内只响应一次。连续切换类操作可设为 true。
        public var allowsRapidTaps = false

        private init(_ id: String, content: Content, label: String, menu: UIMenu? = nil,
                     handler: ((HYPresentationSource) -> Void)? = nil) {
            self.id = id
            self.content = content
            self.label = label
            self.menu = menu
            self.handler = handler
        }

        /// 系统图标操作。label 用于读屏，回调提供可重新定位的转场来源。
        public init(_ id: String, symbol: String, label: String,
                    handler: @escaping (HYPresentationSource) -> Void) {
            self.init(id, content: .symbol(symbol), label: label, handler: handler)
        }

        /// 原生文字操作，字号、间距与可用空间由系统导航栏管理。
        public init(_ id: String, title: String, handler: @escaping (HYPresentationSource) -> Void) {
            self.init(id, content: .title, label: title, handler: handler)
        }

        /// 自定义图标。模板图片跟随主题，原色图片可传入 alwaysOriginal。
        public init(_ id: String, image: UIImage, label: String,
                    handler: @escaping (HYPresentationSource) -> Void) {
            self.init(id, content: .image(image), label: label, handler: handler)
        }

        /// 内置图标操作。完成默认使用强调色，点击行为由页面决定。
        public init(_ id: String, icon: Icon, label: String,
                    handler: @escaping (HYPresentationSource) -> Void) {
            self.init(id, content: .icon(icon), label: label, handler: handler)
            prominent = icon == .done
        }

        /// 轻点直接打开系统菜单，选项自行处理回调。
        public init(_ id: String, symbol: String, label: String, menu: UIMenu) {
            self.init(id, content: .symbol(symbol), label: label, menu: menu)
        }
    }
}
