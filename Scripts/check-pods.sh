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
  local dir="$work/$selection"
  mkdir -p "$dir"
  cat >"$dir/Podfile" <<RUBY
require_relative '../../../Scripts/local_pods'
install! 'cocoapods', :integrate_targets => false
platform :ios, '15.0'
target 'Client' do
  use_frameworks!
  hyui_pods *%w[$selection].map { |name| "HYUI#{name}" }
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
required = {'HYUI'+n for n in ('Core Design '+selection+' '+expected).split()}
assert required == names, (required, names)
assert len({s['version'] for s in specs}) == 1
assert [s['name'] for s in specs if s.get('resource_bundles')] == ['HYUIDesign']
project = (pods/'Pods.xcodeproj/project.pbxproj').read_text()
assert project.count('HYUIConfig.json in Resources */ =') == 1
assert 'Gallery.swift in Sources' not in project
for s in specs:
    for source in Path('Sources',s['name']).glob('*.swift'):
        assert source.name+' in Sources' in project, source
        for dep in re.findall(r'import (HYUI\w+)',source.read_text()):
            assert dep in s.get('dependencies', {}), (source,dep)
print(selection, '→', ', '.join(sorted(names)))
PY
}
# 分别覆盖子库独立安装、多个组件组合以及总库全量安装。
verify Toast ''
verify Button ''
verify Input ''
verify Navigation Presentation
verify Alert Overlay
verify Sheet 'Overlay Presentation'
verify 'Toast Button' ''
verify Kit 'Toast Button Input Navigation Alert Sheet Overlay Presentation'
(cd Example/CocoaPods && pod install --deployment --silent)
