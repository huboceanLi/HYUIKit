#!/bin/bash
# 仅创建临时 Swift 模块接口并检查示例使用方式，不链接 App、不启动 Xcode。
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
work=$(mktemp -d .build/types.XXXXXX)
# 与示例使用同一份锁文件，直接从 Pod 源码生成 Lottie 模块接口。
export COCOAPODS_DISABLE_STATS=true
(cd Example && pod install --deployment --silent)
lottie=()
while IFS= read -r -d '' source; do
  lottie+=("$source")
done < <(find Example/Pods/lottie-ios/Sources -type f -name '*.swift' -print0)
if [[ ${#lottie[@]} -eq 0 ]]; then
  echo '未找到 lottie-ios 的 Pod 源码' >&2
  exit 1
fi
# 两个平台分开写入临时接口，避免同名模块错误复用另一平台的 SDK。
for platform in ios catalyst; do
  target=arm64-apple-ios15.0
  sdk=$(xcrun --sdk iphoneos --show-sdk-path)
  extra=(-swift-version 5 -D HY_PICKER_EDITING -D HY_TOAST_LOTTIE)
  if [[ $platform == catalyst ]]; then
    sdk=$(xcrun --sdk macosx --show-sdk-path)
    target=$target-macabi
    extra+=(-F "$sdk/System/iOSSupport/System/Library/Frameworks" -I "$sdk/System/iOSSupport/usr/include")
  fi
  out="$work/$platform"
  mkdir -p "$out"
  checkSwift() {
    swiftc -D COCOAPODS -sdk "$sdk" -target "$target" -I "$out" "${extra[@]}" "$@"
  }
  echo "$platform HYSwiftSignalKit"
  checkSwift -suppress-warnings -whole-module-optimization -emit-module -module-name HYSwiftSignalKit -emit-module-path "$out/HYSwiftSignalKit.swiftmodule" Example/Pods/HYSwiftSignalKit/HYSwiftSignalKit/Classes/SwiftSignalKit/*.swift
  echo "$platform Lottie"
  checkSwift -suppress-warnings -whole-module-optimization -emit-module -module-name Lottie -emit-module-path "$out/Lottie.swiftmodule" "${lottie[@]}"
  # 按照依赖顺序生成模块接口，最后通过总库检查示例能否访问所有公开组件。
  for module in HYUICore HYUIDesign HYUIPresentation HYUIOverlay HYUIBadgeRendering HYUIBadge HYUIButton HYUIInput HYUIKeyboard HYUIToast HYUINavigation HYUITabBar HYUIAlert HYUISheet UIKitExtensions HYUIStorage HYUIImageEditor HYUIMediaPicker HYUILayout HYUIImage HYUIRow HYUIStateView HYUIProgress HYUIHUD HYUISearchBar HYUIRichText HYUIContextMenu HYUIPager; do
    echo "$platform $module"
    checkSwift -enable-testing -emit-module -module-name "$module" -emit-module-path "$out/$module.swiftmodule" "Sources/$module/"*.swift
  done
  echo "$platform HYUIKit"
  checkSwift -enable-testing -emit-module -module-name HYUIKit -emit-module-path "$out/HYUIKit.swiftmodule" \
    Sources/HYUIKit/Exports.swift
  checkSwift -typecheck -module-name HYGallery Example/App/*.swift
  if [[ $platform == ios ]]; then
    dev=$(xcrun --sdk iphoneos --show-sdk-platform-path)/Developer
    # 临时接口覆盖默认组件和独立存储模块。列表和转场测试依赖工作区中由 CocoaPods 集成的第三方模块。
    tests=()
    for source in Tests/*/*.swift; do
      [[ $source == Tests/HYUIListViewTests/* || $source == Tests/HYUIGridViewTests/* || $source == Tests/TransitionKitTests/* ]] || tests+=("$source")
    done
    checkSwift -typecheck -module-name HYUIKitTests -F "$dev/Library/Frameworks" -I "$dev/usr/lib" "${tests[@]}"
  fi
done
