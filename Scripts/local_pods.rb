# 未发布的本地 Pod 需要逐个声明 :path。依赖关系直接读 podspec，避免重复维护。
require 'pathname'

# 在同一个 target 中一次传入需要的库名。路径按宿主 Podfile 所在目录计算，支持库与项目平级放置。
def hyui_pods(*names)
  root = Pathname.new(__dir__).parent
  path = root.relative_path_from(Pathname.new(defined_in_file).expand_path.dirname).to_s
  installed = {}
  # 先解析依赖再声明当前 Pod。区分正在访问和已经完成，既能发现循环依赖，也能让多个组件复用同一个 Design。
  visit = lambda do |name|
    raise "Circular HYUIKit dependency: #{name}" if installed[name] == :visiting
    next if installed[name] == :done
    installed[name] = :visiting
    base = name.split('/').first
    spec = Pod::Specification.from_file(root.join("#{base}.podspec"))
    part = spec.subspec_by_name(name)
    # 本地仅接管仓库内的模块。HYUIKitRuntimeUtils 等依赖由 CocoaPods 解析。
    parts = [part] + part.subspec_dependencies.map { |dep| spec.subspec_by_name(dep.name) }
    parts.flat_map(&:dependencies).each do |dep|
      visit.call(dep.name) if root.join("#{dep.name.split('/').first}.podspec").file?
    end
    pod name, :path => path
    installed[name] = :done
  end
  names.each { |name| visit.call(name) }
end

# 在宿主的 post_install 中调用。仅提升本库使用的旧依赖，保留更高的部署要求。
def hyui_configure_pods(installer, minimum_ios: '15.0')
  minimum_version = Gem::Version.new(minimum_ios)
  dependencies = %w[HYAsyncDisplayKit HYUIKitRuntimeUtils HYSwiftSignalKit lottie-ios lottie-ios-LottiePrivacyInfo]
  installer.pods_project.targets.each do |target|
    next unless dependencies.include?(target.name)

    target.build_configurations.each do |config|
      current = config.build_settings['IPHONEOS_DEPLOYMENT_TARGET']
      next unless current && Gem::Version.correct?(current)
      next if Gem::Version.new(current) >= minimum_version

      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = minimum_ios
    end
  end
  hyui_configure_catalyst(installer)
end

# HYAsyncDisplayKit 0.3.9 在 Catalyst 下缺少 CAEAGLLayer 声明。
# 只为实际使用该类的翻译单元补头文件，宿主无需复制 Gallery 的工程配置。
def hyui_configure_catalyst(installer)
  target = installer.pods_project.targets.find { |item| item.name == 'HYAsyncDisplayKit' }
  return unless target

  source = target.source_build_phase.files.find { |file| file.file_ref.path.end_with?('ASDisplayNode.mm') }
  return unless source

  path = Pathname.new(__dir__).join('HYAsyncDisplayKitCatalyst.h').relative_path_from(installer.sandbox.root)
  header = %(-include "$(PODS_ROOT)/#{path}")
  source.settings ||= {}
  flags = source.settings['COMPILER_FLAGS']
  return if flags&.include?(header)

  source.settings['COMPILER_FLAGS'] = [flags, header].compact.join(' ')
end
