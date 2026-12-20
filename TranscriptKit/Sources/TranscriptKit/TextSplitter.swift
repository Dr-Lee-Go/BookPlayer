//
//  TextSplitter.swift
//  TranscriptKit
//
//  原文 → 章 / 段 / 句，并给出每句在「归一化字符流」里的区间。
//  归一化只保留有语音意义的字符（汉字、字母、数字），标点与空白全部丢弃，
//  这样识别结果与原文才可比。
//

import Foundation

/// 一章原文。
public struct Chapter: Equatable {
  public var title: String
  public var paragraphs: [String]
}

/// 预处理后的一句原文，`start`/`length` 指向 `PreparedBook.normalized`。
public struct PreparedSentence: Equatable {
  public var chap: Int
  public var para: Int
  public var text: String
  public var start: Int
  public var length: Int
}

/// 整本原文的预处理结果。
public struct PreparedBook {
  public var chapters: [Chapter]
  public var sentences: [PreparedSentence]
  public var normalized: [Character]
}

public enum TextSplitter {

  /// 单句归一化后的上限，超过按逗号再切，仍超长则硬切。
  public static let maxSentenceLength = 56

  private static let chapterPattern =
    "^\\s*(第\\s*[0-9０-９一二三四五六七八九十百千零两]+\\s*[章节節回卷篇集]|序章|序言|楔子|引子|尾声|後記|后记|番外|Chapter\\s+\\d+)"

  private static let sentenceEnders: Set<Character> = ["。", "！", "？", "!", "?", "…", "‥", "；", ";"]
  private static let clauseBreakers: Set<Character> = ["，", ",", "、", "：", ":"]

  private static let chapterRegex: NSRegularExpression? = {
    try? NSRegularExpression(pattern: chapterPattern, options: [.caseInsensitive])
  }()

  /// 只保留有语音意义的字符。
  public static func normalize(_ text: String) -> [Character] {
    var out: [Character] = []
    out.reserveCapacity(text.count)
    for ch in text {
      if ch.isLetter || ch.isNumber {
        for lower in String(ch).lowercased() {
          out.append(lower)
        }
      }
    }
    return out
  }

  public static func prepare(_ text: String) -> PreparedBook {
    let chapters = splitChapters(text)
    var sentences: [PreparedSentence] = []
    var normalized: [Character] = []

    for (ci, chapter) in chapters.enumerated() {
      for (pi, paragraph) in chapter.paragraphs.enumerated() {
        for sentence in splitSentences(paragraph) {
          let chars = normalize(sentence)
          guard !chars.isEmpty else { continue }
          sentences.append(PreparedSentence(chap: ci, para: pi, text: sentence,
                                            start: normalized.count, length: chars.count))
          normalized.append(contentsOf: chars)
        }
      }
    }
    return PreparedBook(chapters: chapters, sentences: sentences, normalized: normalized)
  }

  // MARK: - 章

  public static func splitChapters(_ text: String) -> [Chapter] {
    var chapters: [Chapter] = []
    var currentTitle = "正文"
    var buffer: [String] = []

    func flush() {
      let paragraphs = splitParagraphs(buffer.joined(separator: "\n"))
      if !paragraphs.isEmpty {
        chapters.append(Chapter(title: currentTitle, paragraphs: paragraphs))
      }
    }

    for rawLine in text.components(separatedBy: .newlines) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if line.isEmpty {
        buffer.append("")
        continue
      }
      if isChapterHeading(line) {
        flush()
        currentTitle = line
        buffer = []
        continue
      }
      buffer.append(line)
    }
    flush()

    if chapters.isEmpty {
      let paragraphs = splitParagraphs(text)
      if !paragraphs.isEmpty {
        chapters = [Chapter(title: "正文", paragraphs: paragraphs)]
      }
    }
    return chapters
  }

  private static func isChapterHeading(_ line: String) -> Bool {
    guard line.count <= 40, let regex = chapterRegex else { return false }
    let range = NSRange(line.startIndex..<line.endIndex, in: line)
    return regex.firstMatch(in: line, options: [], range: range) != nil
  }

  // MARK: - 段

  public static func splitParagraphs(_ text: String) -> [String] {
    let normalizedNewlines = text.replacingOccurrences(of: "\r\n", with: "\n")
    var paragraphs = normalizedNewlines
      .components(separatedBy: "\n\n")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }

    if paragraphs.count <= 1 {
      paragraphs = normalizedNewlines
        .components(separatedBy: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
    }
    return paragraphs
  }

  // MARK: - 句

  public static func splitSentences(_ paragraph: String) -> [String] {
    var raw: [String] = []
    var buffer = ""
    for ch in paragraph {
      buffer.append(ch)
      if sentenceEnders.contains(ch) {
        raw.append(buffer)
        buffer = ""
      }
    }
    if !buffer.isEmpty { raw.append(buffer) }

    var out: [String] = []
    for sentence in raw {
      let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { continue }
      if normalize(trimmed).count <= maxSentenceLength {
        out.append(trimmed)
        continue
      }
      out.append(contentsOf: splitLongSentence(trimmed))
    }
    return out
  }

  private static func splitLongSentence(_ sentence: String) -> [String] {
    var parts: [String] = []
    var buffer = ""
    var bufferCount = 0
    for ch in sentence {
      buffer.append(ch)
      if ch.isLetter || ch.isNumber { bufferCount += 1 }
      if clauseBreakers.contains(ch), bufferCount >= maxSentenceLength / 2 {
        parts.append(buffer)
        buffer = ""
        bufferCount = 0
      }
    }
    if !buffer.isEmpty { parts.append(buffer) }

    var out: [String] = []
    for part in parts {
      let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { continue }
      if normalize(trimmed).count <= maxSentenceLength {
        out.append(trimmed)
        continue
      }
      var chunk = ""
      var chunkCount = 0
      for ch in trimmed {
        chunk.append(ch)
        if ch.isLetter || ch.isNumber { chunkCount += 1 }
        if chunkCount >= maxSentenceLength {
          out.append(chunk)
          chunk = ""
          chunkCount = 0
        }
      }
      let tail = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
      if !tail.isEmpty { out.append(tail) }
    }
    return out
  }
}
