//
//  PluginStore.swift
//  BookPlayer
//
//  插件包安装（zip / .jdr）、枚举、删除、执行、自检
//

import Combine
import Foundation
import ZipArchive

final class PluginStore: ObservableObject {
  @Published private(set) var plugins: [InstalledPlugin] = []
  @Published var lastError: String?
  @Published private(set) var isSelfTesting = false
  @Published var selfTestReport: String?

  private var engines: [String: PluginEngine] = [:]
  private let workQueue = DispatchQueue(label: "os.plugin.store", qos: .userInitiated)

  init() {
    seedBuiltinIfNeeded()
    reload()
    PluginLog.shared.add("插件目录：\(OSPaths.plugins.path)")
    PluginLog.shared.add("已识别插件：\(plugins.map { $0.manifest.name })")
  }

  // MARK: - 枚举

  func reload() {
    var found: [InstalledPlugin] = []
    let fm = FileManager.default
    let root = OSPaths.plugins

    if let entries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
      for entry in entries {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: entry.path, isDirectory: &isDir), isDir.boolValue else { continue }
        guard let manifest = Self.readManifest(in: entry) else {
          PluginLog.shared.add("跳过 \(entry.lastPathComponent)：缺 manifest.json")
          continue
        }
        let plugin = InstalledPlugin(manifest: manifest, directory: entry)
        guard plugin.entryExists else {
          PluginLog.shared.add("跳过 \(manifest.name)：入口 \(manifest.entryFile) 不存在")
          continue
        }
        found.append(plugin)
      }
    }

    plugins = found.sorted { $0.manifest.name.localizedStandardCompare($1.manifest.name) == .orderedAscending }
  }

  private static func readManifest(in directory: URL) -> PluginManifest? {
    let url = directory.appendingPathComponent("manifest.json")
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(PluginManifest.self, from: data)
  }

  // MARK: - 安装 / 删除

  func install(localFile url: URL) throws {
    try install(zipURL: url)
  }

  func install(remoteURL url: URL) throws {
    PluginLog.shared.add("下载插件包：\(url.absoluteString)")
    let data = try Data(contentsOf: url)
    let temp = OSPaths.cache.appendingPathComponent("remote-\(UUID().uuidString).jdr")
    try data.write(to: temp)
    defer { try? FileManager.default.removeItem(at: temp) }
    try install(zipURL: temp)
  }

  private func install(zipURL: URL) throws {
    let staging = OSPaths.cache.appendingPathComponent("staging-\(UUID().uuidString)", isDirectory: true)
    OSPaths.ensure(staging)
    defer { try? FileManager.default.removeItem(at: staging) }

    let unzipped = SSZipArchive.unzipFile(atPath: zipURL.path, toDestination: staging.path)
    guard unzipped else {
      PluginLog.shared.add("解压失败：\(zipURL.lastPathComponent)")
      throw PluginError.invalidManifest("解压失败，确认是有效的 zip/.jdr 包")
    }

    var packageRoot = staging
    if Self.readManifest(in: packageRoot) == nil {
      let entries = (try? FileManager.default.contentsOfDirectory(at: staging, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
      for entry in entries {
        if (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
           Self.readManifest(in: entry) != nil {
          packageRoot = entry
          break
        }
      }
    }

    guard let manifest = Self.readManifest(in: packageRoot) else {
      throw PluginError.manifestMissing
    }

    let destination = OSPaths.plugins.appendingPathComponent(OSPaths.sanitize(manifest.id), isDirectory: true)
    if FileManager.default.fileExists(atPath: destination.path) {
      try FileManager.default.removeItem(at: destination)
    }
    try FileManager.default.copyItem(at: packageRoot, to: destination)

    engines[manifest.id] = nil
    reload()
    PluginLog.shared.add("安装成功：\(manifest.name)（\(manifest.entryFile)）")
  }

  func remove(_ plugin: InstalledPlugin) {
    try? FileManager.default.removeItem(at: plugin.directory)
    engines[plugin.id] = nil
    PluginLog.shared.add("已删除插件：\(plugin.manifest.name)")
    reload()
  }

  // MARK: - 执行

  func search(plugin: InstalledPlugin, keyword: String, completion: @escaping (Result<[PluginSearchItem], Error>) -> Void) {
    run(plugin: plugin) { engine in
      try engine.search(keyword: keyword)
    } completion: { result in
      completion(result)
    }
  }

  func tracks(plugin: InstalledPlugin, itemID: String, completion: @escaping (Result<[PluginTrack], Error>) -> Void) {
    run(plugin: plugin) { engine in
      try engine.tracks(id: itemID)
    } completion: { result in
      completion(result)
    }
  }

  /// 自检：搜索 → 目录 → 首条地址，把每一步真实结果写进报告
  func selfTest(plugin: InstalledPlugin, keyword: String = "", completion: @escaping (String) -> Void) {
    isSelfTesting = true
    var lines: [String] = ["== 自检：\(plugin.manifest.name) ==",
                           "入口：\(plugin.entryURL.lastPathComponent)（\(plugin.entryExists ? "存在" : "缺失")）"]

    workQueue.async { [weak self] in
      guard let self = self else { return }
      do {
        let engine = try self.engine(for: plugin)
        lines.append("① 引擎加载成功")

        let items = try engine.search(keyword: keyword)
        lines.append("② search(\"\(keyword)\") → \(items.count) 条")
        if let first = items.first {
          lines.append("   示例：\(first.title) / \(first.author)")
          do {
            let tracks = try engine.tracks(id: first.id)
            lines.append("③ tracks(\"\(first.id)\") → \(tracks.count) 条音轨")
            if let track = tracks.first {
              lines.append("   首条：\(track.title)")
              lines.append("   地址：\(String(track.url.prefix(140)))")
            } else {
              lines.append("   ⚠️ 没有可用音轨")
            }
          } catch {
            lines.append("③ tracks 失败：\(error.localizedDescription)")
          }
        } else {
          lines.append("   ⚠️ 搜索没有结果（可换关键词再试）")
        }
      } catch {
        lines.append("✗ 失败：\(error.localizedDescription)")
      }

      let report = lines.joined(separator: "\n")
      PluginLog.shared.add(report)
      DispatchQueue.main.async {
        self.isSelfTesting = false
        self.selfTestReport = report
        completion(report)
      }
    }
  }

  private func run<T>(plugin: InstalledPlugin,
                      work: @escaping (PluginEngine) throws -> T,
                      completion: @escaping (Result<T, Error>) -> Void) {
    workQueue.async { [weak self] in
      guard let self = self else { return }
      do {
        let engine = try self.engine(for: plugin)
        let value = try work(engine)
        DispatchQueue.main.async { completion(.success(value)) }
      } catch {
        PluginLog.shared.add("执行失败 \(plugin.manifest.name)：\(error.localizedDescription)")
        DispatchQueue.main.async { completion(.failure(error)) }
      }
    }
  }

  private func engine(for plugin: InstalledPlugin) throws -> PluginEngine {
    if let cached = engines[plugin.id] { return cached }
    guard let script = try? String(contentsOf: plugin.entryURL, encoding: .utf8) else {
      throw PluginError.entryMissing
    }
    let engine = try PluginEngine(
      manifest: plugin.manifest,
      script: script,
      dataDirectory: plugin.dataDirectory
    ) { message in
      PluginLog.shared.add("[\(plugin.manifest.name)] \(message)")
    }
    engines[plugin.id] = engine
    return engine
  }

  // MARK: - 内置示例源

  private func seedBuiltinIfNeeded() {
    let flagKey = "os.plugin.builtin.seeded.v2"
    guard !UserDefaults.standard.bool(forKey: flagKey) else { return }
    UserDefaults.standard.set(true, forKey: flagKey)

    let directory = OSPaths.plugins.appendingPathComponent("demo-local", isDirectory: true)
    if FileManager.default.fileExists(atPath: directory.path) {
      try? FileManager.default.removeItem(at: directory)
    }
    OSPaths.ensure(directory)

    let manifest = """
    {
      "id": "demo-local",
      "name": "示例源（离线演示）",
      "version": "1.0.1",
      "author": "BookPlayer OnlineSources",
      "entry": "main.js",
      "description": "不联网的示例书源，用来验证插件引擎、章节解析与下载导入链路。",
      "login": false,
      "capabilities": ["search", "tracks"]
    }
    """
    try? manifest.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
    try? Self.demoScript.write(to: directory.appendingPathComponent("main.js"), atomically: true, encoding: .utf8)
    PluginLog.shared.add("已写入内置示例源 demo-local")
  }

  private static let demoScript = """
  // 示例书源：完全离线，只验证链路
  var LIBRARY = [
    { id: 'demo-1', title: '示例·短音频一', author: '演示作者', description: '3 秒测试音频' },
    { id: 'demo-2', title: '示例·短音频二', author: '演示作者', description: '3 秒测试音频' }
  ];

  function search(keyword) {
    var kw = String(keyword || '').trim();
    log('demo search: ' + kw);
    if (!kw) { return LIBRARY; }
    return LIBRARY.filter(function (item) {
      return item.title.indexOf(kw) >= 0 || item.author.indexOf(kw) >= 0;
    });
  }

  function tracks(id) {
    log('demo tracks: ' + id);
    return [
      { title: '01 测试音频', url: 'https://download.samplelib.com/mp3/sample-3s.mp3' }
    ];
  }
  """
}
