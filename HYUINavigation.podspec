Pod::Spec.new do |s|
  s.name = 'HYUINavigation'
  s.version = '0.2.0'
  s.summary = 'HYUIKit Navigation module for iOS and Mac Catalyst.'
  s.homepage = 'https://github.com/huboceanLi/HYUIKit'
  s.license = { :type => 'Proprietary', :text => 'For internal use only.' }
  s.author = 'HYUIKit Team'
  s.source = { :git => 'https://github.com/huboceanLi/HYUIKit.git', :tag => s.version.to_s }
  s.ios.deployment_target = '15.0'
  s.swift_version = '5.0'
  s.static_framework = true
  s.pod_target_xcconfig = { 'SUPPORTS_MACCATALYST' => 'YES', 'DEFINES_MODULE' => 'YES' }
  s.source_files = 'Sources/HYUINavigation/**/*.swift'
  s.frameworks = 'UIKit'
  s.resource_bundles = { 'HYUINavigationResources' => ['Sources/HYUINavigation/Resources/*.png'] }
  s.dependency 'HYUIDesign', s.version.to_s
  s.dependency 'HYUIPresentation', s.version.to_s
end
