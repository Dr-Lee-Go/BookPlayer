import XCTest
@testable import TranscriptKit

final class AlignerTests: XCTestCase {

  private let originalText = """
  第一章 夜航

  江面上起了雾，船灯只剩一团模糊的橘色。老周把缆绳在桩子上绕了三圈，抬头看了一眼天，说今晚走不了。
  他没有解释为什么，只是从舱里搬出一只旧木箱，箱角包着发黑的铜皮。

  第二章 旧木箱

  箱子里是十几本手抄的册子，纸页发脆，边角卷起。最上面一本写着两个字：水路。
  我翻开第一页，看见的不是字，而是一张图——墨线细得像头发，一条河从山脚绕出去，尽头画着一盏灯。
  """

  /// 确定性伪随机，避免测试偶发失败。
  private struct LCG {
    var state: UInt64
    mutating func next() -> Double {
      state = state &* 6364136223846793005 &+ 1442695040888963407
      return Double(state % 10_001) / 10_000
    }
  }

  private func makeASR(noise: Bool) -> (segments: [ASRSegment], truth: [String: Double]) {
    let book = TextSplitter.prepare(originalText)
    var rng = LCG(state: 42)
    var segments: [ASRSegment] = []
    var truth: [String: Double] = [:]
    var time = 0.0
    let cps = 5.0

    for sentence in book.sentences {
      let chars = TextSplitter.normalize(sentence.text)
      if chars.isEmpty { continue }
      let duration = Double(chars.count) / cps

      if noise && rng.next() < 0.12 {   // 整句被识别漏掉
        time += duration
        continue
      }

      var text = ""
      for ch in sentence.text {
        if noise {
          let roll = rng.next()
          if roll < 0.05 { continue }                 // 漏字
          if roll < 0.09 { text.append("×"); continue } // 错字
        }
        text.append(ch)
      }
      if noise && rng.next() < 0.3 { text = "嗯，" + text }

      segments.append(ASRSegment(t: (time * 100).rounded() / 100, text: text))
      truth[sentence.text] = (time * 100).rounded() / 100
      time += duration + 0.12
    }
    return (segments, truth)
  }

  func testCleanAlignmentIsExact() {
    let (segments, truth) = makeASR(noise: false)
    let script = ScriptBuilder.align(originalText: originalText,
                                     segments: segments,
                                     cid: "clean",
                                     title: "夜航")

    XCTAssertEqual(script.lines.count, truth.count, "干净识别应当每句一行")
    XCTAssertGreaterThan(script.stats.coverage, 0.99)

    var maxError = 0.0
    for line in script.lines {
      guard let expected = truth[line.x] else {
        XCTFail("输出里出现了原文之外的句子：\(line.x)")
        continue
      }
      maxError = max(maxError, abs(line.t - expected))
    }
    XCTAssertLessThan(maxError, 0.05, "干净识别的时间误差应小于 50ms，实测 \(maxError)s")
  }

  func testNoisyAlignmentKeepsMostLines() {
    let (segments, truth) = makeASR(noise: true)
    let script = ScriptBuilder.align(originalText: originalText,
                                     segments: segments,
                                     cid: "noisy",
                                     title: "夜航")

    XCTAssertFalse(script.lines.isEmpty)
    XCTAssertGreaterThan(script.stats.coverage, 0.75, "有噪声时字符覆盖率仍应超过 75%")

    var errors: [Double] = []
    for line in script.lines {
      if let expected = truth[line.x] {
        errors.append(abs(line.t - expected))
      }
    }
    XCTAssertGreaterThan(errors.count, truth.count / 2, "多数句子应当仍能定位")

    errors.sort()
    let median = errors[errors.count / 2]
    XCTAssertLessThan(median, 0.10, "中位误差应小于 100ms，实测 \(median)s")
  }

  func testTimesAreMonotonic() {
    let (segments, _) = makeASR(noise: true)
    let script = ScriptBuilder.align(originalText: originalText,
                                     segments: segments,
                                     cid: "mono",
                                     title: "夜航")
    var previous = -Double.greatestFiniteMagnitude
    for line in script.lines {
      XCTAssertGreaterThanOrEqual(line.t, previous, "文稿时间必须单调递增")
      previous = line.t
    }
  }

  func testChaptersAndParagraphsPreserved() {
    let (segments, _) = makeASR(noise: false)
    let script = ScriptBuilder.align(originalText: originalText,
                                     segments: segments,
                                     cid: "chap",
                                     title: "夜航")

    XCTAssertEqual(script.chapters.count, 2)
    XCTAssertEqual(script.chapters[0].title, "第一章 夜航")
    XCTAssertEqual(script.chapters[1].title, "第二章 旧木箱")
    XCTAssertGreaterThan(script.stats.paras, 2, "段落信息不能丢")
  }

  func testJSONRoundTrip() throws {
    let (segments, _) = makeASR(noise: false)
    let script = ScriptBuilder.align(originalText: originalText,
                                     segments: segments,
                                     cid: "json",
                                     title: "夜航")
    let data = try ScriptBuilder.encode(script)
    let decoded = try ScriptBuilder.decode(data)
    XCTAssertEqual(decoded.lines.count, script.lines.count)
    XCTAssertEqual(decoded.chapters.first?.lineStart, 0)
    XCTAssertEqual(decoded.stats.chars, script.stats.chars)
  }

  func testIndexLookup() {
    let (segments, _) = makeASR(noise: false)
    let script = ScriptBuilder.align(originalText: originalText,
                                     segments: segments,
                                     cid: "lookup",
                                     title: "夜航")
    XCTAssertEqual(script.index(at: -1), 0)
    let midTime = script.lines[script.lines.count / 2].t + 0.01
    XCTAssertEqual(script.index(at: midTime), script.lines.count / 2)
    XCTAssertEqual(script.index(at: 999_999), script.lines.count - 1)
  }
}
