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
