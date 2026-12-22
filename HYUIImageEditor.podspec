Pod::Spec.new do |s|
  s.name = 'HYUIImageEditor'
  s.version = '0.2.0'
  s.summary = 'HYUIKit ImageEditor module for iOS and Mac Catalyst.'
  s.homepage = 'https://github.com/huboceanLi/HYUIKit'
  s.license = { :type => 'GPL-2.0-or-later (Telegram components)', :file => 'Sources/HYUIImageEditor/Licenses/GPL-2.0.txt' }
  s.author = 'HYUIKit Team'
  s.source = { :git => 'https://github.com/huboceanLi/HYUIKit.git', :tag => s.version.to_s }
  s.ios.deployment_target = '15.0'
  s.swift_version = '5.0'
  s.static_framework = true
  s.pod_target_xcconfig = { 'SUPPORTS_MACCATALYST' => 'YES', 'DEFINES_MODULE' => 'YES' }
  s.source_files = 'Sources/HYUIImageEditor/**/*.swift'
  s.resource_bundles = { 'HYUIImageEditorResources' => ['Sources/HYUIImageEditor/Resources/Editor.xcassets'] }
  s.preserve_paths = 'Sources/HYUIImageEditor/Licenses/*'
  s.frameworks = 'UIKit', 'CoreImage'
  s.dependency 'HYUIDesign', s.version.to_s
end
