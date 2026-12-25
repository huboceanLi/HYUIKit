Pod::Spec.new do |s|
  s.name = 'HYUIListView'
  s.version = '0.2.0'
  s.summary = 'HYUIKit Virtual list for iOS and Mac Catalyst.'
  s.homepage = 'https://github.com/huboceanLi/HYUIKit'
  s.license = { :type => 'Proprietary', :text => 'For internal use only.' }
  s.author = 'HYUIKit Team'
  s.source = { :git => 'https://github.com/huboceanLi/HYUIKit.git', :tag => s.version.to_s }
  s.ios.deployment_target = '15.0'
  s.swift_version = '5.0'
  s.static_framework = true
  s.pod_target_xcconfig = { 'SUPPORTS_MACCATALYST' => 'YES', 'DEFINES_MODULE' => 'YES' }
  s.source_files = 'Sources/HYUIListView/**/*.swift'
  s.frameworks = 'UIKit'
  s.dependency 'HYUIScrollCore', s.version.to_s
  s.dependency 'HYAsyncDisplayKit', '0.3.9'
  s.dependency 'HYSwiftSignalKit', '0.1.2'
  s.dependency 'HYUIKitRuntimeUtils', '1.0.6'

  s.test_spec 'Tests' do |tests|
    tests.source_files = 'Tests/HYUIListViewTests/**/*.swift'
    tests.requires_app_host = true
  end
end
