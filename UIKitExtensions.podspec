kit = Pod::Specification.from_file(File.join(__dir__, 'HYUIKit.podspec'))

Pod::Spec.new do |s|
  s.name = 'UIKitExtensions'
  s.version = kit.version.to_s
  s.summary = 'HYUIKit extensions for iOS and Mac Catalyst.'
  s.homepage = kit.homepage
  s.license = kit.license
  s.authors = kit.authors
  s.source = kit.source
  s.ios.deployment_target = '15.0'
  s.swift_version = '5.0'
  s.static_framework = true
  s.pod_target_xcconfig = { 'SUPPORTS_MACCATALYST' => 'YES', 'DEFINES_MODULE' => 'YES' }
  s.source_files = 'Sources/UIKitExtensions/**/*.swift'
  s.frameworks = 'UIKit'
end
