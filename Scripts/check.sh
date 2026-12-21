#!/bin/bash
# 只检查纯 Swift 状态与配置、资源及工程格式，不触发 Xcode 或模拟器。
set -euo pipefail
cd "$(dirname "$0")/.."
plutil -lint Example/App/Info.plist Example/HYGallery.xcodeproj/project.pbxproj \
  Example/CocoaPods/HYGalleryPods.xcodeproj/project.pbxproj
# 两个 App 共用示例目录。类型检查按通配符读取源码，另外核对实际 target 是否漏加文件。
python3 - <<'PY'
import json, subprocess
from pathlib import Path

app = Path("Example/App")
sources = sorted(p.name for p in app.glob("*.swift"))
animation = json.loads((app / "toast_mute.json").read_text())
assert animation["layers"] and animation["op"] > animation["ip"]
for project in ("Example/HYGallery.xcodeproj", "Example/CocoaPods/HYGalleryPods.xcodeproj"):
    data = subprocess.check_output(["plutil", "-convert", "json", "-o", "-", project + "/project.pbxproj"])
    objects = json.loads(data)["objects"]
    target = next(o for o in objects.values() if o["isa"] == "PBXNativeTarget" and o["name"] == Path(project).stem)
    phases = {objects[key]["isa"]: objects[key] for key in target["buildPhases"]}
    def filenames(phase):
        return [Path(objects[objects[key]["fileRef"]]["path"]).name for key in phases[phase]["files"]]
    assert sorted(filenames("PBXSourcesBuildPhase")) == sources, project
    resources = filenames("PBXResourcesBuildPhase")
    assert resources.count("Design") == resources.count("toast_mute.json") == 1, project
    print(target["name"], "示例源码和资源检查通过")
PY
# 校验模块边界，无需在库内维护宿主项目和第三方 SDK 名单。
if ! awk '
  /UIApplication[.]shared[.]keyWindow/ { print FILENAME ":" FNR, $0; failed = 1 }
  /^[[:space:]]*(@_exported[[:space:]]+)?import[[:space:]]/ {
    module = ($1 == "@_exported" ? $3 : $2)
    if (FILENAME ~ /^Sources\/HYUIListView\//) {
      if (module ~ /^(Foundation|UIKit|HYAsyncDisplayKit|HYSwiftSignalKit|HYUIKitRuntimeUtils)$/) next
      print FILENAME ":" FNR, $0
      failed = 1
      next
    }
    if (module == "Lottie" && FILENAME ~ /^Sources\/HYUIToast\//) next
    if (module !~ /^(Foundation|CoreGraphics|UIKit|HYUI[A-Za-z0-9_]+)$/) {
      print FILENAME ":" FNR, $0
      failed = 1
    }
  }
  END { exit failed }
' Sources/*/*.swift Sources/HYUIListView/*/*.swift Sources/HYUIKit/Subspecs/*.swift; then
  echo '请检查公共库新增的模块依赖或全局窗口访问' >&2
  exit 1
fi
# 用解释器直接执行 Foundation 层，模拟 SwiftPM 为资源目录生成的 Bundle.module。
{
  cat Sources/HYUICore/*.swift Sources/HYUIDesign/Design.swift Sources/HYUIToast/ToastLayout.swift
  sed '/^import HYUICore$/d' Sources/HYUIDesign/Configuration.swift
  cat <<'SWIFT'
extension Bundle {
    static let module = Bundle(path: FileManager.default.currentDirectoryPath + "/Sources/HYUIDesign/Resources")!
}
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let base = try HYDesign.defaults()
let a = try HYDesign.load(from: root.appendingPathComponent("Example/Design/Amber"))
let b = try HYDesign.load(from: root.appendingPathComponent("Example/Design/Forest/HYUIConfig.json"))
for design in [base, a, b] {
    print(design.palette["primary"]!.light, design.components.button.cornerRadius, design.components.alert.buttonLayout, design.components.toast.duration)
    precondition(design.palette["primary"]?.light == design.palette["Brand_1"]?.light)
    precondition(design.components.toast.maxCount == 3)
    precondition(design.palette["canvas"]?.dark == base.palette["canvas"]?.dark)
}
precondition(a.components.alert.buttonLayout == .horizontal && a.components.button.cornerRadius == 6)
precondition(b.components.alert.buttonLayout == .vertical && b.components.button.cornerRadius == 20)
precondition(base.components.alert.buttonLayout == .automatic && base.components.button.cornerRadius == 12)
precondition(base.components.alert.maxWidth == 300 && base.components.alert.cornerRadius == 34)
precondition(base.components.alert.maxHeightRatio == 0.7 && base.components.alert.actions.height == 48)
precondition(a.components.toast.duration == 2 && b.components.toast.duration == 4)
precondition(a.palette["primary"]?.dark != b.palette["primary"]?.dark)
let valid = ##"{"colors":{"Brand_1":{"light":"#102030"}},"components":{"toast":{"duration":2}}}"##
let patched = try HYDesign.load(overrides: Data(valid.utf8))
precondition(patched.components.toast.duration == 2 && patched.components.toast.maxCount == 3)
precondition(patched.palette["primary"]?.light == "#102030" && patched.palette["primary"]?.dark == base.palette["primary"]?.dark)
let local = try a.applying(overrides: Data(#"{"components":{"button":{"cornerRadius":24}}}"#.utf8))
precondition(local.components.button.cornerRadius == 24 && a.components.button.cornerRadius == 6)
precondition(local.palette["primary"]?.light == a.palette["primary"]?.light)
precondition(local.components.toast.duration == a.components.toast.duration)
for invalid in [##"{"semantic":{"primary":"missing"}}"##, ##"{"schemaVersion":2}"##,
                ##"{"components":{"toast":{"maxCount":0}}}"##, ##"{"colors":{"Brand_1":{"light":"#123"}}}"##,
                ##"{"components":{"toast":{"duration":null}}}"##, ##"{"components":{"button":{"cornerRadiu":9}}}"##,
                ##"{"components":{"alert":{"buttonLayout":"bad"}}}"##, ##"{"theme":{"mode":true}}"##] {
    precondition((try? HYDesign.load(overrides: Data(invalid.utf8))) == nil, invalid)
}
// 用合成窗口尺寸验证几何策略，不绑定具体设备分辨率或模拟器。
let wide = CGRect(x: 0, y: 0, width: 860, height: 640)
let tall = CGRect(x: 0, y: 0, width: 640, height: 860)
let outer = HYViewport(bounds: wide, available: wide, regularWidth: false)
let portrait = HYViewport(bounds: tall, available: tall, regularWidth: true)
let landscape = HYViewport(bounds: wide, available: wide, regularWidth: true)
precondition(outer.style == .compact && !outer.supportsColumns)
precondition(portrait.style == .regularPortrait && !portrait.supportsColumns)
precondition(landscape.style == .regularLandscape && landscape.supportsColumns)
let book = CGRect(x: 420, y: 0, width: 20, height: 640)
let half = HYViewport(bounds: wide, available: wide, regularWidth: true, reserved: [book])
precondition(half.frame.width == 420 && !half.supportsColumns)
let laptop = CGRect(x: 0, y: 420, width: 640, height: 20)
let lower = HYViewport(bounds: tall, available: tall, regularWidth: true, reserved: [laptop], preferBottom: true)
precondition(lower.frame.minY == laptop.maxY)
let aboveKeyboard = CGRect(x: 0, y: 0, width: 640, height: 390)
let typing = HYViewport(bounds: tall, available: aboveKeyboard, regularWidth: true, reserved: [laptop])
precondition(typing.style == .regularPortrait && typing.frame == aboveKeyboard)
let camera = CGRect(x: 0, y: 0, width: 80, height: 25)
let clear = HYViewport(bounds: wide, available: wide, regularWidth: false, reserved: [camera])
precondition(clear.frame.minY == 25 && clear.frame.width == wide.width)
print("外屏紧凑、内屏竖向与横向、横纵折痕、键盘及相机区域检查通过")
// 宽度刚好时只计入相邻间距，折叠后转为纵排。空间只够一条时，其余消息继续等待。
let small = ToastLayout.Item(naturalWidth: 100, fillsLine: true, requiresLine: false) { _ in 48 }
let full = ToastLayout.Item(naturalWidth: 100, fillsLine: true, requiresLine: true) { _ in 48 }
let long = ToastLayout.Item(naturalWidth: 600, fillsLine: false, requiresLine: false) { _ in 240 }
func layout(_ width: CGFloat, _ height: CGFloat, _ items: [ToastLayout.Item],
            row: Bool = true, alignment: CGFloat = 1) -> [CGRect] {
    ToastLayout.frames(in: CGSize(width: width, height: height), spacing: 20, alignment: alignment,
                       items: items, allowsRow: row)
}
precondition(layout(240, 300, [small, small]) == [
    CGRect(x: 16, y: 232, width: 100, height: 48), CGRect(x: 124, y: 232, width: 100, height: 48)])
for frames in [layout(239, 300, [small, small]), layout(500, 300, [small, small], row: false),
               layout(500, 300, [small, full])] {
    precondition(frames.count == 2 && frames[0].maxY + 8 == frames[1].minY)
}
precondition(layout(800, 300, [small], alignment: 0).first == CGRect(x: 200, y: 20, width: 400, height: 48))
precondition(layout(390, 300, [small], alignment: 0.5).first?.midY == 150)
precondition(layout(239, 100, [small, small]).count == 1)
precondition(layout(390, 100, [long, small]) == [CGRect(x: 16, y: 0, width: 358, height: 80)])
precondition(layout(390, 40, [small]).isEmpty && layout(30, 80, [small]).isEmpty)
precondition(layout(390, 200, [small, small, small]).count == 3)
precondition(base.components.toast.cornerRadius == 20 && base.palette["toastTint"] != nil)
print("Toast 并排边界、强制整行、辅助字号、位置、限高和等待检查通过")
var state = HYActionState()
precondition(state.begin() && !state.begin())
state.retry()
precondition(state.begin() && state.close())
state.retry()
precondition(!state.begin() && !state.close() && state.finish() && !state.finish())
print("默认值、主题隔离、嵌套合并、非法输入、连点、重试和关闭检查通过")
SWIFT
} | swift -D SWIFT_PACKAGE -
