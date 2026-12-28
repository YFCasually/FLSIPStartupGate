#!/usr/bin/env ruby
# frozen_string_literal: true

require 'fileutils'
require 'optparse'
require 'tmpdir'
require_relative 'project-selection'

def append_setting(settings, key, values)
  existing = settings.fetch(key, ['$(inherited)'])
  additions = values.reject { |value| existing.include?(value) }
  settings[key] = if existing.is_a?(Array)
                    existing + additions
                  else
                    ([existing] + additions.map { |value| %("#{value}") }).join(' ')
                  end
end

begin
  options = {}
  parser = OptionParser.new do |arguments|
    arguments.banner = '用法: install-static-xcframework.rb [--project PATH] [--target NAME] [--xcframework PATH]'
    arguments.on('--project PATH', '宿主 .xcodeproj') { |value| options[:project] = value }
    arguments.on('--target NAME', 'App target 名称') { |value| options[:target] = value }
    arguments.on('--xcframework PATH', '静态 XCFramework，默认使用脚本同目录的包') { |value| options[:framework] = value }
  end
  parser.parse!
  abort parser.to_s unless ARGV.empty?

  project, target = select_project_and_target(options)
  project_path = project.path.to_s

  source = File.realpath(options[:framework] || File.join(__dir__, FRAMEWORK_NAME))
  abort "请指定已解压的 #{FRAMEWORK_NAME}。" unless File.basename(source) == FRAMEWORK_NAME
  PLATFORM_SLICES.each_value do |slice|
    binary = File.join(source, slice, "#{SDK_NAME}.framework", SDK_NAME)
    unless File.file?(binary) && IO.popen(['file', '-b', binary], &:read).include?('ar archive')
      abort "静态切片无效: #{binary}"
    end
  end

  configuration = target.build_configurations.find { |item| item.name == 'Debug' }
  abort '该 App target 缺少 Debug 构建配置。' unless configuration
  Dir.glob(File.join(project_path, '**', '*.xcscheme')).each do |path|
    scheme = Xcodeproj::XCScheme.new(path)
    abort "请先将 Archive 配置改为 Release: #{path}" if scheme.archive_action&.build_configuration == configuration.name
  end

  linked_package = target.package_product_dependencies.any? { |product| product.product_name == SDK_NAME }
  existing_file = target.build_phases.any? do |phase|
    phase.files.any? { |entry| entry.file_ref&.path.to_s.match?(/FLSIPStartupGate\.(?:xcframework|framework|a)(?:\z|\/)/) }
  end
  abort '目标已通过 SPM 或 Build Phases 接入 SDK。请先移除原接入，避免 Release 链接 SDK。' if linked_package || existing_file

  installed = false
  target.build_configurations.each do |item|
    settings = item.build_settings
    setting_keys(settings, 'OTHER_LDFLAGS').each do |key|
      flags = settings[key]
      next unless flags

      remaining = item == configuration ? remove_installer_linker_flags(flags) : flags
      abort "检测到已有 SDK 链接参数，请先移除: #{item.name}" if Array(remaining).join(' ').include?(SDK_NAME)

      installed ||= remaining != flags
    end
  end

  settings = configuration.build_settings
  original_settings = settings.dup
  PLATFORM_SLICES.each { |platform, slice| settings["#{SLICE_SETTING}[sdk=#{platform}*]"] = slice }
  setting_keys(settings, 'OTHER_LDFLAGS').each do |key|
    flags = settings[key]
    next if flags && remove_installer_linker_flags(flags) != flags

    settings[key] = if flags.is_a?(Array)
                      flags + ['-force_load', LINK_PATH]
                    else
                      %(#{settings.fetch(key, '$(inherited)')} -force_load "#{LINK_PATH}")
                    end
  end
  # These paths also support App targets that contain only Objective-C sources.
  setting_keys(settings, 'LIBRARY_SEARCH_PATHS').each do |key|
    append_setting(settings, key, [
                     '$(DEVELOPER_DIR)/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/$(PLATFORM_NAME)',
                     '$(SDKROOT)/usr/lib/swift'
                   ])
  end

  vendor = File.join(File.dirname(project_path), 'Vendor')
  destination = File.join(vendor, FRAMEWORK_NAME)
  settings_changed = settings != original_settings
  same_package = File.identical?(source, destination)
  if same_package
    project.save if settings_changed
  else
    FileUtils.mkdir_p(vendor)
    Dir.mktmpdir('.fls-ip-install-', vendor) do |temporary|
      staged = File.join(temporary, FRAMEWORK_NAME)
      backup = File.join(temporary, 'previous')
      FileUtils.cp_r(source, staged)
      File.rename(destination, backup) if File.exist?(destination) || File.symlink?(destination)
      begin
        File.rename(staged, destination)
        project.save if settings_changed
      rescue StandardError
        FileUtils.rm_rf(destination)
        File.rename(backup, destination) if File.exist?(backup) || File.symlink?(backup)
        raise
      end
    end
  end
  if installed
    puts "检测到 #{target.name} / #{configuration.name} 已部署。"
    puts(same_package ? '静态包已在目标路径。' : '已替换更新静态包。')
    puts '已补齐 Debug 链接配置。' if settings_changed
  else
    puts "已部署 #{target.name} / #{configuration.name}。"
  end
  puts "静态包: #{destination}"
rescue StandardError => error
  abort error.message
end
