Pod::Spec.new do |s|
  s.name = 'HYUIMediaPicker'
  s.version = '0.2.0'
  s.summary = 'HYUIKit MediaPicker module for iOS and Mac Catalyst.'
  s.homepage = 'https://github.com/huboceanLi/HYUIKit'
  s.license = { :type => 'GPL-2.0-or-later (Telegram components)', :file => 'Sources/HYUIMediaPicker/Licenses/GPL-2.0.txt' }
  s.author = 'HYUIKit Team'
  s.source = { :git => 'https://github.com/huboceanLi/HYUIKit.git', :tag => s.version.to_s }
  s.ios.deployment_target = '15.0'
  s.swift_version = '5.0'
  s.static_framework = true
  s.pod_target_xcconfig = { 'SUPPORTS_MACCATALYST' => 'YES', 'DEFINES_MODULE' => 'YES' }
  s.source_files = 'Sources/HYUIMediaPicker/**/*.swift'
  s.preserve_paths = 'Sources/HYUIMediaPicker/Licenses/*'
  s.frameworks = 'UIKit', 'Photos', 'PhotosUI'
  s.dependency 'HYUIDesign', s.version.to_s
  s.dependency 'HYUIImageEditor', s.version.to_s
end
