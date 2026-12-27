import UIKit
import HYUIKit

final class Catalog: GalleryPage {
    override var updatesInPlace: Bool { true }
    override func render() {
        nav.configure(title: "HYUIKit", scroll: .fixed)
        navigationItem.backButtonDisplayMode = .minimal
        addThemeControls()
        section("设计系统", [
            link(DesignContextGallery.self, "全局配置测试中心", "全局、窗口和页面 · 主题、字号与语言", "slider.horizontal.3"),
            link(DesignGallery.self, "HYUIDesign", "主题、语义颜色与字体", "paintpalette")
        ])
        section(
            "组合示例",
            [
                link(MixedTextGallery.self, "多语言混排", "逐行高度、组合音标与输入预览", "textformat.size"),
                link("组件组合与样式", "搜索、富文本、图片、菜单、进度与分页", "rectangle.3.group") {
                    ComponentShowcase(settings: $0)
                },
            ])
        section("反馈组件", [
            link(ToastGallery.self, "HYToast", "消息提示 · 样式、布局、队列、交互与避让", "text.bubble"),
            link(AlertGallery.self, "HYAlert", "确认、图文、输入校验与提交重试", "exclamationmark.bubble"),
            link(SheetGallery.self, "HYSheet", "自定义内容、底部操作、选择器与系统面板", "rectangle.bottomthird.inset.filled")
        ], gap: 2)
        #if canImport(HYUIListView)
        let listPage = row("HYListView", icon: "list.bullet.rectangle", subtitle: "阅读清单 · 样式切换、增量更新与定位") { [weak self] source in
            guard let self else { return }
            nav.push(ListViewGallery(design: design), source: .anchor(source))
        }
        listPage.accessibilityIdentifier = "gallery.HYListView"
        let groupedPage = row("分组列表", icon: "rectangle.grid.1x2", subtitle: "按辑阅读 · 折叠分组、筛选与计数") { [weak self] source in
            guard let self else { return }
            nav.push(ListViewGallery(design: design, layout: .grouped), source: .anchor(source))
        }
        groupedPage.accessibilityIdentifier = "gallery.HYListView.grouped"
        let swipePage = row(
            "左右侧滑", icon: "arrow.left.and.right", subtitle: "已读、静音与删除 · 自定义动画和多指操作"
        ) { [weak self] source in
            guard let self else { return }
            nav.push(ListViewGallery(design: design, swipeEnabled: true), source: .anchor(source))
        }
        swipePage.accessibilityIdentifier = "gallery.HYListView.swipe"
        let refreshPage = row(
            "上下拉加载", icon: "arrow.triangle.2.circlepath", subtitle: "自定义进度、提前加载与晚回调"
        ) { [weak self] source in
            guard let self else { return }
            nav.push(RefreshListGallery(), source: .anchor(source))
        }
        refreshPage.accessibilityIdentifier = "gallery.HYListView.refresh"
        let reorderPage = row(
            "拖动排序", icon: "arrow.up.arrow.down", subtitle: "播放队列 · 锁定行、边缘滚动与触觉反馈"
        ) { [weak self] source in
            guard let self else { return }
            nav.push(ReorderListGallery(), source: .anchor(source))
        }
        reorderPage.accessibilityIdentifier = "gallery.HYListView.reorder"
        let groupedReorderPage = row(
            "分组拖动排序", icon: "rectangle.3.group", subtitle: "行程安排 · 跨组移动、空组插入与吸顶组头"
        ) { [weak self] source in
            guard let self else { return }
            nav.push(GroupedReorderListGallery(design: design), source: .anchor(source))
        }
        groupedReorderPage.accessibilityIdentifier = "gallery.HYListView.groupedReorder"
        let segmentedPage = row(
            "分段列表", icon: "rectangle.split.3x1", subtitle: "频道切换 · 跟手指示器、分页复用与阅读位置"
        ) { [weak self] source in
            guard let self else { return }
            nav.push(SegmentedListGallery(design: design), source: .anchor(source))
        }
        segmentedPage.accessibilityIdentifier = "gallery.HYListView.segmented"
        let profilePage = row(
            "个人主页", icon: "person.crop.circle", subtitle: "连续滚动 · 资料头收起、分段吸顶与自定义指示器"
        ) { [weak self] source in
            guard let self else { return }
            nav.push(ProfileListGallery(design: design), source: .anchor(source))
        }
        profilePage.accessibilityIdentifier = "gallery.HYListView.profile"
        section(
            "列表组件",
            [
                listPage, indexedContactsPage(), mixedListPage(), groupedPage, swipePage,
                refreshPage, reorderPage, groupedReorderPage, segmentedPage, profilePage,
            ], gap: 2)
        #endif
        #if canImport(HYUIGridView)
        section("网格组件", [
            link("HYGridView", "列数与间距、分组吸顶、表情、多选和上下加载", "square.grid.3x3") { _ in
                GridGallery()
            },
            link("网格性能对比", "HYGridView 与 UICollectionView · 万项复用", "speedometer") { _ in
                GridBenchmarkGallery()
            }
        ])
        #endif
        section("基础组件", [
            link(BadgeGallery.self, "HYBadgeView", "未读红点、数字滚动与图标角标", "bell.badge"),
            link(ButtonGallery.self, "HYButton", "玻璃按钮、图文排列、按压与加载", "hand.tap"),
            link(InputGallery.self, "HYInput", "单行、多行、组词与字数校验", "character.cursor.ibeam"),
            // 使用普通入栈，避免缩放转场的下拖返回和交互式收键盘争抢手势。
            link("HYKeyboard", "手机号登录 · 从 Continue 下滑收起键盘", "keyboard", zoom: false) {
                KeyboardGallery(design: $0.context.snapshot.design)
            }
        ], gap: 2)
        section("导航与转场", [
            link("HYTabBar", "悬浮玻璃底栏、未读角标、JSON 动画和自定义项目", "rectangle.bottomthird.inset.filled", zoom: false) {
                TabBarGallery(settings: $0)
            },
            link(NavigationGallery.self, "HYNavigation", "系统导航栏、Duo 侧栏、菜单和保存", "rectangle.stack"),
            link(PresentationGallery.self, "HYPresentation", "按钮与导航栏锚点", "arrow.up.left.and.arrow.down.right")
        ], gap: 2)
        #if canImport(TransitionKit)
        var transitions = [
            link("TransitionKit", "独立使用 · 弹簧、分轴、手动进度与组件生命周期", "curvepath") { _ in
                TransitionGallery()
            },
            link("星轨信使", "图文 HYButton · 发射、环绕、星光绽放与倒放", "paperplane.fill") { _ in
                OrbitTransitionGallery()
            }
        ]
        #if canImport(HYUIListView)
        transitions.append(
            link("TransitionKit + ListView", "从列表选取地点，观察图标飞入行程卡片", "map") { _ in
                TransitionListGallery()
            })
        transitions.append(
            link("黑胶唱片架", "HYListView + HYButton · 封面展开、唱片旋转与模拟声波", "opticaldisc") { _ in
                RecordTransitionGallery()
            })
        #endif
        section("动画实验室", transitions, gap: 2)
        #endif
        #if canImport(HYUIMediaPicker) || canImport(HYUIImageEditor)
        var media = [UIView]()
        #if canImport(HYUIMediaPicker)
        media.append(link(MediaPickerGallery.self, "HYMediaPicker", "图片选择 · 相册、多选、缩放与预览", "photo.on.rectangle"))
        #endif
        #if canImport(HYUIImageEditor)
        media.append(link("HYImageEditor", "独立图片编辑 · 裁剪、调色、涂鸦和文字", "slider.horizontal.3") { _ in
            ImageEditorGallery()
        })
        #endif
        section("媒体组件", media)
        #endif
        #if canImport(HYUIStorage)
        section("文件存储", [
            link(StorageGallery.self, "HYUIStorage", "媒体目录、文件读写与空间统计", "folder")
        ])
        #endif
        section("综合示例", [
            link(Gallery.self, "名片示例", "编辑、分享与页面配置覆盖", "person.crop.rectangle")
        ])
    }

    private func link(_ page: GalleryPage.Type, _ name: String, _ detail: String, _ icon: String) -> UIView {
        link(name, detail, icon) { page.init(settings: $0) }
    }

    private func link(_ name: String, _ detail: String, _ icon: String, zoom: Bool = true,
                      makePage: @escaping (GallerySettings) -> UIViewController) -> UIView {
        let button = row(name, icon: icon, subtitle: detail) { [weak self] source in
            guard let self else { return }
            nav.push(makePage(settings), source: zoom ? .anchor(source) : nil)
        }
        button.accessibilityIdentifier = "gallery." + name
        let arrow = UIImageView(image: UIImage(systemName: "chevron.forward"))
        arrow.tintColor = .tertiaryLabel
        return GalleryPair(button, trailing: arrow, spacing: 6)
    }
}
