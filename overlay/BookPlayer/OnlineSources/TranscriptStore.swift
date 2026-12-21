//
//  TranscriptStore.swift
//  BookPlayer
//

import Combine
import Foundation

final class TranscriptStore: ObservableObject {
  static let shared = TranscriptStore()

  @Published private(set) var transcripts: [Transcript] = []

  private init() {
    reload()
  }

  func reload() {
    var found: [Transcript] = []
    let folder = OSPaths.transcripts
    if let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
      for entry in entries where entry.pathExtension.lowercased() == "json" {
        guard let data = try? Data(contentsOf: entry),
              let transcript = try? JSONDecoder().decode(Transcript.self, from: data) else { continue }
        found.append(transcript)
      }
    }
    transcripts = found.sorted { $0.updatedAt > $1.updatedAt }
  }

  func save(_ transcript: Transcript) {
    let url = OSPaths.transcripts.appendingPathComponent("\(OSPaths.sanitize(transcript.id)).json")
    if let data = try? JSONEncoder().encode(transcript) {
      try? data.write(to: url, options: .atomic)
    }
    reload()
  }

  func delete(_ transcript: Transcript) {
    let url = OSPaths.transcripts.appendingPathComponent("\(OSPaths.sanitize(transcript.id)).json")
    try? FileManager.default.removeItem(at: url)
    reload()
  }
}
