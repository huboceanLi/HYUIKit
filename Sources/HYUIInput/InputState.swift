import Foundation

/// 表单输入快照。组词期间保留上一次确认的文本和计数。
public struct HYInputState: Equatable {
    public let text: String
    public let composingText: String?
    public let isEditing: Bool
    public let maximumLength: Int?

    public var isComposing: Bool { composingText != nil }
    public var displayedText: String { composingText ?? text }

    /// 按 Swift Character 计数，负数表示超限。没有设置上限时为 nil。
    public var remainingCount: Int? { maximumLength.map { $0 - text.count } }
    public var isWithinLimit: Bool { (remainingCount ?? 0) >= 0 }

    /// 短字段仅提示超限，长字段从剩余 20 个字符开始提示。
    public var counterText: String? {
        guard let remaining = remainingCount,
              remaining < 0 || ((maximumLength ?? 0) > 50 && remaining <= 20) else { return nil }
        return String(remaining)
    }

    init(text: String = "", composingText: String? = nil, isEditing: Bool = false, maximumLength: Int?) {
        self.text = text
        self.composingText = composingText
        self.isEditing = isEditing
        self.maximumLength = maximumLength.map { max(0, $0) }
    }

    func updating(_ value: String, composing: Bool, editing: Bool) -> Self {
        Self(text: composing ? text : value, composingText: composing ? value : nil,
             isEditing: editing, maximumLength: maximumLength)
    }
}

/// 编辑和粘贴共用单行规则。回填时只处理换行，保留空格和历史数据。
enum SingleLineText {
    static func normalize(_ text: String, allowed: CharacterSet? = nil) -> String {
        let value = text.contains(where: { $0.isNewline })
            ? String(text.map { $0.isNewline ? Character(" ") : $0 }) : text
        guard let allowed else { return value }
        return String(String.UnicodeScalarView(value.unicodeScalars.filter { allowed.contains($0) }))
    }
}
