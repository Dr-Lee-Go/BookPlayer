//
//  PluginModels.swift
//  BookPlayer
//

import Foundation

struct PluginManifest: Codable, Identifiable, Hashable {
  var id: String
  var name: String
  var version: String?
  var author: String?
  var entry: String?
  var description: String?
  var website: String?
  var login: Bool?
  var capabilities: [String]?

  var entryFile: String {
    let value = (entry ?? "").trimmingCharacters(in: .whitespaces)
    return value.isEmpty ? "main.js" : value
  }

  var capabilityList: [String] {
    capabilities ?? []
  }

  var requiresLogin: Bool {
    login ?? false
  }
}

struct PluginSearchItem: Identifiable, Hashable {
  let id: String
  let title: String
  let author: String
  let cover: String
  let detail: String

  init?(json: [String: Any]) {
    guard let rawID = json["id"].map({ String(describing: $0) }), !rawID.isEmpty, rawID != "<null>" else {
      return nil
    }
    self.id = rawID
    self.title = (json["title"] as? String) ?? (json["name"] as? String) ?? rawID
    self.author = (json["author"] as? String) ?? ""
    self.cover = (json["cover"] as? String) ?? (json["pic"] as? String) ?? ""
    self.detail = (json["description"] as? String) ?? (json["desc"] as? String) ?? ""
  }
}

struct PluginTrack: Identifiable, Hashable {
  let id: String
  let title: String
  let url: String
  let headers: [String: String]

  init?(json: [String: Any], index: Int) {
    guard let rawURL = json["url"] as? String, !rawURL.isEmpty else { return nil }
    self.url = rawURL
    self.title = (json["title"] as? String) ?? (json["name"] as? String) ?? "第\(index + 1)集"
    let rawID = json["id"].map({ String(describing: $0) }) ?? ""
    self.id = (rawID.isEmpty || rawID == "<null>") ? "\(index)-\(rawURL.hashValue)" : rawID
    var parsed: [String: String] = [:]
    if let dict = json["headers"] as? [String: Any] {
      for (key, value) in dict {
        parsed[key] = String(describing: value)
      }
    }
    self.headers = parsed
  }
}

struct InstalledPlugin: Identifiable, Hashable {
  let manifest: PluginManifest
  let directory: URL

  var id: String { manifest.id }

  var entryURL: URL { directory.appendingPathComponent(manifest.entryFile) }

  var entryExists: Bool { FileManager.default.fileExists(atPath: entryURL.path) }
}

enum PluginError: LocalizedError {
  case manifestMissing
  case invalidManifest(String)
  case entryMissing
  case scriptError(String)
  case badResponse(String)

  var errorDescription: String? {
    switch self {
    case .manifestMissing:
      return "插件包缺少 manifest.json"
    case .invalidManifest(let info):
      return "manifest.json 解析失败：\(info)"
    case .entryMissing:
      return "插件入口脚本不存在（检查 manifest 的 entry 字段）"
    case .scriptError(let info):
      return "插件脚本报错：\(info)"
    case .badResponse(let info):
      return "插件返回数据异常：\(info)"
    }
  }
}
