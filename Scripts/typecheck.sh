#!/bin/bash
# 仅创建临时 Swift 模块接口并检查示例使用方式，不链接 App、不启动 Xcode。
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
work=$(mktemp -d .build/types.XXXXXX)
# 使用 SwiftPM 已解析的官方 Lottie 二进制接口，按平台选择切片。
swift package resolve
lottie=.build/artifacts/lottie-spm/Lottie/Lottie.xcframework
# 两个平台分开写入临时接口，避免同名模块错误复用另一平台的 SDK。
for platform in ios catalyst; do
  target=arm64-apple-ios15.0
  sdk=$(xcrun --sdk iphoneos --show-sdk-path)
  slice=ios-arm64
  extra=(-swift-version 5)
  if [[ $platform == catalyst ]]; then
    sdk=$(xcrun --sdk macosx --show-sdk-path)
    target=$target-macabi
    slice=ios-arm64_x86_64-maccatalyst
    extra+=(-F "$sdk/System/iOSSupport/System/Library/Frameworks" -I "$sdk/System/iOSSupport/usr/include")
  fi
  out="$work/$platform"
  mkdir -p "$out"
  checkSwift() {
    swiftc -F "$lottie/$slice" -sdk "$sdk" -target "$target" -I "$out" "${extra[@]}" "$@"
  }
  # 按照依赖顺序生成模块接口，最后通过总库检查示例能否访问所有公开组件。
  for name in Core Design Presentation Overlay Button Input Toast Navigation Alert Sheet Kit; do
    module=HYUI$name
    echo "$platform $module"
    checkSwift -enable-testing -emit-module -module-name "$module" -emit-module-path "$out/$module.swiftmodule" "Sources/$module/"*.swift
  done
  # 同时检查 SwiftPM 的资源查找分支。临时声明只用于类型检查。
  printf 'import Foundation\nextension Bundle { static let module = Bundle.main }\n' > "$out/Resources.swift"
  checkSwift -typecheck -D SWIFT_PACKAGE -module-name HYUIAlert Sources/HYUIAlert/*.swift "$out/Resources.swift"
  checkSwift -typecheck -D SWIFT_PACKAGE -module-name HYUIToast Sources/HYUIToast/*.swift "$out/Resources.swift"
  checkSwift -typecheck -module-name HYGallery Example/App/*.swift
  if [[ $platform == ios ]]; then
    dev=$(xcrun --sdk iphoneos --show-sdk-platform-path)/Developer
    checkSwift -typecheck -F "$dev/Library/Frameworks" -I "$dev/usr/lib" Tests/HYDesignTests/*.swift Tests/HYUIAlertTests/*.swift Tests/HYUIToastTests/*.swift
  fi
done
