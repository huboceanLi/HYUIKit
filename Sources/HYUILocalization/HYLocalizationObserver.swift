import Foundation

extension Notification.Name {
    /// 语言模式、生效语言或文案资源变化。object 为发起变更的 HYLanguageManager。
    public static let languageDidChange = Notification.Name("HYUILocalization.languageDidChange")
}

/// 语言订阅令牌。页面持有令牌时，回调中应弱引用页面，避免循环引用。
public final class HYLocalizationObserver {
    private let token: NSObjectProtocol

    internal init(manager: HYLanguageManager, handler: @escaping (HYLanguage) -> Void) {
        token = NotificationCenter.default.addObserver(
            forName: .languageDidChange, object: manager, queue: .main
        ) { [weak manager] _ in
            if let language = manager?.currentLanguage { handler(language) }
        }
    }

    /// 允许提前取消，多次移除同一个通知令牌不会影响其他订阅。
    public func cancel() {
        NotificationCenter.default.removeObserver(token)
    }

    deinit { cancel() }
}
