Pod::Spec.new do |s|
  s.name = 'HYUIGridView'
  s.version = '0.2.0'
  s.summary = 'HYUIKit Virtual grid for iOS and Mac Catalyst.'
  s.homepage = 'https://github.com/huboceanLi/HYUIKit'
  s.license = { :type => 'Proprietary', :text => 'For internal use only.' }
  s.author = 'HYUIKit Team'
  s.source = { :git => 'https://github.com/huboceanLi/HYUIKit.git', :tag => s.version.to_s }
  s.ios.deployment_target = '15.0'
  s.swift_version = '5.0'
  s.static_framework = true
  s.pod_target_xcconfig = { 'SUPPORTS_MACCATALYST' => 'YES', 'DEFINES_MODULE' => 'YES' }
  s.source_files = 'Sources/HYUIGridView/**/*.swift'
  s.frameworks = 'UIKit'
  s.dependency 'HYAsyncDisplayKit', '0.3.9'
  s.dependency 'HYUIScrollCore', s.version.to_s

  s.test_spec 'Tests' do |tests|
    tests.source_files = 'Tests/HYUIGridViewTests/**/*.swift'
    tests.requires_app_host = true
  end
end
