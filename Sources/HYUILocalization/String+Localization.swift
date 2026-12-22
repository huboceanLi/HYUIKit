import Foundation

extension String {
    /// 使用共享管理器按当前语言查词，未配置或缺词时返回原 key。
    public var localized: String { HYLanguageManager.shared.localized(self) }

    /// 两种语言资源均缺词时显示调用方提供的默认文案。
    public func localized(defaultValue: String) -> String {
        HYLanguageManager.shared.localized(self, defaultValue: defaultValue)
    }

    /// 按位置插入参数，例如 "%2 共 %1 条"。各语言可自由调整顺序或重复同一参数。
    public func localized(_ arguments: CustomStringConvertible...) -> String {
        HYLocalizationFormat.render(localized, arguments: arguments)
    }
}

enum HYLocalizationFormat {
    /// 支持 %1、%1$@、顺序 %@ 和字面量 %% 。逐次拼接原模板，避免再次解释参数中的占位符。
    private static let pattern = try? NSRegularExpression(pattern: #"%%|%@|%([1-9][0-9]*)(?:\$@)?"#)

    static func render(_ text: String, arguments: [CustomStringConvertible]) -> String {
        guard let pattern else { return text }
        let source = text as NSString
        var output = ""
        var start = 0
        var sequentialIndex = 0
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let token = source.substring(with: match.range)
            output += source.substring(with: NSRange(location: start, length: match.range.location - start))
            if token == "%%" {
                output += "%"
            } else {
                let index: Int
                if token == "%@" {
                    index = sequentialIndex
                    sequentialIndex += 1
                } else {
                    index = (Int(source.substring(with: match.range(at: 1))) ?? 0) - 1
                }
                output += arguments.indices.contains(index) ? arguments[index].description : token
            }
            start = NSMaxRange(match.range)
        }
        return output + source.substring(from: start)
    }
}
