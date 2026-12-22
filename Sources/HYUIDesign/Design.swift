import Foundation
import CoreGraphics

/// 设计包只传递数据。运行时配置由 HYDesignContext 管理，不同窗口可持有不同快照。
public struct HYDesign: Codable, Equatable {
    /// 主题偏好。宿主将其应用到对应窗口或控制器，`system` 跟随系统。
    public enum Scheme: String, Codable { case system, light, dark }

    /// 操作按钮排列偏好。横排放不下或使用辅助功能大字号时，卡片仍会转为纵排。
    public enum Layout: String, Codable { case automatic, horizontal, vertical }

    /// 卡片材质偏好。玻璃需要系统支持，开启降低透明度时优先保证可读性。
    public enum Material: String, Codable { case automatic, solid, blur, glass }

    /// 同一设计色的浅色和深色取值，支持 `#RRGGBB` 和 `#AARRGGBB`。
    public struct Pair: Codable, Equatable {
        /// 浅色外观对应的色值。
        public let light: String

        /// 深色外观对应的色值。
        public let dark: String
    }

    /// 颜色查询表。组件使用语义角色，项目可以保留 Figma 原始键名。
    public struct Palette: Codable, Equatable {
        /// 按设计键索引的明暗色对。
        public let colors: [String: Pair]

        /// 从语义角色到设计键的映射，例如 `primary` 对应 `Brand_1`。
        public let semantic: [String: String]

        /// 先查语义映射，未映射时用传入的原始键查色。找不到时返回 `nil`。
        public subscript(_ role: String) -> Pair? { colors[semantic[role] ?? role] }
    }

    /// 当前快照的界面外观和弹层材质。
    public struct Theme: Codable, Equatable {
        /// 窗口或页面使用的明暗偏好。
        public internal(set) var mode: Scheme

        /// 按钮、居中弹窗与贴底面板共用的材质偏好。
        public let material: Material
    }

    /// 字体族、字重映射和动态字号开关。宿主负责注册自定义字体文件。
    public struct Fonts: Codable, Equatable {
        /// 没有显式指定字体族时使用的名称，`system` 表示系统字体。
        public let defaultFamily: String

        /// 字体族 → 字重键 → 可传给 `UIFont(name:size:)` 的字体名称。
        public let families: [String: [String: String]]

        /// 是否按系统文字大小缩放。显式固定字号的规格不参与缩放。
        public let dynamicType: Bool

        /// 应用内倍率，在系统动态字体之前应用。旧版快照缺省为 1。
        var scale: CGFloat?
        public var appScale: CGFloat { scale ?? 1 }
    }

    /// 公共布局尺寸，单位为点。组件专用尺寸在 `components` 中配置。
    public struct Metrics: Codable, Equatable {
        /// 内容边距，允许 0 至 48 pt。
        public let margin: CGFloat

        /// 通用容器圆角，允许 0 至 64 pt。
        public let radius: CGFloat

        /// 通用元素间距，允许 0 至 40 pt。
        public let spacing: CGFloat
    }

    /// 各组件的强类型参数。模型与校验集中在 Design，单装子库时也能使用同一份配置。
    public struct Components: Codable, Equatable {
        /// 居中卡片的宽高上限、圆角和操作区布局。
        public struct Alert: Codable, Equatable {
            /// 本次展示没有传入 `layout` 时采用的排列偏好。
            public let buttonLayout: Layout

            /// 卡片操作区的尺寸类型。居中弹窗与贴底列表分别配置。
            public struct Actions: Codable, Equatable {
                /// 操作按钮最小高度，允许 44 至 96 pt。
                public let height: CGFloat

                /// 相邻操作按钮之间的距离，允许 0 至 40 pt。
                public let spacing: CGFloat
            }

            /// 卡片宽度上限，窄窗口中还要留出安全边距。
            public let maxWidth: CGFloat

            /// 占可用高度的最大比例，允许 0.3 至 1。超出后内容可滚动。
            public let maxHeightRatio: CGFloat

            /// 居中卡片的圆角半径，单位为点。
            public let cornerRadius: CGFloat

            /// 操作按钮的尺寸与间距。
            public let actions: Actions
        }

        /// 系统面板、锚定面板与贴底卡片使用的展示参数。
        public struct Sheet: Codable, Equatable {
            /// 宽窗口锚定面板的首选宽度上限。
            public let maxWidth: CGFloat

            /// 系统面板的首选圆角。默认 -1 交给系统适配，0 至 64 表示指定的点数。
            public let cornerRadius: CGFloat

            /// 贴底面板的默认顶角半径。底角随屏幕或窗口调整。
            public let panelCornerRadius: CGFloat

            /// 贴底操作区的最小行高和行间距。
            public let actions: Alert.Actions

            /// 是否显示系统面板顶部的拖动指示条。
            public let grabber: Bool
        }

        /// 控制提示的停留时间、同时可见数量及外观。
        public struct Toast: Codable, Equatable {
            /// 提示实际出现后的停留秒数，允许 0.5 至 30 秒。
            public let duration: Double

            /// 同一容器内最多同时展示 1 至 6 条，超出的消息排队等待。
            public let maxCount: Int

            /// 单条提示背景的圆角半径，单位为点。
            public let cornerRadius: CGFloat
        }

        /// 按钮的最小高度、外观和主操作背景色。
        public struct Button: Codable, Equatable {
            /// 独立按钮最小高度，允许 44 至 96 pt。
            public let height: CGFloat

            /// 按钮背景的圆角半径，单位为点。
            public let cornerRadius: CGFloat

            /// 主按钮背景的语义角色或原始色键，必须能在调色板中解析。
            public let backgroundColor: String
        }

        /// 原生输入框的布局参数。
        public struct Input: Codable, Equatable {
            /// 输入框最小高度，允许 44 至 96 pt。
            public let height: CGFloat
        }

        /// 居中弹窗配置。
        public let alert: Alert

        /// 功能面板与贴底卡片配置。
        public let sheet: Sheet

        /// 容器级提示配置。
        public let toast: Toast

        /// 按钮样式配置。
        public let button: Button

        /// 输入框尺寸配置。
        public let input: Input
    }

    /// 自定义弹层入场动画参数。系统转场还受平台能力和辅助功能影响。
    public struct Animation: Codable, Equatable {
        /// 是否允许自定义入场动画。系统开启减弱动态效果时跳过该动画。
        public let enabled: Bool

        /// 自定义入场动画时长，允许 0 至 3 秒。
        public let duration: Double
    }

    /// 配置格式版本，当前加载器接受版本 1。
    public let schemaVersion: Int

    /// 明暗模式与弹层材质。
    public internal(set) var theme: Theme

    /// 自定义动画偏好。
    public let animation: Animation

    /// 原始设计色表，可直接使用 Figma 键。
    public let colors: [String: Pair]

    /// 项目对公共语义角色的映射。
    public let semantic: [String: String]

    /// 结合色表与语义映射的查询入口。
    public var palette: Palette { Palette(colors: colors, semantic: semantic) }

    /// JSON 中 `font` 节点的字体配置。
    public internal(set) var font: Fonts

    /// 字体配置的只读别名，供字体解析逻辑使用。
    public var fonts: Fonts { font }

    /// 跨组件复用的布局尺寸。
    public let metrics: Metrics

    /// 所有子库共享的一组已解码组件参数。
    public let components: Components

    // 仅在默认资源包损坏时使用系统配色和最小安全尺寸，不参与配置合并。
    static let emergency = HYDesign(
        schemaVersion: 1, theme: .init(mode: .system, material: .solid),
        animation: .init(enabled: false, duration: 0), colors: [:], semantic: [:],
        font: .init(defaultFamily: "system", families: [:], dynamicType: true, scale: 1),
        metrics: .init(margin: 16, radius: 12, spacing: 8),
        components: .init(
            alert: .init(buttonLayout: .automatic, maxWidth: 300, maxHeightRatio: 0.7,
                         cornerRadius: 34, actions: .init(height: 48, spacing: 10)),
            sheet: .init(maxWidth: 420, cornerRadius: -1, panelCornerRadius: 38,
                         actions: .init(height: 54, spacing: 8), grabber: true),
            toast: .init(duration: 3, maxCount: 1, cornerRadius: 20),
            button: .init(height: 48, cornerRadius: 12, backgroundColor: "primary"),
            input: .init(height: 48)))
}

// MARK: - 窗口布局

/// 按当前窗口可用空间选择布局，适用于 Duo、普通手机、分屏和可缩放的 Catalyst 窗口。
/// 用窗口方向表示展开状态下的布局偏好，键盘弹出不会把竖向窗口误判为横向。
public struct HYViewport {
    /// 紧凑宽度优先于方向，例如 Duo 外屏横放时仍使用紧凑布局。
    public enum Style { case compact, regularPortrait, regularLandscape }

    /// 窗口的布局偏好。具体组件还要确认可用区域是否足够。
    public let style: Style
    /// 已避开键盘、折痕与遮挡的连续矩形，坐标系和传入的可用区域相同。
    public let frame: CGRect

    /// 根据宿主提供的几何信息计算布局，单独传入矩形便于测试折叠和旋转。
    ///
    /// - Parameters:
    ///   - bounds: 容器的完整边界，不随键盘缩小。
    ///   - available: 已扣除安全区和键盘的剩余空间。
    ///   - regularWidth: 当前容器是否具有常规水平尺寸类别。
    ///   - reserved: 当前生效的分隔与遮挡区域，含系统预留的交互边距。
    ///   - preferBottom: 上下空间相当时，贴底组件优先选择下半区。
    public init(bounds: CGRect, available: CGRect, regularWidth: Bool,
                reserved: [CGRect] = [], preferBottom: Bool = false) {
        style = !regularWidth ? .compact : (bounds.width > bounds.height ? .regularLandscape : .regularPortrait)
        var room = available.intersection(bounds)
        for region in reserved {
            let cut = room.intersection(region)
            guard !cut.isEmpty else { continue }
            // 分别考虑障碍的上、下、左、右。完整折痕会自然排除跨越折痕的两个方向。
            let top = CGRect(x: room.minX, y: room.minY, width: room.width, height: cut.minY - room.minY)
            let bottom = CGRect(x: room.minX, y: cut.maxY, width: room.width, height: room.maxY - cut.maxY)
            let left = CGRect(x: room.minX, y: room.minY, width: cut.minX - room.minX, height: room.height)
            let right = CGRect(x: cut.maxX, y: room.minY, width: room.maxX - cut.maxX, height: room.height)
            let choices = preferBottom ? [bottom, top, left, right] : [top, bottom, left, right]
            room = choices.max { $0.width * $0.height < $1.width * $1.height } ?? .zero
        }
        frame = room.isEmpty ? .zero : room
    }

    /// 外屏单列紧凑展示，内屏竖向限制阅读宽度，内屏横向给并排内容更多空间。
    public var readingWidth: CGFloat {
        switch style {
        case .compact: return min(540, frame.width)
        case .regularPortrait: return min(580, frame.width)
        case .regularLandscape: return min(880, frame.width)
        }
    }

    /// 仅在横向常规宽度且能容纳两个内容列时并排。折叠造成空间不足时立即回到单列。
    public var supportsColumns: Bool { style == .regularLandscape && frame.width >= 680 }
}
