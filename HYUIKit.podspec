Pod::Spec.new do |s|
  s.name = 'HYUIKit'
  s.version = '0.2.0'
  s.summary = 'HYUIKit Kit module for iOS and Mac Catalyst.'
  s.homepage = 'https://github.com/huboceanLi/HYUIKit'
  s.license = { :type => 'Proprietary', :text => 'For internal use only.' }
  s.author = 'HYUIKit Team'
  s.source = { :git => 'https://github.com/huboceanLi/HYUIKit.git', :tag => s.version.to_s }
  s.ios.deployment_target = '15.0'
  s.swift_version = '5.0'
  s.static_framework = true
  s.pod_target_xcconfig = { 'SUPPORTS_MACCATALYST' => 'YES', 'DEFINES_MODULE' => 'YES' }
  # 只在默认安装时引入标准组件。选装列表不继承这些依赖。
  s.default_subspecs = 'Design', 'Badge', 'Button', 'Input', 'Keyboard', 'Toast', 'Navigation', 'Alert', 'Sheet', 'Extensions'
  s.subspec 'TransitionKit' do |part|
    part.source_files = 'Sources/HYUIKit/Subspecs/ExportTransitionKit.swift'
    part.dependency 'TransitionKit', s.version.to_s
  end
  s.subspec 'Extensions' do |part|
    part.source_files = 'Sources/HYUIKit/Subspecs/ExportExtensions.swift'
    part.dependency 'UIKitExtensions', s.version.to_s
  end
  %w[Core Design Badge Button Input Keyboard Toast Navigation Alert Sheet ListView GridView Storage TabBar MediaPicker ImageEditor Layout Image Row StateView Progress HUD SearchBar RichText ContextMenu Pager].each do |component|
    s.subspec component do |part|
      part.source_files = "Sources/HYUIKit/Subspecs/Export#{component}.swift"
      part.dependency "HYUI#{component}", s.version.to_s
    end
  end
end
