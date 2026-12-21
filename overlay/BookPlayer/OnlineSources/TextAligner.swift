//
//  TextAligner.swift
//  BookPlayer
//
//  把「原文」对齐到「语音识别得到的时间轴」：
//  先按字符比例做初映射，再用原文句子开头做锚点回找，得到句级时间戳。
//

import Foundation

enum TextAligner {
  private static let sentenceEndings = "。！？；…!?;\n"

  /// 把原文切成句子
  static func sentences(from text: String) -> [String] {
    var result: [String] = []
    var buffer = ""

    for char in text {
      buffer.append(char)
      if sentenceEndings.contains(char) {
        let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { result.append(trimmed) }
        buffer = ""
      }
    }

    let tail = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
    if !tail.isEmpty { result.append(tail) }
    return result
  }

  static func normalize(_ text: String) -> String {
    let dropped = CharacterSet.whitespacesAndNewlines
      .union(.punctuationCharacters)
      .union(.symbols)
    return String(text.unicodeScalars.filter { !dropped.contains($0) })
  }

  /// 原文 + ASR 行 -> 带时间轴的文稿行
  static func align(originalText: String, asrLines: [TranscriptLine]) -> [TranscriptLine] {
    let originalSentences = sentences(from: originalText)
    guard !originalSentences.isEmpty, !asrLines.isEmpty else { return asrLines }

    var asrText = ""
    var lineIndexForChar: [Int] = []

    for (index, line) in asrLines.enumerated() {
      let normalized = normalize(line.text)
      asrText += normalized
      lineIndexForChar.append(contentsOf: Array(repeating: index, count: normalized.count))
    }

    guard !asrText.isEmpty else { return asrLines }
    let asrChars = Array(asrText)

    func timeForCharIndex(_ charIndex: Int) -> (start: Double, end: Double) {
      guard !asrLines.isEmpty else { return (0, 0) }
      let clamped = min(max(charIndex, 0), max(asrChars.count - 1, 0))
      let lineIndex = lineIndexForChar.isEmpty ? 0 : lineIndexForChar[clamped]
      return (asrLines[lineIndex].start, asrLines[lineIndex].end)
    }

    var result: [TranscriptLine] = []
    var lastStart: Double = 0

    let totalOriginalChars = max(originalSentences.map { normalize($0).count }.reduce(0, +), 1)
    var consumedOriginal = 0

    for sentence in originalSentences {
      let normalizedSentence = normalize(sentence)
      let sentenceLength = max(normalizedSentence.count, 1)

      let ratioStart = Double(consumedOriginal) / Double(totalOriginalChars)
      var charIndex = Int(ratioStart * Double(asrChars.count))

      let anchorLength = min(6, normalizedSentence.count)
      if anchorLength >= 3 {
        let anchor = String(Array(normalizedSentence)[0..<anchorLength])
        let window = 160
        let lower = max(0, charIndex - window)
        let upper = min(max(asrChars.count - anchorLength, 0), charIndex + window)
        if lower <= upper {
          let slice = String(asrChars[lower...min(upper + anchorLength, asrChars.count - 1)])
          if let range = slice.range(of: anchor) {
            let offset = slice.distance(from: slice.startIndex, to: range.lowerBound)
            charIndex = lower + offset
          }
        }
      }

      let times = timeForCharIndex(charIndex)
      let start = max(times.start, lastStart)
      let end = max(times.end, start + 0.4)
      lastStart = start

      result.append(TranscriptLine(start: start, end: end, text: sentence))
      consumedOriginal += sentenceLength
    }

    if var last = result.last {
      last.end = min(max(last.end, last.start + 0.4), asrLines.last?.end ?? last.end)
      result[result.count - 1] = last
    }

    return result
  }
}
