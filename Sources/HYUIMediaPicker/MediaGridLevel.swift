// Adapted 2026-12-22 for the HYUIKit collection grid from Telegram-iOS (GPL-2.0-or-later).
// See Licenses/NOTICE.md for the upstream path and revision.
import Foundation
import CoreGraphics

enum MediaGridLevel: Int, CaseIterable, Comparable {
    case one = 1
    case three = 3
    case five = 5
    case fifteen = 15
    case thirtyOne = 31

    var columns: Int {
        return self.rawValue
    }

    var isInteractive: Bool {
        switch self {
        case .one, .three, .five:
            return true
        case .fifteen, .thirtyOne:
            return false
        }
    }

    func step(zoomIn: Bool) -> Self {
        let levels = Self.allCases
        guard let index = levels.firstIndex(of: self) else { return self }
        return levels[max(0, min(levels.count - 1, index + (zoomIn ? -1 : 1)))]
    }

    static func < (lhs: MediaGridLevel, rhs: MediaGridLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
