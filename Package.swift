// swift-tools-version: 5.9
import PackageDescription

// 公开总库和可独立使用的产品。转场来源、卡片容器仅作为共享实现由上层引入。
let products = [
    "HYUIKit", "HYUICore", "HYUIDesign", "HYUIButton", "HYUIInput",
    "HYUIToast", "HYUINavigation", "HYUIAlert", "HYUISheet"
]

let package = Package(
    name: "HYUIKit",
    platforms: [.iOS(.v15), .macCatalyst(.v15)],
    products: products.map { .library(name: $0, targets: [$0]) },
    dependencies: [
        .package(url: "https://github.com/airbnb/lottie-spm.git", exact: "4.6.1")
    ],
    targets: [
        .target(name: "HYUICore", dependencies: []),
        // 只有 Design 处理默认配置资源，避免每个子库重复交付同一份 JSON。
        .target(name: "HYUIDesign", dependencies: ["HYUICore"], resources: [.process("Resources")]),
        .target(name: "HYUIPresentation", dependencies: ["HYUIDesign"]),
        .target(name: "HYUIOverlay", dependencies: ["HYUIDesign", "HYUICore"]),
        .target(name: "HYUIButton", dependencies: ["HYUIDesign"]),
        .target(name: "HYUIInput", dependencies: ["HYUIDesign"]),
        .target(name: "HYUIToast", dependencies: [
            "HYUIDesign", .product(name: "Lottie", package: "lottie-spm")
        ], resources: [.process("Resources")]),
        .target(name: "HYUINavigation", dependencies: ["HYUIDesign", "HYUIPresentation"]),
        .target(name: "HYUIAlert", dependencies: ["HYUIDesign", "HYUIOverlay"],
                resources: [.process("Resources")]),
        .target(name: "HYUISheet", dependencies: ["HYUIDesign", "HYUIOverlay", "HYUIPresentation"]),
        // 与 HYUIKit.podspec 的默认组件保持一致。按需导出的文件只由 CocoaPods 编译。
        .target(name: "HYUIKit", dependencies: ["HYUIDesign", "HYUIButton", "HYUIInput", "HYUIToast", "HYUINavigation", "HYUIAlert", "HYUISheet"], exclude: ["Subspecs"]),
        .testTarget(name: "HYDesignTests", dependencies: ["HYUIDesign", "HYUICore"]),
        .testTarget(name: "HYUIAlertTests", dependencies: ["HYUIAlert"]),
        .testTarget(name: "HYUIToastTests", dependencies: ["HYUIToast"])
    ]
)
