//
//  TranscriptDetailView.swift
//  BookPlayer
//
//  文稿详情：跟随播放进度高亮当前句，支持点句跳转；可导入原文做对照对齐
//

import SwiftUI
import UniformTypeIdentifiers

struct TranscriptDetailView: View {
  @State var transcript: Transcript

  @State private var currentTime: Double = 0
  @State private var showTextPicker = false
  @State private var errorText: String?
  @State private var statusText: String?

  private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

  var body: some View {
    ScrollViewReader { proxy in
      List {
        Section {
          HStack {
            Text("播放进度")
            Spacer()
            Text(timeString(currentTime)).monospacedDigit()
          }
          .font(.footnote)

          Button {
            showTextPicker = true
          } label: {
            HStack {
              Image(systemName: "text.alignleft")
              Text(transcript.aligned ? "重新导入原文对齐" : "导入原文（txt）做对照")
            }
          }

          if let statusText {
            Text(statusText).font(.footnote).foregroundColor(.secondary)
          }
          if let errorText {
            Text(errorText).font(.footnote).foregroundColor(.red)
          }
        }

        Section {
          ForEach(Array(transcript.lines.enumerated()), id: \.element.id) { index, line in
            Button {
              OnlineSourcesRuntime.shared.jump(to: line.start)
            } label: {
              HStack(alignment: .top, spacing: 8) {
                Text(timeString(line.start))
                  .font(.caption2)
                  .foregroundColor(.secondary)
                  .frame(width: 46, alignment: .leading)
                Text(line.text)
                  .font(.body)
                  .foregroundColor(isCurrent(index) ? .primary : .secondary)
              }
              .padding(.vertical, 2)
              .listRowBackground(isCurrent(index) ? Color.accentColor.opacity(0.15) : Color.clear)
            }
            .id(line.id)
          }
        }
      }
      .onReceive(timer) { _ in
        currentTime = OnlineSourcesRuntime.shared.currentTime
        if let current = currentLineID() {
          withAnimation(.easeInOut(duration: 0.2)) {
            proxy.scrollTo(current, anchor: .center)
          }
        }
      }
    }
    .navigationTitle(transcript.title)
    .navigationBarTitleDisplayMode(.inline)
    .fileImporter(isPresented: $showTextPicker, allowedContentTypes: [.plainText, .text], allowsMultipleSelection: false) { result in
      switch result {
      case .success(let urls):
        guard let url = urls.first else { return }
        applyOriginal(url)
      case .failure(let error):
        errorText = error.localizedDescription
      }
    }
  }

  private func isCurrent(_ index: Int) -> Bool {
    guard index < transcript.lines.count else { return false }
    let line = transcript.lines[index]
    return currentTime >= line.start && currentTime < max(line.end, line.start + 0.2)
  }

  private func currentLineID() -> String? {
    transcript.lines.first(where: { currentTime >= $0.start && currentTime < max($0.end, $0.start + 0.2) })?.id
  }

  private func applyOriginal(_ url: URL) {
    errorText = nil
    statusText = "正在对齐原文…"
    let accessed = url.startAccessingSecurityScopedResource()
    defer { if accessed { url.stopAccessingSecurityScopedResource() } }

    let gb18030 = String.Encoding(rawValue: 0x80000632)
    guard let data = try? Data(contentsOf: url),
          let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: gb18030) else {
      statusText = nil
      errorText = "无法读取文本文件（请用 UTF-8 编码的 txt）"
      return
    }

    let aligned = TextAligner.align(originalText: text, asrLines: transcript.lines)
    transcript.lines = aligned
    transcript.aligned = true
    transcript.updatedAt = Date()
    TranscriptStore.shared.save(transcript)
    statusText = "已对齐 \(aligned.count) 段原文"
  }

  private func timeString(_ value: Double) -> String {
    guard value.isFinite, value >= 0 else { return "00:00" }
    let total = Int(value)
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let seconds = total % 60
    if hours > 0 {
      return String(format: "%d:%02d:%02d", hours, minutes, seconds)
    }
    return String(format: "%02d:%02d", minutes, seconds)
  }
}
