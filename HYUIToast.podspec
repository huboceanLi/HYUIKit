Pod::Spec.new do |s|
  s.name = 'HYUIToast'
  s.version = '0.2.0'
  s.summary = 'HYUIKit Toast module for iOS and Mac Catalyst.'
  s.homepage = 'https://github.com/huboceanLi/HYUIKit'
  s.license = { :type => 'Proprietary', :text => 'For internal use only.' }
  s.author = 'HYUIKit Team'
  s.source = { :git => 'https://github.com/huboceanLi/HYUIKit.git', :tag => s.version.to_s }
  s.ios.deployment_target = '15.0'
  s.swift_version = '5.0'
  s.static_framework = true
  s.pod_target_xcconfig = { 'SUPPORTS_MACCATALYST' => 'YES', 'DEFINES_MODULE' => 'YES' }
  s.frameworks = 'UIKit'
  s.default_subspecs = 'Base'
  s.subspec 'Base' do |base|
    base.source_files = 'Sources/HYUIToast/**/*.swift'
  end
  s.subspec 'Lottie' do |animation|
    animation.dependency 'HYUIToast/Base', s.version.to_s
    animation.resource_bundles = { 'HYUIToastResources' => ['Sources/HYUIToast/Resources/*.json'] }
    animation.dependency 'lottie-ios', '~> 4.6.1'
    animation.pod_target_xcconfig = { 'SWIFT_ACTIVE_COMPILATION_CONDITIONS' => '$(inherited) HY_TOAST_LOTTIE' }
  end
  s.dependency 'HYUIDesign', s.version.to_s
end
