#!/usr/bin/env ruby
# frozen_string_literal: true

require 'fileutils'
require 'optparse'
require_relative 'project-selection'

def remove_target_settings(settings)
  changed = false
  setting_keys(settings, 'OTHER_LDFLAGS').each do |key|
    flags = settings[key]
    next unless flags

    remaining = remove_installer_linker_flags(flags)
    next if flags == remaining

    settings[key] = remaining
    changed = true
  end
  return false unless changed

  still_uses_slice = setting_keys(settings, 'OTHER_LDFLAGS').any? do |key|
    Array(settings[key]).any? { |flag| flag.include?(SLICE_SETTING) }
  end
  unless still_uses_slice
    PLATFORM_SLICES.each do |platform, slice|
      key = "#{SLICE_SETTING}[sdk=#{platform}*]"
      settings.delete(key) if settings[key] == slice
    end
  end
  true
end

begin
  options = {}
  parser = OptionParser.new do |arguments|
    arguments.banner = '用法: remove-static-xcframework.rb [--project PATH] [--target NAME] [--keep-files]'
    arguments.on('--project PATH', '宿主 .xcodeproj') { |value| options[:project] = value }
    arguments.on('--target NAME', 'App target 名称') { |value| options[:target] = value }
    arguments.on('--keep-files', '保留 Vendor 中的静态包') { options[:keep_files] = true }
  end
  parser.parse!
  abort parser.to_s unless ARGV.empty?

  project, target = select_project_and_target(options)
  configuration = target.build_configurations.find { |item| item.name == 'Debug' }
  unless configuration && remove_target_settings(configuration.build_settings)
    puts "#{target.name} 未发现一键安装脚本添加的 Debug 链接配置。"
    exit
  end

  project.save
  puts "已移除 #{target.name} / Debug 的静态 SDK 链接配置。"

  root = File.dirname(project.path.to_s)
  vendor = File.join(root, 'Vendor')
  destination = File.join(vendor, FRAMEWORK_NAME)
  exit unless File.exist?(destination) || File.symlink?(destination)

  keep_files = options[:keep_files] || File.symlink?(vendor) || File.symlink?(destination)
  unless keep_files
    each_project_file(root) do |path|
      next unless File.binread(path).match?(/#{Regexp.escape(SDK_NAME)}\.(?:xcframework|framework|a\b)|#{SLICE_SETTING}/)

      keep_files = true
      break
    end
  end
  if keep_files
    puts "已保留静态包：#{destination}"
  else
    FileUtils.rm_r(destination, secure: true)
    puts "已删除静态包：#{destination}"
  end
rescue StandardError => error
  abort error.message
end
