//
//  TranscriptModels.swift
//  BookPlayer
//

import Foundation

struct TranscriptLine: Codable, Identifiable, Hashable {
  var id: String
  var start: Double
  var end: Double
  var text: String

  init(id: String = UUID().uuidString, start: Double, end: Double, text: String) {
    self.id = id
    self.start = start
    self.end = end
    self.text = text
  }
}

struct Transcript: Codable, Identifiable, Hashable {
  var id: String
  var title: String
  var audioName: String
  var aligned: Bool
  var updatedAt: Date
  var lines: [TranscriptLine]

  var previewText: String {
    lines.prefix(2).map { $0.text }.joined(separator: " ")
  }
}
