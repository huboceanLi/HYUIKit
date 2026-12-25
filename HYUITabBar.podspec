Pod::Spec.new do |s|
  s.name = 'HYUITabBar'
  s.version = '0.2.0'
  s.summary = 'HYUIKit TabBar module for iOS and Mac Catalyst.'
  s.homepage = 'https://github.com/huboceanLi/HYUIKit'
  s.license = { :type => 'Proprietary', :text => 'For internal use only.' }
  s.author = 'HYUIKit Team'
  s.source = { :git => 'https://github.com/huboceanLi/HYUIKit.git', :tag => s.version.to_s }
  s.ios.deployment_target = '15.0'
  s.swift_version = '5.0'
  s.static_framework = true
  s.pod_target_xcconfig = { 'SUPPORTS_MACCATALYST' => 'YES', 'DEFINES_MODULE' => 'YES' }
  s.source_files = 'Sources/HYUITabBar/**/*.swift'
  s.frameworks = 'UIKit'
  s.dependency 'lottie-ios', '4.6.1'
  s.dependency 'HYUIBadge', s.version.to_s
  s.dependency 'HYUINavigation', s.version.to_s
  s.dependency 'HYUIDesign', s.version.to_s
end
