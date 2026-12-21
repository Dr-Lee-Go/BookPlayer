//
//  SpeechTranscriber.swift
//  BookPlayer
//
//  使用 Speech 框架做「本机离线」逐句识别（requiresOnDeviceRecognition）
//

import Foundation
import Speech

enum SpeechTranscribeError: LocalizedError {
  case notAuthorized
  case recognizerUnavailable
  case noSpeechDetected
  case underlying(String)

  var errorDescription: String? {
    switch self {
    case .notAuthorized:
      return "没有语音识别权限，请在系统设置里开启"
    case .recognizerUnavailable:
      return "当前设备/语言不支持语音识别"
    case .noSpeechDetected:
      return "没有识别到语音内容"
    case .underlying(let message):
      return message
    }
  }
}

final class SpeechTranscriber {
  static let shared = SpeechTranscriber()

  private init() {}

  func transcribe(audioURL: URL,
                  localeIdentifier: String = "zh-CN",
                  useOnDevice: Bool = true,
                  progress: ((Double) -> Void)? = nil,
                  completion: @escaping (Result<[TranscriptLine], Error>) -> Void) {
    SFSpeechRecognizer.requestAuthorization { status in
      guard status == .authorized else {
        DispatchQueue.main.async { completion(.failure(SpeechTranscribeError.notAuthorized)) }
        return
      }

      guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)), recognizer.isAvailable else {
        DispatchQueue.main.async { completion(.failure(SpeechTranscribeError.recognizerUnavailable)) }
        return
      }

      let request = SFSpeechURLRecognitionRequest(url: audioURL)
      request.requiresOnDeviceRecognition = useOnDevice && recognizer.supportsOnDeviceRecognition
      request.shouldReportPartialResults = true
      request.taskHint = .dictation

      var finished = false

      _ = recognizer.recognitionTask(with: request) { result, error in
        if let result = result {
          let segments = result.bestTranscription.segments
          if let last = segments.last {
            let total = last.timestamp + last.duration
            if total > 0 {
              progress?(min(1, total / max(total, 1)))
            }
          }

          if result.isFinal, !finished {
            finished = true
            let lines = SpeechTranscriber.lines(from: result.bestTranscription)
            if lines.isEmpty {
              completion(.failure(SpeechTranscribeError.noSpeechDetected))
            } else {
              completion(.success(lines))
            }
          }
        }

        if let error = error, !finished {
          finished = true
          completion(.failure(SpeechTranscribeError.underlying(error.localizedDescription)))
        }
      }
    }
  }

  /// 把词/字片段按标点与停顿合并成句子，并给出句级时间轴
  static func lines(from transcription: SFTranscription) -> [TranscriptLine] {
    let segments = transcription.segments
    guard !segments.isEmpty else { return [] }

    var lines: [TranscriptLine] = []
    var buffer = ""
    var start: Double = segments[0].timestamp
    var end: Double = start
    let endings: Set<Character> = ["。", "！", "？", "；", "…", ".", "!", "?", ";"]

    for (index, segment) in segments.enumerated() {
      buffer += segment.substring
      end = segment.timestamp + segment.duration

      let isSentenceEnd = segment.substring.last.map { endings.contains($0) } ?? false
      let longPause = index + 1 < segments.count && (segments[index + 1].timestamp - end) > 0.7

      if isSentenceEnd || longPause || buffer.count > 80 {
        let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
          lines.append(TranscriptLine(start: start, end: end, text: text))
        }
        buffer = ""
        if index + 1 < segments.count {
          start = segments[index + 1].timestamp
        }
      }
    }

    let tail = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
    if !tail.isEmpty {
      lines.append(TranscriptLine(start: start, end: end, text: tail))
    }

    return lines
  }
}
