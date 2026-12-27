import UIKit
import HYUIDesign

/// 静态图片编辑器。只处理传入的图片，不请求相册权限，也不写回原图。
public enum HYImageEditor {
    /// 对应原始输入图的编辑参数。再次编辑时传同一原图和此草稿，避免叠加滤镜或重复压缩。
    public struct Draft: Equatable {
        var state = EditorState()
        public init() {}
        init(state: EditorState) { self.state = state }
        public var isEdited: Bool { state != EditorState() }
    }

    public struct Output {
        /// 已应用方向、裁剪、调色和标注的图片。未修改时原样返回输入。
        public let image: UIImage
        public let draft: Draft
    }

    public enum Result {
        case finished(Output)
        case cancelled
        /// 图片无效、宿主不在窗口中或正在展示其他页面。
        case unavailable
    }

    /// 全屏展示，默认跟随宿主 Context。编辑后输出的长边默认至多 4096 像素，范围 1...8192。
    /// 无法展示时立即回调，正常结束在关闭后回调一次。渲染失败可在页面内重试。
    @MainActor
    public static func show(_ image: UIImage, from host: UIViewController, draft: Draft = .init(),
                            maximumPixelSize: Int = 4096, context: HYDesignContext? = nil,
                            design: HYDesign? = nil, adjustsLineHeightForContent: Bool = true,
                            completion: @escaping (Result) -> Void) {
        show(image, from: host, draft: draft, maximumPixelSize: maximumPixelSize, context: context,
             design: design, entry: .overview, adjustsLineHeightForContent: adjustsLineHeightForContent,
             completion: completion)
    }

    @_spi(HYMedia) public enum Entry { case overview, crop, paint, adjust }

    @_spi(HYMedia) @MainActor
    public static func show(_ image: UIImage, from host: UIViewController, draft: Draft,
                            maximumPixelSize: Int, context: HYDesignContext?, design: HYDesign? = nil,
                            entry: Entry, adjustsLineHeightForContent: Bool = true, completion: @escaping (Result) -> Void) {
        guard host.viewIfLoaded?.window != nil, host.presentedViewController == nil,
              !host.isMovingFromParent, !host.isBeingDismissed,
              let renderer = EditorRenderer(image: image, limit: maximumPixelSize) else {
            completion(.unavailable)
            return
        }
        let source = context ?? design.map { HYDesignContext(design: $0) } ?? host.view.hyDesignSource()
        let editor = EditorController(renderer: renderer, draft: draft, source: source, entry: entry,
                                      adjustsLineHeightForContent: adjustsLineHeightForContent)
        let navigation = EditorNavigation(rootViewController: editor)
        navigation.setNavigationBarHidden(true, animated: false)
        navigation.modalTransitionStyle = .crossDissolve
        navigation.completion = completion
        navigation.modalPresentationStyle = .fullScreen
        navigation.view.hyInheritPresentationContext(from: source)
        host.present(navigation, animated: true)
    }
}

final class EditorNavigation: UINavigationController {
    override var childForStatusBarStyle: UIViewController? { topViewController }
    var completion: ((HYImageEditor.Result) -> Void)?

    func finish(_ result: HYImageEditor.Result) {
        guard let callback = completion, !isBeingDismissed else { return }
        completion = nil
        dismiss(animated: true) { callback(result) }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil, let callback = completion else { return }
        completion = nil
        callback(.cancelled)
    }
}

enum EditorMode: String, CaseIterable { case overview, crop, adjust, draw, text }
enum EditorBrush: String, CaseIterable { case pen, arrow, marker, neon, blur, eraser }

struct EditorMark: Equatable {
    var points: [CGPoint]
    var color: UIColor
    var width: CGFloat
    var brush: EditorBrush = .pen
    var text: String?
    var angle: CGFloat = 0
}

/// 所有标注都保存在已转向的整图坐标中。裁剪只改变可见窗口，恢复裁剪不会丢失笔迹。
struct EditorState: Equatable {
    static let full = CGRect(x: 0, y: 0, width: 1, height: 1)
    var crop = full
    var orientation = MediaCropOrientation.up
    var mirrored = false
    var alignment = EditorAlignment()
    var values: [EditorToolKey: Float] = [:]
    var marks: [EditorMark] = []

    mutating func rotate() {
        (alignment.vertical, alignment.horizontal) = (-alignment.horizontal, alignment.vertical)
        orientation = mirrored ? orientation.rotatedCCW.rotatedCCW.rotatedCCW : orientation.rotatedCCW
        crop = CGRect(x: crop.minY, y: 1 - crop.maxX, width: crop.height, height: crop.width)
        for i in marks.indices {
            marks[i].points = marks[i].points.map { CGPoint(x: $0.y, y: 1 - $0.x) }
            if marks[i].text != nil { marks[i].angle -= .pi / 2 }
        }
    }

    mutating func mirror() {
        mirrored.toggle()
        alignment.angle *= -1
        alignment.horizontal *= -1
        crop.origin.x = 1 - crop.maxX
        for i in marks.indices {
            marks[i].points = marks[i].points.map { CGPoint(x: 1 - $0.x, y: $0.y) }
            marks[i].angle = -marks[i].angle
        }
    }

    func size(for original: CGSize) -> CGSize {
        orientation.isSideward ? CGSize(width: original.height, height: original.width) : original
    }

    mutating func setRatio(_ ratio: CGFloat, in size: CGSize) {
        guard ratio > 0, size.width > 0, size.height > 0 else { return }
        let normalized = ratio * size.width / size.height
        let width = min(1, 1 / normalized)
        let height = min(1, normalized)
        crop = CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
    }

    mutating func adjust(_ key: EditorToolKey, to value: Float) {
        let range = mediaEditorAdjustmentToolRange(key)
        let clamped = min(range.maxValue, max(range.minValue, value))
        values[key] = clamped == range.startValue ? nil : clamped
    }
}

/// 一次手势或一次滑杆拖动记作一步，历史只持有参数和矢量笔迹。
struct EditorHistory {
    private(set) var current: EditorState
    private var past: [EditorState] = []
    private var future: [EditorState] = []
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    init(_ state: EditorState) { current = state }

    mutating func commit(_ state: EditorState) {
        guard state != current else { return }
        past.append(current)
        if past.count > 40 { past.removeFirst() }
        current = state
        future.removeAll()
    }

    mutating func undo() {
        guard let previous = past.popLast() else { return }
        future.append(current)
        current = previous
    }

    mutating func redo() {
        guard let next = future.popLast() else { return }
        past.append(current)
        current = next
    }
}
