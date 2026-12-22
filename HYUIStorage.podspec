kit = Pod::Specification.from_file(File.join(__dir__, 'HYUIKit.podspec'))

Pod::Spec.new do |s|
  s.name = 'HYUIStorage'
  s.version = kit.version.to_s
  s.summary = 'Foundation-based sandbox and media storage for iOS and Mac Catalyst.'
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
  s.source_files = 'Sources/HYUIStorage/**/*.swift'
  s.frameworks = 'Foundation'

  s.test_spec 'Tests' do |tests|
    tests.source_files = 'Tests/HYUIStorageTests/**/*.swift'
  end
end
