# frozen_string_literal: true

require 'find'
require 'shellwords'

begin
  require 'xcodeproj'
rescue LoadError
  pod = ENV.fetch('PATH').split(File::PATH_SEPARATOR)
           .map { |directory| File.join(directory, 'pod') }
           .find { |path| File.file?(path) && File.executable?(path) }
  gem_home = File.join(File.dirname(File.realpath(pod)), '..', 'libexec') if pod
  abort '缺少 xcodeproj。请用当前 Ruby 安装 gem install xcodeproj 后重试。' unless
    gem_home && File.directory?(File.join(gem_home, 'gems'))

  Gem.paths = { 'GEM_HOME' => Gem.dir, 'GEM_PATH' => (Gem.path + [gem_home]).join(File::PATH_SEPARATOR) }
  require 'xcodeproj'
end

SDK_NAME = 'FLSIPStartupGate'
FRAMEWORK_NAME = "#{SDK_NAME}.xcframework"
SLICE_SETTING = 'FLSIPSTARTUPGATE_STATIC_SLICE'
PLATFORM_SLICES = { 'iphoneos' => 'ios-arm64', 'iphonesimulator' => 'ios-arm64_x86_64-simulator' }.freeze
LINK_PATH = "$(PROJECT_DIR)/Vendor/#{FRAMEWORK_NAME}/$(#{SLICE_SETTING})/#{SDK_NAME}.framework/#{SDK_NAME}"

def setting_keys(settings, name)
  [name] + settings.keys.select { |key| key.start_with?("#{name}[") }
end

def remove_installer_linker_flags(flags)
  sdk_paths = [LINK_PATH, %("#{LINK_PATH}")]
  if flags.is_a?(Array)
    remaining = flags.dup
    while (index = remaining.each_index.find { |item| remaining[item] == '-force_load' && sdk_paths.include?(remaining[item + 1]) })
      remaining.slice!(index, 2)
    end
    remaining
  else
    paths = Regexp.union(sdk_paths)
    remaining = flags.gsub(/(?:\A|[ \t]+)-force_load[ \t]+#{paths}(?=\s|\z)/, '')
    remaining == flags ? flags : remaining.strip
  end
end

def read_input(prompt)
  print prompt
  $stdout.flush
  input = $stdin.gets
  abort '操作已取消，项目未修改。' unless input

  input.strip
end

def select_item(title, items)
  puts title
  items.each_with_index { |item, index| puts "  #{index + 1}. #{yield(item)}" }
  loop do
    input = read_input('请输入编号（0 取消）: ')
    abort '操作已取消，项目未修改。' if input == '0'
    return items[input.to_i - 1] if input.match?(/\A[1-9][0-9]*\z/) && input.to_i <= items.size

    puts "请输入 1 到 #{items.size} 之间的编号。"
  end
end

def each_project_file(root)
  Find.find(root) do |path|
    next if path == root
    unless File.directory?(path) && !File.symlink?(path)
      yield path if path.end_with?('.xcconfig') && File.file?(path)
      next
    end

    name = File.basename(path)
    if name.end_with?('.xcodeproj')
      definition = File.join(path, 'project.pbxproj')
      yield definition if File.file?(definition)
      Find.prune
    end
    if name.start_with?('.') ||
       %w[Pods Carthage Vendor DerivedData build node_modules].include?(name) ||
       name.end_with?('.xcframework', '.framework', '.xcarchive', '.xcworkspace')
      Find.prune
    end
  end
end

def project_paths(root)
  return [root] if File.file?(File.join(root, 'project.pbxproj')) && root.end_with?('.xcodeproj')
  abort "请输入项目目录或 .xcodeproj 路径: #{root}" unless File.directory?(root)

  paths = []
  each_project_file(root) do |path|
    paths << File.dirname(path) if File.basename(path) == 'project.pbxproj'
  end
  paths.sort
end

def select_project_and_target(options)
  input = options[:project] || read_input("请输入宿主项目目录或 .xcodeproj 路径（回车使用当前目录）:\n> ")
  input = '.' if input.empty?
  unless File.exist?(File.expand_path(input))
    words = Shellwords.split(input)
    input = words.first if words.size == 1
  end
  root = File.realpath(File.expand_path(input))
  paths = project_paths(root)
  abort "未找到 Xcode 工程: #{root}" if paths.empty?

  project_path = if options[:target] && paths == [root]
                   root
                 else
                   select_item('请选择 Xcode 工程', paths) { |path| path.delete_prefix("#{root}/") }
                 end
  project = Xcodeproj::Project.open(project_path)
  targets = project.targets.select do |item|
    item.respond_to?(:product_type) && item.product_type == 'com.apple.product-type.application' &&
      [nil, :ios].include?(item.platform_name)
  end.sort_by(&:name)
  abort "工程中没有 iOS App target: #{project_path}" if targets.empty?

  target = if options[:target]
             targets.find { |item| item.name == options[:target] } ||
               abort("找不到 iOS App target: #{options[:target]}")
           else
             select_item('请选择 App target', targets, &:name)
           end
  [project, target]
end
