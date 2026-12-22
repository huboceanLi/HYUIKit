kit = Pod::Specification.from_file(File.join(__dir__, 'HYUIKit.podspec'))

Pod::Spec.new do |s|
  s.name = 'HYUILocalization'
  s.version = kit.version.to_s
  s.summary = 'Host-configured language selection and localization for iOS and Mac Catalyst.'
  s.homepage = kit.homepage
  s.license = kit.license
  s.authors = kit.authors
  s.source = kit.source
  s.ios.deployment_target = '15.0'
  s.swift_version = '5.0'
  s.static_framework = true
  s.pod_target_xcconfig = {
    'SUPPORTS_MACCATALYST' => 'YES',
    'DEFINES_MODULE' => 'YES',
    'APPLICATION_EXTENSION_API_ONLY' => 'YES'
  }
  s.source_files = 'Sources/HYUILocalization/**/*.swift'
  s.frameworks = 'Foundation', 'UIKit'

  s.test_spec 'Tests' do |tests|
    tests.source_files = 'Tests/HYUILocalizationTests/**/*.swift'
  end
end
