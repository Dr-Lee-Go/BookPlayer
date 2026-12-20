import Foundation

/// 文本切分：原文 → 章 / 段 / 句，同时吐出归一化字符流。
public enum TextSplitter {

  /// 章标题的常见写法。
  private static let chapterRegex: NSRegularExpression = {
    let pattern = "^\\s*(?:第[零一二三四五六七八九十百千0-9]+[章节回卷]|序章|楔子|引子|番外|尾声|Chapter\\s+\\d+|CHAPTER\\s+\\d+)"
    return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
  }()

  /// 句末标点
  private static let terminators: Set<Character> = ["。", "！", "？", "!", "?", "…", "；", ";", "”", "」", "』"]

  /// 单句上限（字）
  public static let maxSentenceLength = 56

  public struct Prepared {
    /// 归一化后的字符流（只留汉字/字母/数字，小写）
    public var norm: [Character]
    /// 每句的展示文本
    public var sentences: [String]
    /// 每句在原文字符串中的偏移
    public var offsets: [Int]
    /// 每句归属的章 / 段
    public var chapOf: [Int]
    public var paraOf: [Int]
    /// 章标题
    public var chapterTitles: [String]
  }

  public static func normalize(_ s: String) -> [Character] {
    var out: [Character] = []
    out.reserveCapacity(s.count)
    for ch in s {
      if ch.isLetter || ch.isNumber {
        for l in ch.lowercased() { out.append(l) }
      }
    }
    return out
  }

  public static func prepare(_ text: String) -> Prepared {
    let chapters = splitChapters(text)
    var sentences: [String] = []
    var offsets: [Int] = []
    var chapOf: [Int] = []
    var paraOf: [Int] = []
    var titles: [String] = []

    for (ci, chapter) in chapters.enumerated() {
      titles.append(chapter.title)
      for (pi, para) in chapter.paragraphs.enumerated() {
        for sent in splitSentences(para.text) {
          sentences.append(sent.text)
          offsets.append(para.offset + sent.offset)
          chapOf.append(ci)
          paraOf.append(pi)
        }
      }
    }

    // 归一化流与句子边界对齐
    var norm: [Character] = []
    var normStart: [Int] = []
    var normEnd: [Int] = []
    normStart.reserveCapacity(sentences.count)
    normEnd.reserveCapacity(sentences.count)
    for s in sentences {
      normStart.append(norm.count)
      norm.append(contentsOf: normalize(s))
      normEnd.append(norm.count)
    }

    // 丢掉归一化后为空的句子，保持下标一致
    var keep: [Int] = []
    for i in sentences.indices where normEnd[i] > normStart[i] { keep.append(i) }
    let finalSentences = keep.map { sentences[$0] }
    let finalOffsets = keep.map { offsets[$0] }
    let finalChap = keep.map { chapOf[$0] }
    let finalPara = keep.map { paraOf[$0] }

    var finalNorm: [Character] = []
    for i in keep {
      finalNorm.append(contentsOf: norm[normStart[i]..<normEnd[i]])
    }

    return Prepared(norm: finalNorm,
                    sentences: finalSentences,
                    offsets: finalOffsets,
                    chapOf: finalChap,
                    paraOf: finalPara,
                    chapterTitles: titles)
  }

  public struct Chapter {
    public var title: String
    public var paragraphs: [Paragraph]
  }

  public struct Paragraph {
    public var text: String
    public var offset: Int
  }

  public static func splitChapters(_ text: String) -> [Chapter] {
    let ns = text as NSString
    var chapters: [Chapter] = []
    var currentTitle = "正文"
    var currentStart = 0

    ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length),
                           options: [.byLines]) { line, range, _, _ in
      guard let line = line else { return }
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      guard !trimmed.isEmpty else { return }
      let isTitle = trimmed.count <= 40 &&
        chapterRegex.firstMatch(in: trimmed, options: [], range: NSRange(location: 0, length: (trimmed as NSString).length)) != nil
      if isTitle {
        if range.location > currentStart {
          let body = ns.substring(with: NSRange(location: currentStart, length: range.location - currentStart))
          chapters.append(Chapter(title: currentTitle, paragraphs: splitParagraphs(body, base: currentStart)))
        }
        currentTitle = trimmed
        currentStart = range.location + range.length
      }
    }

    if currentStart < ns.length {
      let body = ns.substring(with: NSRange(location: currentStart, length: ns.length - currentStart))
      chapters.append(Chapter(title: currentTitle, paragraphs: splitParagraphs(body, base: currentStart)))
    }

    let nonEmpty = chapters.filter { !$0.paragraphs.isEmpty }
    return nonEmpty.isEmpty ? [Chapter(title: "正文", paragraphs: splitParagraphs(text, base: 0))] : nonEmpty
  }

  public static func splitParagraphs(_ body: String, base: Int) -> [Paragraph] {
    var out: [Paragraph] = []
    let ns = body as NSString
    var cursor = 0
    while cursor < ns.length {
      let rest = NSRange(location: cursor, length: ns.length - cursor)
      let nl = ns.rangeOfCharacter(from: .newlines, options: [], range: rest)
      let end = nl.location == NSNotFound ? ns.length : nl.location
      let para = ns.substring(with: NSRange(location: cursor, length: end - cursor))
      let trimmedLeading = para.drop(while: { $0 == " " || $0 == "\t" || $0 == "　" })
      let leading = para.count - trimmedLeading.count
      let clean = String(trimmedLeading).trimmingCharacters(in: .whitespacesAndNewlines)
      if !clean.isEmpty {
        out.append(Paragraph(text: clean, offset: base + cursor + leading))
      }
      cursor = nl.location == NSNotFound ? ns.length : nl.location + nl.length
    }
    return out
  }

  public struct Sentence {
    public var text: String
    public var offset: Int
  }

  public static func splitSentences(_ para: String) -> [Sentence] {
    var out: [Sentence] = []
    let chars = Array(para)
    var start = 0
    var i = 0
    while i < chars.count {
      let ch = chars[i]
      if terminators.contains(ch) || (ch == "\n") {
        var end = i + 1
        // 连续标点（如 ！？…“）一起收进本句
        while end < chars.count && terminators.contains(chars[end]) { end += 1 }
        emit(chars, start, end, &out)
        start = end
        i = end
        continue
      }
      i += 1
    }
    if start < chars.count { emit(chars, start, chars.count, &out) }
    return out
  }

  private static func emit(_ chars: [Character], _ from: Int, _ to: Int, _ out: inout [Sentence]) {
    guard to > from else { return }
    var s = from
    var e = to
    while s < e && (chars[s] == " " || chars[s] == "\t" || chars[s] == "\n" || chars[s] == "　") { s += 1 }
    while e > s && (chars[e - 1] == " " || chars[e - 1] == "\t" || chars[e - 1] == "\n" || chars[e - 1] == "　") { e -= 1 }
    guard e > s else { return }
    var text = String(chars[s..<e])
    var offset = s
    // 超长句：先按逗号类切，再硬切
    if text.count > maxSentenceLength {
      var cursor = 0
      let cs = Array(text)
      while cs.count - cursor > maxSentenceLength {
        var cut = -1
        var j = min(cursor + maxSentenceLength, cs.count) - 1
        while j > cursor {
          if cs[j] == "，" || cs[j] == "," || cs[j] == "、" || cs[j] == "；" || cs[j] == ";" {
            cut = j + 1
            break
          }
          j -= 1
        }
        if cut < 0 { cut = cursor + maxSentenceLength }
        let piece = String(cs[cursor..<cut]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !piece.isEmpty { out.append(Sentence(text: piece, offset: offset + cursor)) }
        cursor = cut
      }
      let tailRaw = String(cs[cursor...])
      let piece = tailRaw.trimmingCharacters(in: .whitespacesAndNewlines)
      if !piece.isEmpty { out.append(Sentence(text: piece, offset: offset + cursor)) }
      return
    }
    text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !text.isEmpty { out.append(Sentence(text: text, offset: offset)) }
  }
}
