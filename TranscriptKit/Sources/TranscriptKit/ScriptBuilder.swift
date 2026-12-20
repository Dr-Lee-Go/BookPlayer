//
//  ScriptBuilder.swift
//  TranscriptKit
//
//  把「原文预处理结果 + 字符级对齐」组装成可渲染的文稿。
//  一条原则：输出的每一行文本都来自原文，识别结果只贡献时间。
//

import Foundation

public enum ScriptBuilder {

  /// 完整流程：原文 + 识别结果 → 文稿。
  public static func align(originalText: String,
                           segments: [ASRSegment],
                           cid: String,
                           title: String,
                           duration: Double? = nil) -> TranscriptScript {
    let book = TextSplitter.prepare(originalText)
    let sorted = segments.sorted { $0.t < $1.t }

    var asrChars: [Character] = []
    var asrTimes: [Double] = []
    for segment in sorted {
      let chars = TextSplitter.normalize(segment.text)
      asrChars.append(contentsOf: chars)
      asrTimes.append(contentsOf: Array(repeating: segment.t, count: chars.count))
    }

    let alignment = Aligner.align(original: book.normalized, asr: asrChars, asrTimes: asrTimes)
    let lastTime = sorted.last?.t ?? 0
    return build(book: book,
                 alignment: alignment,
                 cid: cid,
                 title: title,
                 duration: duration ?? lastTime)
  }

  public static func build(book: PreparedBook,
                           alignment: AlignmentResult,
                           cid: String,
                           title: String,
                           duration: Double) -> TranscriptScript {

    struct Row {
      var sentence: PreparedSentence
      var time: Double
      var confidence: Double
    }

    var rows: [Row] = []
    rows.reserveCapacity(book.sentences.count)

    for sentence in book.sentences {
      let range = sentence.start..<(sentence.start + sentence.length)
      guard range.lowerBound >= 0, range.upperBound <= alignment.times.count else { continue }

      var firstMatched: Int?
      var hitCount = 0
      var sum = 0.0
      for j in range {
        sum += alignment.times[j]
        if alignment.matched[j] {
          hitCount += 1
          if firstMatched == nil { firstMatched = j }
        }
      }
      guard sentence.length > 0 else { continue }
      let fallback = sum / Double(sentence.length)
      let time = firstMatched.map { alignment.times[$0] } ?? fallback
      rows.append(Row(sentence: sentence,
                      time: time,
                      confidence: Double(hitCount) / Double(sentence.length)))
    }

    // 时间必须单调：识别流只会前进
    var lines: [ScriptLine] = []
    lines.reserveCapacity(rows.count)
    var chapters: [ScriptChapter] = []
    var previousTime = -Double.greatestFiniteMagnitude
    var currentChapter = -1

    for row in rows {
      var time = row.time
      if time < previousTime { time = previousTime + 0.001 }
      previousTime = time

      if currentChapter != row.sentence.chap {
        currentChapter = row.sentence.chap
        let name = currentChapter < book.chapters.count
          ? book.chapters[currentChapter].title
          : "正文"
        chapters.append(ScriptChapter(title: name, lineStart: lines.count, lineEnd: lines.count))
      }
      if !chapters.isEmpty {
        chapters[chapters.count - 1].lineEnd = lines.count
      }

      lines.append(ScriptLine(t: (time * 100).rounded() / 100,
                              x: row.sentence.text,
                              para: row.sentence.para,
                              chap: row.sentence.chap,
                              conf: (row.confidence * 1000).rounded() / 1000))
    }

    let chars = alignment.times.count
    let lowConf = lines.filter { $0.conf < 0.6 }.count
    let stats = ScriptStats(coverage: (alignment.coverage * 10000).rounded() / 10000,
                            interpolated: alignment.matched.filter { !$0 }.count,
                            chars: chars,
                            lines: lines.count,
                            chapters: chapters.count,
                            paras: Set(book.sentences.map { "\($0.chap)-\($0.para)" }).count,
                            lowConfLines: lowConf)

    return TranscriptScript(cid: cid,
                            title: title.isEmpty ? (book.chapters.first?.title ?? "") : title,
                            dur: (duration * 100).rounded() / 100,
                            stats: stats,
                            chapters: chapters,
                            lines: lines)
  }

  // MARK: - 编解码

  public static func encode(_ script: TranscriptScript) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
    return try encoder.encode(script)
  }

  public static func decode(_ data: Data) throws -> TranscriptScript {
    try JSONDecoder().decode(TranscriptScript.self, from: data)
  }
}
