#if canImport(HYUIImageEditor)
import UIKit
import HYUIKit
import HYUIImageEditor

/// 内置非对称色卡，无需图库权限即可检查镜像、方向、透明度和颜色变化。
final class ImageEditorGallery: UIViewController {
    private lazy var sample: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 1500, height: 1000), format: format).image { renderer in
            let cg = renderer.cgContext
            let colors = [UIColor(red: 0.12, green: 0.18, blue: 0.51, alpha: 1).cgColor,
                          UIColor(red: 1, green: 0.53, blue: 0.39, alpha: 1).cgColor]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: nil) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 400, y: 980), options: [.drawsAfterEndLocation])
            }
            cg.setFillColor(UIColor(red: 1, green: 0.84, blue: 0.53, alpha: 1).cgColor)
            cg.fillEllipse(in: CGRect(x: 920, y: 220, width: 380, height: 380))
            for layer in 0..<3 {
                let y = CGFloat(560 + layer * 140)
                cg.setFillColor(UIColor(red: 0.08, green: 0.1, blue: 0.27, alpha: 0.45 + CGFloat(layer) * 0.23).cgColor)
                cg.move(to: CGPoint(x: 0, y: y))
                cg.addCurve(to: CGPoint(x: 1500, y: y - 90), control1: CGPoint(x: 400, y: y - 400),
                            control2: CGPoint(x: 780, y: y + 480 - CGFloat(layer) * 150))
                cg.addLine(to: CGPoint(x: 1500, y: 1000))
                cg.addLine(to: CGPoint(x: 0, y: 1000))
                cg.fillPath()
            }
            ("HY / 01" as NSString).draw(at: CGPoint(x: 86, y: 74),
                withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 66, weight: .bold), .foregroundColor: UIColor.white])
        }
    }()
    private let photo = UIImageView()
    private let edit = UIButton(type: .system)
    private let reset = UIButton(type: .system)
    private let hint = UILabel()
    private let scroll = UIScrollView()
    private var draft = HYImageEditor.Draft()

    override func viewDidLoad() {
        super.viewDidLoad()
        HYNavigation(self).configure(title: "HYImageEditor", scroll: .fixed)
        photo.image = sample
        photo.contentMode = .scaleAspectFit
        hint.numberOfLines = 0
        scroll.contentInsetAdjustmentBehavior = .never
        view.addSubview(scroll)
        for item in [photo, edit, reset, hint] { scroll.addSubview(item) }
        edit.accessibilityIdentifier = "gallery.editor.open"
        edit.addTarget(self, action: #selector(open), for: .touchUpInside)
        reset.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.draft = .init()
            self.photo.image = self.sample
        }, for: .touchUpInside)
        view.hyDesignSource().bind(self, key: "editor.gallery") { page, snapshot, _ in
            page.view.backgroundColor = snapshot.design.color(.canvas)
            page.hint.font = snapshot.design.font(HYFont.f15.regular)
            page.hint.textColor = snapshot.design.color(.textSecondary)
            page.hint.text = snapshot.text("拖动裁剪框，调整颜色，画箭头或添加文字。再次编辑可继续修改。")
            page.edit.setTitle(snapshot.text("编辑示例图片"), for: .normal)
            page.reset.setTitle(snapshot.text("hy.action.reset"), for: .normal)
            for button in [page.edit, page.reset] {
                button.titleLabel?.font = snapshot.design.font(HYFont.f17.semibold)
                button.setTitleColor(snapshot.design.color(.primary), for: .normal)
                button.backgroundColor = snapshot.design.color(.background)
                button.layer.cornerRadius = 14
            }
            page.view.setNeedsLayout()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scroll.frame = GalleryLayout.content(in: view)
        let width = scroll.bounds.width
        photo.frame = CGRect(x: 0, y: 0, width: width, height: min(width, max(180, scroll.bounds.height * 0.53)))
        var y = photo.frame.maxY + 12
        for item in [hint, edit, reset] {
            let height = max(48, GalleryLayout.height(of: item, width: width) + 12)
            item.frame = CGRect(x: 0, y: y, width: width, height: height)
            y += height + 10
        }
        scroll.contentSize = CGSize(width: width, height: y)
    }

    @objc private func open() {
        HYImageEditor.show(sample, from: self, draft: draft) { [weak self] result in
            guard let self else { return }
            switch result {
            case let .finished(output):
                self.draft = output.draft
                self.photo.image = output.image
            case .cancelled: break
            case .unavailable: HYToast.show("hy.editor.error", in: self.view)
            }
        }
    }
}
#endif
