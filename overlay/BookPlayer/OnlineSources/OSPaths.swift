//
//  OSPaths.swift
//  BookPlayer
//

import BookPlayerKit
import Foundation

enum OSPaths {
  static var root: URL {
    let url = DataManager.getDocumentsFolderURL().appendingPathComponent("OnlineSources", isDirectory: true)
    ensure(url)
    return url
  }

  static var plugins: URL {
    let url = root.appendingPathComponent("Plugins", isDirectory: true)
    ensure(url)
    return url
  }

  static var pluginData: URL {
    let url = root.appendingPathComponent("PluginData", isDirectory: true)
    ensure(url)
    return url
  }

  static var cache: URL {
    let url = root.appendingPathComponent("Cache", isDirectory: true)
    ensure(url)
    return url
  }

  static var transcripts: URL {
    let url = root.appendingPathComponent("Transcripts", isDirectory: true)
    ensure(url)
    return url
  }

  /// 下载完成的音频落到 Documents 根目录，交给 BookPlayer 既有的 DirectoryWatcher 自动导入
  static var importInbox: URL {
    DataManager.getDocumentsFolderURL()
  }

  static func ensure(_ url: URL) {
    if !FileManager.default.fileExists(atPath: url.path) {
      try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
  }

  static func sanitize(_ name: String) -> String {
    let illegal = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
    let cleaned = name.components(separatedBy: illegal).joined(separator: " ")
    let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? "untitled" : String(trimmed.prefix(120))
  }

  static func uniqueFileURL(in folder: URL, preferredName: String, pathExtension: String) -> URL {
    var base = sanitize(preferredName)
    if !pathExtension.isEmpty, !base.lowercased().hasSuffix("." + pathExtension.lowercased()) {
      base += "." + pathExtension
    }
    var candidate = folder.appendingPathComponent(base)
    var index = 1
    while FileManager.default.fileExists(atPath: candidate.path) {
      let ns = base as NSString
      let ext = ns.pathExtension
      let stem = ns.deletingPathExtension
      let suffix = ext.isEmpty ? "" : "." + ext
      candidate = folder.appendingPathComponent("\(stem)-\(index)\(suffix)")
      index += 1
    }
    return candidate
  }
}
