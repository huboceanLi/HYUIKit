Pod::Spec.new do |s|
  s.name = 'HYUIDesign'
  s.version = '0.2.0'
  s.summary = 'HYUIKit Design module for iOS and Mac Catalyst.'
  s.homepage = 'https://github.com/huboceanLi/HYUIKit'
  s.license = { :type => 'Proprietary', :text => 'For internal use only.' }
  s.author = 'HYUIKit Team'
  s.source = { :git => 'https://github.com/huboceanLi/HYUIKit.git', :tag => s.version.to_s }
  s.ios.deployment_target = '15.0'
  s.swift_version = '5.0'
  s.static_framework = true
  s.pod_target_xcconfig = { 'SUPPORTS_MACCATALYST' => 'YES', 'DEFINES_MODULE' => 'YES' }
  s.source_files = 'Sources/HYUIDesign/**/*.swift'
  s.frameworks = 'UIKit'
  s.dependency 'HYSwiftSignalKit', '0.1.2'
  s.dependency 'HYUICore', s.version.to_s
  s.resource_bundles = { 'HYUIDesignResources' => [
    'Sources/HYUIDesign/Resources/HYUIConfig.json',
    'Sources/HYUIDesign/Resources/Localizable.xcstrings'
  ] }
  # 只有独立按钮和弹层需要加载图标，组合安装时各倍率只打包一份。
  s.default_subspecs = :none
  s.subspec 'ButtonLoading' do |loading|
    loading.resource_bundles = { 'HYUIButtonLoadingResources' => ['Sources/HYUIDesign/Resources/HYButtonLoading@*x.png'] }
  end
end
