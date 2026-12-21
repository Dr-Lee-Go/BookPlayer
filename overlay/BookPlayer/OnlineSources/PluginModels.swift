//
//  PluginModels.swift
//  BookPlayer
//
//  插件包数据结构（manifest.json / 搜索结果 / 音轨）
//  字段名做了兼容：id / book_id / url、url / play_url / src 等都能识别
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

  enum CodingKeys: String, CodingKey {
    case id, name, version, author, entry, description, website, login, capabilities
  }

  init(id: String, name: String, version: String? = nil, author: String? = nil,
       entry: String? = nil, description: String? = nil, website: String? = nil,
       login: Bool? = nil, capabilities: [String]? = nil) {
    self.id = id
    self.name = name
    self.version = version
    self.author = author
    self.entry = entry
    self.description = description
    self.website = website
    self.login = login
    self.capabilities = capabilities
  }

  /// 兼容只写了 name、缺 id 的不规范包
  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let rawID = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
    let rawName = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
    self.id = rawID.isEmpty ? (rawName.isEmpty ? UUID().uuidString : rawName) : rawID
    self.name = rawName.isEmpty ? self.id : rawName
    self.version = try container.decodeIfPresent(String.self, forKey: .version)
    self.author = try container.decodeIfPresent(String.self, forKey: .author)
    self.entry = try container.decodeIfPresent(String.self, forKey: .entry)
    self.description = try container.decodeIfPresent(String.self, forKey: .description)
    self.website = try container.decodeIfPresent(String.self, forKey: .website)
    self.login = try container.decodeIfPresent(Bool.self, forKey: .login)
    self.capabilities = try container.decodeIfPresent([String].self, forKey: .capabilities)
  }
}

struct PluginSearchItem: Identifiable, Hashable {
  let id: String
  let title: String
  let author: String
  let cover: String
  let detail: String

  init?(json: [String: Any]) {
    func text(_ keys: [String]) -> String {
      for key in keys {
        if let value = json[key] as? String, !value.isEmpty { return value }
        if let value = json[key] as? Int { return String(value) }
        if let value = json[key] as? Double { return String(Int(value)) }
      }
      return ""
    }

    let rawID = text(["id", "book_id", "bookId", "bid", "url", "bookUrl", "href", "token", "key"])
    guard !rawID.isEmpty else { return nil }

    self.id = rawID
    let title = text(["title", "name", "bookName", "book_name"])
    self.title = title.isEmpty ? rawID : title
    self.author = text(["author", "writer", "authorName", "author_name"])
    self.cover = text(["cover", "pic", "coverUrl", "cover_url", "image", "img"])
    self.detail = text(["description", "desc", "intro", "summary", "lastChapter", "category"])
  }
}

struct PluginTrack: Identifiable, Hashable {
  let id: String
  let title: String
  let url: String
  let headers: [String: String]

  init?(json: [String: Any], index: Int) {
    func text(_ keys: [String]) -> String {
      for key in keys {
        if let value = json[key] as? String, !value.isEmpty { return value }
        if let value = json[key] as? Int { return String(value) }
      }
      return ""
    }

    var resolvedURL = text(["url", "play_url", "playUrl", "src", "link", "audio", "audioUrl", "audio_url", "mp3"])
    if resolvedURL.isEmpty, let nested = json["data"] as? [String: Any] {
      for key in ["url", "play_url", "src", "link"] {
        if let value = nested[key] as? String, !value.isEmpty {
          resolvedURL = value
          break
        }
      }
    }
    guard !resolvedURL.isEmpty else { return nil }

    self.url = resolvedURL
    let rawTitle = text(["title", "name", "chapterName", "chapter_name", "fileName"])
    self.title = rawTitle.isEmpty ? "第\(index + 1)集" : rawTitle
    let rawID = text(["id", "chapter_id", "chapterId", "cid"])
    self.id = rawID.isEmpty ? "\(index)-\(resolvedURL.hashValue)" : rawID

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

  var dataDirectory: URL {
    OSPaths.pluginData.appendingPathComponent(OSPaths.sanitize(manifest.id), isDirectory: true)
  }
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
