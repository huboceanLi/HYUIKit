import CryptoKit
import Foundation

/// 截取字符串时使用的偏移单位。两种模式都保留完整的 Swift Character。
public enum HYStringUnit {
    /// 与 NSString.length 和 UIKit 文本选区一致。一个基本表情通常占两个 UTF-16 单元。
    case utf16
    /// 每个 ASCII 单元计 1，其他 UTF-16 单元计 2。例如「A中😊」的加权长度为 7。
    case weighted
}

/// 截取边界落在一个字符内部时的处理方式。恰好位于字符边界时不做调整。
public enum HYStringRounding {
    /// 仅保留完全落在指定范围内的字符。
    case inward
    /// 保留与指定范围有交集的完整字符。
    case outward
}

// MARK: - 字符与截取

extension String {
    /// 按完整字符拆分。连续空格各占一项，组合表情占一项，空字符串返回空数组。
    public var hyCharacters: [String] {
        map { String($0) }
    }

    /// 按完整字符拆分，跳过空格、制表符、换行等空白字符。
    public var hyNonWhitespaceCharacters: [String] {
        compactMap { $0.isWhitespace ? nil : String($0) }
    }

    /// 按 UTF-16 单元计算加权长度，用于与限制中英文混排长度的输入规则配合。
    public var hyWeightedLength: Int {
        Self.hyWeight(of: utf16)
    }

    /// 从指定偏移截取到末尾。默认保留起点所在的整个字符，例如「😊😞」从 1 开始仍得到「😊😞」。
    /// - Parameters:
    ///   - offset: 起点偏移，允许等于总长度。
    ///   - rounding: 传入 `.inward` 可跳过起点处不完整的字符。
    ///   - unit: 偏移的计量方式，默认与 UIKit 选区一致。
    /// - Returns: 起点等于总长度时返回空字符串，越界返回 nil。
    public func hySubstring(
        from offset: Int, rounding: HYStringRounding = .outward,
        unit: HYStringUnit = .utf16
    ) -> String? {
        guard let start = hyBoundary(at: offset, unit: unit, roundUp: rounding == .inward) else { return nil }
        return String(self[start...])
    }

    /// 截取到指定偏移之前。默认舍弃末尾不完整的字符，例如「😊😞」截到 1 得到空字符串。
    /// - Parameters:
    ///   - offset: 不包含在结果中的结束偏移。
    ///   - rounding: 传入 `.outward` 可保留结束位置跨越的完整字符。
    ///   - unit: 使用 `.weighted` 时，偏移与 `hyWeightedLength` 使用相同单位。
    /// - Returns: 偏移为 0 时返回空字符串，越界返回 nil。
    public func hySubstring(
        to offset: Int, rounding: HYStringRounding = .inward,
        unit: HYStringUnit = .utf16
    ) -> String? {
        guard let end = hyBoundary(at: offset, unit: unit, roundUp: rounding == .outward) else { return nil }
        return String(self[..<end])
    }

    /// 按左闭右开的范围截取，两个端点都不会拆开组合字符。
    /// - Parameters:
    ///   - range: 起点和长度均以 `unit` 计量。来自 UIKit 的 NSRange 使用默认单位。
    ///   - rounding: 默认向内收缩，传入 `.outward` 时两端向外扩展。
    ///   - unit: UTF-16 偏移或加权偏移。
    /// - Returns: 空范围或向内收缩后没有完整字符时返回空字符串。非法范围和越界返回 nil。
    public func hySubstring(
        in range: NSRange, rounding: HYStringRounding = .inward,
        unit: HYStringUnit = .utf16
    ) -> String? {
        guard range.location != NSNotFound, range.location >= 0, range.length >= 0,
            range.length <= Int.max - range.location,
            let start = hyBoundary(at: range.location, unit: unit, roundUp: rounding == .inward),
            let end = hyBoundary(at: range.location + range.length, unit: unit, roundUp: rounding == .outward)
        else { return nil }
        guard range.length > 0, start < end else { return "" }
        return String(self[start..<end])
    }

    /// 删除指定 UTF-16 偏移所在的完整字符。偏移位于组合表情内部时会移除整个表情，越界返回 nil。
    public func hyRemovingCharacter(at offset: Int) -> String? {
        guard let index = hyBoundary(at: offset, unit: .utf16, roundUp: false), index < endIndex else { return nil }
        var result = self
        result.remove(at: index)
        return result
    }

    /// 删除最后一个完整字符。原字符串为空时仍返回空字符串。
    public var hyRemovingLastCharacter: String {
        String(dropLast())
    }

    private static func hyWeight<Units: Sequence>(of units: Units) -> Int where Units.Element == UInt16 {
        units.reduce(0) { $0 + ($1 < 128 ? 1 : 2) }
    }

    // 从字符边界开始累加长度，避免在代理对、组合音标或零宽连接符内部切开文本。
    private func hyBoundary(at offset: Int, unit: HYStringUnit, roundUp: Bool) -> Index? {
        guard offset >= 0 else { return nil }
        var remaining = offset
        var start = startIndex
        while remaining > 0 {
            guard start < endIndex else { return nil }
            let end = index(after: start)
            let units = self[start..<end].utf16
            let width = unit == .utf16 ? units.count : Self.hyWeight(of: units)
            if remaining < width { return roundUp ? end : start }
            remaining -= width
            start = end
        }
        return start
    }
}

// MARK: - 清理与编码

extension String {
    /// 去掉首尾的空白、换行和空字符 U+0000，保留中间的内容。
    public var hyTrimmed: String {
        trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
    }

    /// 去掉全文的空白字符，包括制表符和换行。
    public var hyRemovingWhitespace: String {
        filter { !$0.isWhitespace }
    }

    /// 将每个 CR 和 LF 分别替换为一个空格，CRLF 对应两个空格。
    public var hyReplacingLineBreaksWithSpaces: String {
        hyReplacing(pattern: #"[\r\n]"#, with: " ")
    }

    /// 仅将首个完整字符转为大写，保留后续大小写。空字符串保持为空。
    public var hyCapitalizingFirst: String {
        guard let first else { return self }
        return first.uppercased() + String(dropFirst())
    }

    /// 移除 U+0300 至 U+036F 的组合附加符号。不会分解预组合字母，也不会过滤其他区段的标记。
    public var hyRemovingCombiningMarks: String {
        var scalars = unicodeScalars
        scalars.removeAll { (0x0300...0x036F).contains($0.value) }
        return String(scalars)
    }

    /// 将单个查询参数值做百分号编码，额外转义 #、&、=。传入原始值，编码失败返回 nil。
    public var hyEncodedQueryValue: String? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "#&=")
        return addingPercentEncoding(withAllowedCharacters: allowed)
    }

    /// 以完整 UTF-8 数据生成 32 位小写十六进制 MD5，仅用于兼容已有摘要格式。
    public var hyMD5: String {
        Insecure.MD5.hash(data: Data(utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - 正则表达式

extension String {
    /// 忽略大小写查找第一次匹配。分组 0 返回整个匹配，1 起表示捕获组。
    /// 空表达式、无效表达式、无匹配、分组越界或分组未参与匹配时返回 nil。
    public func hyFirstMatch(pattern: String, group: Int = 0) -> String? {
        guard group >= 0, let match = hyFirstResult(pattern), group < match.numberOfRanges else { return nil }
        return hyCapture(match.range(at: group))
    }

    /// 忽略大小写查找第一次匹配中的命名组，例如 `(?<number>[0-9]+)`。
    /// 表达式无效、没有匹配、名称不存在或分组未参与匹配时返回 nil。
    public func hyFirstMatch(pattern: String, groupNamed name: String) -> String? {
        guard !name.isEmpty, let match = hyFirstResult(pattern) else { return nil }
        return hyCapture(match.range(withName: name))
    }

    /// 忽略大小写替换全部匹配，替换模板支持 $0、$1 等引用。空表达式、无效表达式或无匹配时返回原文。
    public func hyReplacing(pattern: String, with template: String) -> String {
        guard !pattern.isEmpty,
            let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        else { return self }
        return regex.stringByReplacingMatches(in: self, range: NSRange(startIndex..., in: self), withTemplate: template)
    }

    private func hyFirstResult(_ pattern: String) -> NSTextCheckingResult? {
        guard !pattern.isEmpty,
            let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        else { return nil }
        return regex.firstMatch(in: self, range: NSRange(startIndex..., in: self))
    }

    private func hyCapture(_ range: NSRange) -> String? {
        guard range.location != NSNotFound else { return nil }
        return (self as NSString).substring(with: range)
    }
}

// MARK: - 拼接与格式化

extension String {
    /// 返回大写十六进制文本，不带 0x 前缀，负数保留负号。
    public static func hyHex(_ value: Int) -> String {
        String(value, radix: 16, uppercase: true)
    }

    /// 按参数顺序拼接各值的文本表示，不插入分隔符。没有参数时返回空字符串。
    public static func hyConcat(_ values: Any...) -> String {
        values.map { String(describing: $0) }.joined()
    }

    /// 将非负秒数向下取整后按「分:秒」格式显示，分钟超过 59 时继续累加。
    /// 例如 100.9 秒得到 01:40。负数、非有限值或无法表示为 Int 的秒数返回 nil。
    public static func hyMinutesAndSeconds(_ seconds: TimeInterval) -> String? {
        guard seconds >= 0, let total = Int(exactly: seconds.rounded(.down)) else { return nil }
        return String(format: "%02lld:%02lld", Int64(total / 60), Int64(total % 60))
    }

    /// 将整数转为十进制文本，不使用千位分隔符。
    public static func hyInteger(_ value: Int) -> String {
        String(value)
    }

    /// 将 CGFloat 格式化为定点小数，默认保留两位并补零。小数位限制在 0 至 100 之间。
    public static func hyDecimal(_ value: CGFloat, decimalPlaces: Int = 2) -> String {
        let precision = Swift.max(0, Swift.min(100, decimalPlaces))
        return String(format: "%.*f", Int32(precision), Double(value))
    }
}
