Pod::Spec.new do |s|
  s.name = 'TransitionKit'
  s.version = '0.2.0'
  s.summary = 'HYUIKit transitions and component animations for iOS and Mac Catalyst.'
  s.homepage = 'https://github.com/huboceanLi/HYUIKit'
  s.license = { :type => 'Multiple', :file => 'Sources/TransitionKit/Licenses/NOTICE.md' }
  s.author = 'HYUIKit Team'
  s.source = { :git => 'https://github.com/huboceanLi/HYUIKit.git', :tag => s.version.to_s }
  s.ios.deployment_target = '15.0'
  s.swift_version = '5.0'
  s.static_framework = true
  s.pod_target_xcconfig = { 'SUPPORTS_MACCATALYST' => 'YES', 'DEFINES_MODULE' => 'YES' }
  s.source_files = 'Sources/TransitionKit/**/*.swift'
  s.frameworks = 'UIKit', 'QuartzCore', 'CoreGraphics', 'CoreMedia', 'Accelerate', 'AVFoundation'
  s.preserve_paths = 'Sources/TransitionKit/Licenses/*'
  s.dependency 'HYAsyncDisplayKit', '0.3.9'
  s.dependency 'HYUIKitRuntimeUtils', '1.0.6'

  s.test_spec 'Tests' do |tests|
    tests.source_files = 'Tests/TransitionKitTests/**/*.swift'
    tests.requires_app_host = true
  end
end
