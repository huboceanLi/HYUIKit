import HYAsyncDisplayKit
import UIKit

/// `HYListViewProtocol` 使用的轻量图片节点。
///
/// Telegram 的 `ASImageNode` 位于其 `Display` 模块中，并不属于 AsyncDisplayKit。
/// 新列表不能继续依赖旧版 `HYDisplay`，因此在组件内部保留列表实际需要的最小能力：
/// 设置普通图片、处理可拉伸图片以及根据图片尺寸参与节点布局。
final class HYListViewImageNode: ASDisplayNode {
    /// 当前显示的图片；设置后会同步到底层图层。
    var image: UIImage? {
        didSet {
            guard self.isNodeLoaded else {
                return
            }
            self.applyImage(previousImage: oldValue)
        }
    }

    /// 创建一个不执行额外图片处理的列表图片节点。
    ///
    /// 使用示例：
    /// ```swift
    /// let indicator = HYListViewImageNode()
    /// indicator.image = hyListViewGenerateStretchableFilledCircleImage(diameter: 3.0, color: .gray)
    /// ```
    override init() {
        super.init()
    }

    /// 节点加载后把预先设置的图片应用到底层图层。
    override func didLoad() {
        super.didLoad()
        self.applyImage(previousImage: nil)
    }

    /// 返回图片的固有尺寸，供 AsyncDisplayKit 计算节点布局。
    ///
    /// - Parameter constrainedSize: 父布局提供的最大尺寸；图片节点使用图片自身尺寸。
    /// - Returns: 图片尺寸；没有图片时返回零尺寸。
    override func calculateSizeThatFits(_ constrainedSize: CGSize) -> CGSize {
        return self.image?.size ?? .zero
    }

    /// 将当前图片写入图层，并保留 `UIImage` 的 capInsets 拉伸信息。
    ///
    /// - Parameter previousImage: 更新前的图片，用于判断是否需要重新计算布局。
    private func applyImage(previousImage: UIImage?) {
        if let image = self.image {
            let capInsets = image.capInsets
            if capInsets == .zero {
                self.contentsScale = image.scale
                self.contents = image.cgImage
            } else {
                ASDisplayNodeSetResizableContents(self.layer, image)
            }
        } else {
            self.contents = nil
        }

        if self.image?.size != previousImage?.size {
            self.invalidateCalculatedLayout()
        }
    }
}
