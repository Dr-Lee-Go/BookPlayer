//
//  PluginStore.swift
//  BookPlayer
//

import Combine
import Foundation
import ZipArchive

final class PluginStore: ObservableObject {
  @Published private(set) var plugins: [InstalledPlugin] = []
  @Published var lastError: String?

  private var engines: [String: PluginEngine] = [:]
  private let workQueue = DispatchQueue(label: "os.plugin.store", qos: .userInitiated)

  init() {
    seedBuiltinIfNeeded()
    reload()
  }

  func reload() {
    var found: [InstalledPlugin] = []
    let fm = FileManager.default
    let root = OSPaths.plugins

    if let entries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
      for entry in entries {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: entry.path, isDirectory: &isDir), isDir.boolValue else { continue }
        guard let manifest = Self.readManifest(in: entry) else { continue }
        let plugin = InstalledPlugin(manifest: manifest, directory: entry)
        guard plugin.entryExists else { continue }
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

  func install(localFile url: URL) throws {
    try install(zipURL: url)
  }

  func install(remoteURL url: URL) throws {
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
    guard unzipped else { throw PluginError.invalidManifest("解压失败，确认是有效的 .jdr（zip）包") }

    var packageRoot = staging
    if Self.readManifest(in: packageRoot) == nil {
      let entries = (try? FileManager.default.contentsOfDirectory(at: staging, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
      if let nested = entries.first(where: { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }),
         Self.readManifest(in: nested) != nil {
        packageRoot = nested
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

    engines.removeValue(forKey: manifest.id)
    reload()
  }

  func remove(_ plugin: InstalledPlugin) {
    try? FileManager.default.removeItem(at: plugin.directory)
    engines.removeValue(forKey: plugin.id)
    reload()
  }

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
        DispatchQueue.main.async { completion(.failure(error)) }
      }
    }
  }

  private func engine(for plugin: InstalledPlugin) throws -> PluginEngine {
    if let cached = engines[plugin.id] { return cached }
    guard let script = try? String(contentsOf: plugin.entryURL, encoding: .utf8) else {
      throw PluginError.entryMissing
    }
    let engine = try PluginEngine(manifest: plugin.manifest, script: script) { message in
      NSLog("[Plugin][%@] %@", plugin.manifest.id, message)
    }
    engines[plugin.id] = engine
    return engine
  }

  private func seedBuiltinIfNeeded() {
    let flagKey = "os.plugin.builtin.seeded"
    guard !UserDefaults.standard.bool(forKey: flagKey) else { return }
    UserDefaults.standard.set(true, forKey: flagKey)

    let directory = OSPaths.plugins.appendingPathComponent("demo-local", isDirectory: true)
    guard !FileManager.default.fileExists(atPath: directory.path) else { return }
    OSPaths.ensure(directory)

    let manifest = """
    {
      "id": "demo-local",
      "name": "示例源（离线演示）",
      "version": "1.0.0",
      "author": "OnlineSources",
      "entry": "main.js",
      "description": "不联网的示例书源，用来验证插件引擎、章节解析与下载导入链路。",
      "login": false,
      "capabilities": ["search", "tracks"]
    }
    """
    let script = Self.demoScript
    try? manifest.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
    try? script.write(to: directory.appendingPathComponent("main.js"), atomically: true, encoding: .utf8)
  }

  private static let demoScript = """
  var LIBRARY = [
    { id: 'demo-1', title: '示例·短音频一', author: '演示作者', description: '3 秒测试音频' },
    { id: 'demo-2', title: '示例·短音频二', author: '演示作者', description: '3 秒测试音频' }
  ];

  function search(keyword) {
    var kw = String(keyword || '').trim();
    if (!kw) { return LIBRARY; }
    return LIBRARY.filter(function (item) {
      return item.title.indexOf(kw) >= 0 || item.author.indexOf(kw) >= 0;
    });
  }

  function tracks(id) {
    return [
      { title: '01 测试音频', url: 'https://download.samplelib.com/mp3/sample-3s.mp3' }
    ];
  }
  """
}
