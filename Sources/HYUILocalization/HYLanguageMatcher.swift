import Foundation

/// 按设备偏好依次匹配。同一偏好优先完整标识，其次匹配书写系统，最后使用兼容的通用语言。
enum HYLanguageMatcher {
    static func key(_ identifier: String) -> String {
        identifier.replacingOccurrences(of: "_", with: "-").lowercased()
    }

    private struct Tag {
        let language: String
        let script: String?
        let region: String?

        init(_ identifier: String) {
            let locale = Locale(identifier: identifier)
            language = locale.languageCode?.lowercased() ?? ""
            region = locale.regionCode?.uppercased()
            if let explicit = locale.scriptCode {
                script = explicit.lowercased()
            } else if #available(iOS 16.0, macOS 13.0, *) {
                script = Locale.Language(identifier: identifier).script?.identifier.lowercased()
            } else if language == "zh" {
                // iOS 15 无 Locale.Language，仍须区分中文的常见地区变体。
                script = ["TW", "HK", "MO"].contains(region ?? "") ? "hant" : "hans"
            } else {
                script = nil
            }
        }
    }

    static func match(_ preferences: [String], in languages: [HYLanguage]) -> HYLanguage? {
        for preference in preferences {
            if let exact = languages.first(where: { key($0.identifier) == key(preference) }) {
                return exact
            }
            let preferred = Tag(preference)
            guard !preferred.language.isEmpty else { continue }
            var best: HYLanguage?
            var bestScore = -1
            for candidate in languages {
                let tag = Tag(candidate.identifier)
                guard preferred.language == tag.language else { continue }
                if let script = preferred.script, let other = tag.script, script != other { continue }
                // 同一书写系统下，优先同地区，其次无地区限制的资源。同分保留业务列表顺序。
                let score = tag.region == preferred.region ? 2 : (tag.region == nil ? 1 : 0)
                if score > bestScore {
                    bestScore = score
                    best = candidate
                }
            }
            if let best { return best }
        }
        return nil
    }
}
