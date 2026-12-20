//
//  Aligner.swift
//  TranscriptKit
//
//  原文 ↔ 识别流 的字符级对齐。
//
//  为什么不用编辑距离全矩阵：5 千字 × 5 千字就是 2500 万格，手机上跑不动也没必要。
//  这里用「k 字锚点 + 单调游标」：拿原文的 k 字片段去识别流里找同片段，
//  只接受位置单调递增的命中（音频只会往前走），命中的 k 个字继承识别时间，
//  没命中的字用左右锚点线性插值。错字、漏字、插入口头语都不会破坏其它句子的锚定。
//

import Foundation

public struct AlignmentResult: Equatable {
  /// 每个原文字符对应的时间（秒）。未匹配处是插值估计值。
  public var times: [Double]
  /// 该字是否真的匹配到了识别流（false = 插值）。
  public var matched: [Bool]

  public init(times: [Double], matched: [Bool]) {
    self.times = times
    self.matched = matched
  }

  /// 真匹配比例。
  public var coverage: Double {
    guard !matched.isEmpty else { return 0 }
    let hit = matched.reduce(0) { $0 + ($1 ? 1 : 0) }
    return Double(hit) / Double(matched.count)
  }
}

public enum Aligner {

  /// 锚点长度：8 个字。太短会命中重复短语，太长则一遇错字就丢锚。
  public static let defaultGram = 8

  /// 每个 k 字片段最多记多少个位置（重复句只取前若干次，避免索引爆掉）。
  private static let maxPositionsPerGram = 48

  /// 尾部外推用的平均语速（字/秒）。
  private static let fallbackCharactersPerSecond: Double = 5.0

  public static func align(original: [Character],
                           asr: [Character],
                           asrTimes: [Double],
                           gram: Int = defaultGram) -> AlignmentResult {
    let n = original.count
    guard n > 0 else { return AlignmentResult(times: [], matched: []) }
    guard !asr.isEmpty, asr.count == asrTimes.count else {
      return AlignmentResult(times: Array(repeating: 0, count: n),
                             matched: Array(repeating: false, count: n))
    }

    var times = Array(repeating: 0.0, count: n)
    var matched = Array(repeating: false, count: n)
    let k = max(4, min(gram, n))

    // 1. 识别流的 k 字片段索引
    var index: [String: [Int]] = [:]
    index.reserveCapacity(asr.count)
    if asr.count >= k {
      var i = 0
      while i + k <= asr.count {
        let key = String(asr[i..<(i + k)])
        var bucket = index[key] ?? []
        if bucket.count < maxPositionsPerGram {
          bucket.append(i)
          index[key] = bucket
        }
        i += 1
      }
    }

    // 2. 单调游标扫描
    var cursor = 0
    var i = 0
    while i + k <= n {
      let key = String(original[i..<(i + k)])
      if let positions = index[key],
         let hit = positions.first(where: { $0 >= cursor && $0 + k <= asrTimes.count }) {
        for offset in 0..<k {
          times[i + offset] = asrTimes[hit + offset]
          matched[i + offset] = true
        }
        cursor = hit + k
        i += k
      } else {
        i += 1
      }
    }

    // 3. 空洞填补
    let anchors = matched.indices.filter { matched[$0] }
    guard let firstAnchor = anchors.first, let lastAnchor = anchors.last else {
      return AlignmentResult(times: times, matched: matched)
    }

    let beginTime = asrTimes.first ?? 0
    if firstAnchor > 0 {
      let span = Double(firstAnchor)
      for j in 0..<firstAnchor {
        times[j] = beginTime + (times[firstAnchor] - beginTime) * Double(j) / span
      }
    }

    for idx in 1..<anchors.count {
      let left = anchors[idx - 1]
      let right = anchors[idx]
      if right - left > 1 {
        let span = Double(right - left)
        for j in (left + 1)..<right {
          times[j] = times[left] + (times[right] - times[left]) * Double(j - left) / span
        }
      }
    }

    if lastAnchor < n - 1 {
      for j in (lastAnchor + 1)..<n {
        times[j] = times[lastAnchor] + Double(j - lastAnchor) / fallbackCharactersPerSecond
      }
    }

    return AlignmentResult(times: times, matched: matched)
  }
}
