import Foundation

/// 一句话识别结果。字段名与 ssts 插件里 script_current.json 的语义对齐，
/// 但这里是内部模型，不和外部格式耦合。
public struct ASRSegment: Codable, Hashable {
  /// 本句开始时间（秒）
  public var start: Double
  /// 本句结束时间（秒）
  public var end: Double
  /// 识别出的文本
  public var text: String

  public init(start: Double, end: Double, text: String) {
    self.start = start
    self.end = end
    self.text = text
  }
}

/// 一整集的识别结果。
public struct ASRTranscript: Codable, Hashable {
  public var segments: [ASRSegment]

  public init(segments: [ASRSegment]) {
    self.segments = segments
  }

  /// 兼容两种输入：数组形式，或 {segments: [...]}。
  public static func decode(from data: Data) throws -> ASRTranscript {
    let decoder = JSONDecoder()
    if let t = try? decoder.decode(ASRTranscript.self, from: data) {
      return t
    }
    let segs = try decoder.decode([ASRSegment].self, from: data)
    return ASRTranscript(segments: segs)
  }
}

/// 一个句子的对齐结果。
public struct ScriptLine: Codable, Hashable {
  /// 口语输入流中本句第一个字对应到的时间（秒）
  public var t: Double
  /// 原句文本（保留标点，用于展示）
  public var x: String
  /// 原句在原文中的字符偏移（用于定位）
  public var off: Int
  /// 章序号（从 0 开始）
  public var chap: Int
  /// 段序号（从 0 开始，章内）
  public var para: Int
  /// 本句的字符级置信度（0~1），越高说明字面越吻合
  public var conf: Double

  public init(t: Double, x: String, off: Int, chap: Int, para: Int, conf: Double) {
    self.t = t
    self.x = x
    self.off = off
    self.chap = chap
    self.para = para
    self.conf = conf
  }
}

/// 一章（或内部标题）的元信息。
public struct ScriptChapter: Codable, Hashable {
  public var title: String
  public var start: Double
  public var end: Double
  public var lines: [ScriptLine]

  public init(title: String, lines: [ScriptLine]) {
    self.title = title
    self.lines = lines
    self.start = lines.first?.t ?? 0
    self.end = lines.last?.t ?? 0
    if let first = lines.first {
      let _ = first
    }
  }
}

/// 头部统计，方便 UI 提示「对齐率低」。
public struct ScriptStats: Codable, Hashable {
  /// 对齐率：原文中成功对齐到识别结果的字符占比（0~1）
  public var coverage: Double
  /// 总句数
  public var lines: Int
  /// 对齐失败的句数（conf 低于阈值）
  public var weak: Int

  public init(coverage: Double, lines: Int, weak: Int) {
    self.coverage = coverage
    self.lines = lines
    self.weak = weak
  }
}

/// 产物模型，与 ssts 插件用的 script_*.json 保持语义一致：
/// { cid, title, lines: [{t, x, para, chap, conf}], chapters, stats }
public struct TranscriptScript: Codable, Hashable {
  public var cid: String
  public var title: String
  public var lines: [ScriptLine]
  public var chapters: [ScriptChapter]
  public var stats: ScriptStats

  public init(cid: String, title: String, lines: [ScriptLine], chapters: [ScriptChapter], stats: ScriptStats) {
    self.cid = cid
    self.title = title
    self.lines = lines
    self.chapters = chapters
    self.stats = stats
  }

  /// 二分查找当前时间对应的行号（最后一个 t <= time 的行）。
  public func index(at time: Double) -> Int {
    guard !lines.isEmpty else { return 0 }
    var lo = 0
    var hi = lines.count - 1
    if time < lines[0].t { return 0 }
    while lo < hi {
      let mid = (lo + hi + 1) / 2
      if lines[mid].t <= time { lo = mid } else { hi = mid - 1 }
    }
    return lo
  }
}
