#!/bin/bash
# 独立解析本地 Pod，检查单装与组合安装的实际依赖及资源，不触碰宿主工程。
set -euo pipefail
cd "$(dirname "$0")/.."
export COCOAPODS_DISABLE_STATS=true
mkdir -p .build
work=$(mktemp -d .build/pods.XXXXXX)
# 第一个参数给出业务选择的组件，第二个参数列出允许额外引入的共享实现。
verify() {
  local selection=$1 expected=$2
  local dir="$work/${selection//\//-}"
  mkdir -p "$dir"
  cat >"$dir/Podfile" <<RUBY
require_relative '../../../Scripts/local_pods'
install! 'cocoapods', :integrate_targets => false
platform :ios, '15.0'
target 'Client' do
  use_frameworks!
  hyui_pods *%w[$selection].map { |name| %w[UIKitExtensions TransitionKit].include?(name) ? name : "HYUI#{name}" }
end
post_install do |installer|
  hyui_configure_pods(installer)
end
RUBY
  (cd "$dir"; pod install --silent)
  python3 - "$dir" "$selection" "$expected" <<'PY'
import json, sys, re
from pathlib import Path
folder, selection, expected = Path(sys.argv[1]), *sys.argv[2:]
pods = folder/'Pods'
specs = [json.loads(p.read_text()) for p in (pods/'Local Podspecs').glob('*.podspec.json')]
names = {s['name'] for s in specs}
required = {n if n in ('UIKitExtensions', 'TransitionKit') else 'HYUI'+n.split('/')[0] for n in (selection+' '+expected).split()}
assert required == names, (required, names)
assert len({s['version'] for s in specs}) == 1
has_toast = 'Toast/Lottie' in selection.split()
owners = {s['name'] for s in specs if s.get('resource_bundles')}
assert owners == names & {'HYUIDesign', 'HYUIAlert', 'HYUIInput', 'HYUINavigation', 'HYUIImageEditor'}
has_alert = 'HYUIAlert' in names
# Toast 内置动画仅随 Toast/Lottie 安装，TabBar 和 Toast/Lottie 共用一份 Lottie。
lock = (folder/'Podfile.lock').read_text().split('DEPENDENCIES:')[0]
installed = set(re.findall(r'^  - ([\w-]+)(?:/[\w/-]+)? \(', lock, re.M))
external = {'lottie-ios'} if has_toast or 'HYUITabBar' in names else set()
if 'HYUIDesign' in names:
    external.add('HYSwiftSignalKit')
if 'HYUIListView' in names:
    external.add('HYSwiftSignalKit')
if names & {'HYUIListView', 'HYUIGridView', 'TransitionKit'}:
    external.update({'HYAsyncDisplayKit', 'HYUIKitRuntimeUtils'})
    for shared in ('HYAsyncDisplayKit', 'HYUIKitRuntimeUtils'):
        assert len(re.findall(r'^  - '+shared+r' \(', lock, re.M)) == 1
if 'TransitionKit' in names:
    spec = next(s for s in specs if s['name'] == 'TransitionKit')
    assert set(spec['dependencies']) == {'HYAsyncDisplayKit', 'HYUIKitRuntimeUtils'}
    assert 'vendored_frameworks' not in spec
assert installed == names | external, installed
if 'HYUITabBar' in names:
    tab = next(s for s in specs if s['name'] == 'HYUITabBar')
    assert tab['dependencies']['lottie-ios'] == ['4.6.1']
    assert re.findall(r'^  - lottie-ios \(([^)]+)\)', lock, re.M) == ['4.6.1']
project = (pods/'Pods.xcodeproj/project.pbxproj').read_text()
assert project.count('HYUIConfig.json in Resources */ =') == int('HYUIDesign' in names)
assert project.count('Localizable.xcstrings in Resources */ =') == int('HYUIDesign' in names)
assert 'Gallery.swift in Sources' not in project
configs = '\n'.join(path.read_text() for path in (pods/'Target Support Files').glob('HYUI*/*.debug.xcconfig'))
assert ('HY_TOAST_LOTTIE' in configs) == has_toast
assert ('HY_PICKER_EDITING' in configs) == ('MediaPicker/Editing' in selection.split())
assert ('HYAsyncDisplayKitCatalyst.h' in project) == ('HYAsyncDisplayKit' in installed)
if 'TransitionKit' in names:
    assert 'IPHONEOS_DEPLOYMENT_TARGET = 14.0;' not in project
    assert 'NativeAnimationScope.swift in Sources' in project
for icon in ('Success', 'Warning', 'Error'):
    assert project.count(f'HYToast{icon}.json in Resources */ =') == int(has_toast)
assert ('HYUIToastResources.bundle' in project) == has_toast
assert ('HYUIAlertResources.bundle' in project) == has_alert
has_editor = 'HYUIImageEditor' in names
assert ('HYUIImageEditorResources.bundle' in project) == has_editor
assert project.count('Editor.xcassets in Resources */ =') == int(has_editor)
has_navigation = 'HYUINavigation' in names
assert ('HYUINavigationResources.bundle' in project) == has_navigation
for icon in ('Back', 'Close', 'Done'):
    for scale in (2, 3):
        name = f'HYNavigation{icon}@{scale}x.png'
        assert project.count(name + ' in Resources */ =') == int(has_navigation), name
has_input = 'HYUIInput' in names
assert ('HYUIInputResources.bundle' in project) == has_input
for scale in (2, 3):
    name = f'HYInputClear@{scale}x.png'
    assert project.count(name + ' in Resources */ =') == int(has_input), name
has_loading = bool(names & {'HYUIButton', 'HYUIOverlay'})
assert ('HYUIButtonLoadingResources.bundle' in project) == has_loading
for scale in (2, 3):
    name = f'HYButtonLoading@{scale}x.png'
    assert project.count(name + ' in Resources */ =') == int(has_loading), name
for state in ('Checked', 'Unchecked'):
    for scale in (2, 3):
        name = f'HYAlert{state}@{scale}x.png'
        assert project.count(name + ' in Resources */ =') == int(has_alert), name
for s in specs:
    if s['name'] == 'HYUIStorage':
        assert s['pod_target_xcconfig']['APPLICATION_EXTENSION_API_ONLY'] == 'YES'
        assert not s.get('dependencies')
    if s['name'] == 'HYUIKit':
        selected = set(re.findall(r'^  - HYUIKit/(\w+) \(', lock, re.M))
        assert '/* Exports.swift in Sources */' not in project
        for part in s['subspecs']:
            source = Path(part['source_files'])
            assert ('/* '+source.name+' in Sources */' in project) == (part['name'] in selected)
            assert set(re.findall(r'import (\w+)',source.read_text())) == set(part['dependencies'])
        continue
    for source in Path('Sources',s['name']).rglob('*.swift'):
        assert '/* '+source.name+' in Sources */' in project, source
        for dep in re.findall(r'import (HY\w+|UIKitExtensions|TransitionKit)',source.read_text()):
            allowed = set(s.get('dependencies', {}))
            if s['name'] == 'HYUIMediaPicker' and 'HY_PICKER_EDITING' in source.read_text():
                allowed.add('HYUIImageEditor')
            assert dep in allowed, (source,dep)
print(selection, '→', ', '.join(sorted(names)))
PY
}
# 确认单装列表、总库按需导入和默认安装之间的依赖边界。
verify GridView ScrollCore
verify Kit/GridView 'GridView ScrollCore'
verify 'Kit/GridView Kit/ListView' 'GridView ListView ScrollCore'
verify Layout ''
verify Kit/Layout Layout
for component in Image Row StateView Progress HUD SearchBar RichText ContextMenu Pager; do
  verify "$component" 'Core Design'
  verify "Kit/$component" "$component Core Design"
done
verify TransitionKit ''
verify Kit/TransitionKit TransitionKit
verify 'TransitionKit ListView' 'ScrollCore'
verify 'Kit/ListView Kit/TransitionKit' 'ListView TransitionKit ScrollCore'
verify ListView 'ScrollCore'
verify Kit/ListView 'ListView ScrollCore'
verify ImageEditor 'Core Design'
verify Kit/ImageEditor 'ImageEditor Core Design'
verify MediaPicker 'Core Design'
verify MediaPicker/Editing 'ImageEditor Core Design'
verify Kit/MediaPicker 'MediaPicker Core Design'
verify 'Kit/MediaPicker Kit/ImageEditor' 'MediaPicker ImageEditor Core Design'
verify Storage ''
verify Kit/Storage Storage
verify Kit/Core Core
verify Badge 'BadgeRendering Core Design'
verify Kit/Badge 'Badge BadgeRendering Core Design'
verify Kit/Button 'Button BadgeRendering Core Design'
verify Kit/Input 'Input Core Design'
verify Kit/Keyboard 'Keyboard Core Design'
verify Toast 'Core Design'
verify Toast/Lottie 'Core Design'
verify Button 'BadgeRendering Core Design'
verify Input 'Core Design'
verify Keyboard 'Core Design'
verify 'Keyboard Input Button' 'BadgeRendering Core Design'
verify Navigation 'Core Design Presentation'
verify Kit/Navigation 'Navigation Core Design Presentation'
verify TabBar 'Badge BadgeRendering Navigation Core Design Presentation'
verify Kit/TabBar 'TabBar Badge BadgeRendering Navigation Core Design Presentation'
verify 'TabBar Toast' 'Badge BadgeRendering Navigation Core Design Presentation'
verify 'TabBar Toast/Lottie' 'Badge BadgeRendering Navigation Core Design Presentation'
verify UIKitExtensions ''
verify Kit/Extensions UIKitExtensions
verify Alert 'Core Design Overlay'
verify Sheet 'Core Design Overlay Presentation'
verify 'Toast Button' 'BadgeRendering Core Design'
defaults='Core Design Toast Badge BadgeRendering Button Input Keyboard Navigation Alert Sheet Overlay Presentation UIKitExtensions'
verify Kit "$defaults"
verify 'Kit Kit/TabBar' "$defaults TabBar"
verify 'Kit Kit/MediaPicker' "$defaults MediaPicker"
verify 'Kit Kit/ListView' "$defaults ListView ScrollCore"
verify 'Kit Kit/ListView Kit/Storage' "$defaults ListView Storage ScrollCore"
(cd Example && pod install --deployment --silent)
