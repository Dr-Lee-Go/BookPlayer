#!/usr/bin/env ruby
# 把 overlay 里的新源码挂到 Xcode 工程（BookPlayer target），并注入标签页调用。
# 在 checkout 出来的 tag 5.9.1 源码根目录下执行。

require 'xcodeproj'

PROJECT = 'BookPlayer.xcodeproj'
abort('project not found') unless Dir.exist?(PROJECT)

project = Xcodeproj::Project.open(PROJECT)
target = project.targets.find { |t| t.name == 'BookPlayer' }
abort('BookPlayer target not found') unless target

parent = project.main_group['BookPlayer'] || project.main_group.new_group('BookPlayer', 'BookPlayer')
group = parent['OnlineSources'] || parent.new_group('OnlineSources', 'OnlineSources')

sources = Dir.glob('BookPlayer/OnlineSources/**/*.swift').sort
abort('no overlay sources found') if sources.empty?

sources.each do |path|
  name = File.basename(path)
  ref = group.files.find { |f| f.path == name }
  if ref.nil?
    ref = group.new_reference(name)
    ref.last_known_file_type = 'sourcecode.swift'
  end
  already = target.source_build_phase.files_references.any? { |r| r.real_path.to_s == File.expand_path(path) }
  target.source_build_phase.add_file_reference(ref, true) unless already
end

project.save
puts "attached #{sources.size} source file(s) to BookPlayer target"

main = 'BookPlayer/Coordinators/MainCoordinator.swift'
abort('MainCoordinator not found') unless File.exist?(main)
src = File.read(main)

if src.include?('installOnlineSourcesTab(on:')
  puts 'MainCoordinator already patched'
else
  needle = "    navigationController.present(tabBarController, animated: false)\n"
  abort('insertion point not found in MainCoordinator') unless src.include?(needle)
  src = src.sub(needle, "    installOnlineSourcesTab(on: tabBarController)\n" + needle)
  File.write(main, src)
  puts 'MainCoordinator patched'
end
