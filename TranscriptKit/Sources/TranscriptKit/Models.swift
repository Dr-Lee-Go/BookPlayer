//
//  Models.swift
//  TranscriptKit
//
//  文稿数据模型：识别结果输入、文稿输出。
//  设计目标是与宿主（BookPlayer / 播放器）解耦，只用 Foundation。
//

import Foundation

/// 识别结果的一段：`t` 为该段首字的时间（秒）。
public struct ASRSegment: Codable, Equatable {
  public var t: Double
  public var text: String

  public init(t: Double, text: String) {
    self.t = t
    self.text = text
  }
}

/// 识别结果的容器，兼容 `[{t,text}]` 与 `{segments:[...]}` 两种形状。
public struct ASRTranscript: Codable, Equatable {
  public var segments: [ASRSegment]

  public init(segments: [ASRSegment]) {
    self.segments = segments
  }

  public init(from decoder: Decoder) throws {
    if let single = try? decoder.singleValueContainer(),
       let list = try? single.decode([ASRSegment].self) {
      self.segments = list
      return
    }
    let keyed = try decoder.container(keyedBy: CodingKeys.self)
    self.segments = try keyed.decode([ASRSegment].self, forKey: .segments)
  }

  public func encode(to encoder: Encoder) throws {
    var keyed = encoder.container(keyedBy: CodingKeys.self)
    try keyed.encode(segments, forKey: .segments)
  }

  private enum CodingKeys: String, CodingKey {
    case segments
  }
}

/// 一行文稿：文本永远来自**原文**，不是识别结果。
public struct ScriptLine: Codable, Equatable {
  /// 该行起始时间（秒）
  public var t: Double
  /// 原文句子
  public var x: String
  /// 段号（同段渲染时首行缩进）
  public var para: Int
  /// 章号
  public var chap: Int
  /// 该句有多少字真匹配到识别流（1.0 全中，0 全靠插值）
  public var conf: Double

  public init(t: Double, x: String, para: Int, chap: Int, conf: Double) {
    self.t = t
    self.x = x
    self.para = para
    self.chap = chap
    self.conf = conf
  }
}

/// 章索引：`lines` 中的闭区间。
public struct ScriptChapter: Codable, Equatable {
  public var title: String
  public var lineStart: Int
  public var lineEnd: Int

  public init(title: String, lineStart: Int, lineEnd: Int) {
    self.title = title
    self.lineStart = lineStart
    self.lineEnd = lineEnd
  }

  enum CodingKeys: String, CodingKey {
    case title
    case lineStart = "line_start"
    case lineEnd = "line_end"
  }
}

/// 对齐质量统计。
public struct ScriptStats: Codable, Equatable {
  public var coverage: Double
  public var interpolated: Int
  public var chars: Int
  public var lines: Int
  public var chapters: Int
  public var paras: Int
  public var lowConfLines: Int

  public init(coverage: Double, interpolated: Int, chars: Int,
              lines: Int, chapters: Int, paras: Int, lowConfLines: Int) {
    self.coverage = coverage
    self.interpolated = interpolated
    self.chars = chars
    self.lines = lines
    self.chapters = chapters
    self.paras = paras
    self.lowConfLines = lowConfLines
  }

  enum CodingKeys: String, CodingKey {
    case coverage
    case interpolated
    case chars
    case lines
    case chapters
    case paras
    case lowConfLines = "low_conf_lines"
  }
}

/// 一份完整文稿，可直接编码成 JSON 交给渲染层。
public struct TranscriptScript: Codable, Equatable {
  public var cid: String
  public var title: String
  public var dur: Double
  public var source: String
  public var stats: ScriptStats
  public var chapters: [ScriptChapter]
  public var lines: [ScriptLine]

  public init(cid: String, title: String, dur: Double, source: String = "original-text",
              stats: ScriptStats, chapters: [ScriptChapter], lines: [ScriptLine]) {
    self.cid = cid
    self.title = title
    self.dur = dur
    self.source = source
    self.stats = stats
    self.chapters = chapters
    self.lines = lines
  }

  /// 二分查找：返回 `time` 时刻应高亮的行号；早于首行返回 0，晚于末行返回 -1。
  public func index(at time: Double) -> Int {
    guard !lines.isEmpty else { return -1 }
    if time < lines[0].t { return 0 }
    var low = 0
    var high = lines.count - 1
    while low <= high {
      let mid = (low + high) / 2
      if lines[mid].t <= time {
        low = mid + 1
      } else {
        high = mid - 1
      }
    }
    return high
  }
}
