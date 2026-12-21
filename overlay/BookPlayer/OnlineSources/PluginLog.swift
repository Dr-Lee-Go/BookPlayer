//
//  PluginLog.swift
//  BookPlayer
//
//  书源/网盘的运行日志，方便在设备上排查「没反应」的原因
//

import Combine
import Foundation

final class PluginLog: ObservableObject {
  static let shared = PluginLog()

  struct Entry: Identifiable {
    let id = UUID()
    let time = Date()
    let text: String
  }

  @Published private(set) var entries: [Entry] = []

  private init() {}

  func add(_ text: String) {
    let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !line.isEmpty else { return }
    if Thread.isMainThread {
      append(line)
    } else {
      DispatchQueue.main.async { self.append(line) }
    }
    NSLog("[OnlineSources] %@", line)
  }

  private func append(_ line: String) {
    entries.append(Entry(text: line))
    if entries.count > 400 {
      entries.removeFirst(entries.count - 400)
    }
  }

  func clear() {
    entries.removeAll()
  }

  var dump: String {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm:ss"
    return entries.map { "[\(formatter.string(from: $0.time))] \($0.text)" }.joined(separator: "\n")
  }
}
