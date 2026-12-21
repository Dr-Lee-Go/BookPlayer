//
//  TranscriptsView.swift
//  BookPlayer
//
//  文稿列表：从本机音频做离线识别，生成可跟读的文稿
//

import SwiftUI
import UniformTypeIdentifiers

struct TranscriptsView: View {
  @StateObject private var store = TranscriptStore.shared
  @State private var showPicker = false
  @State private var isWorking = false
  @State private var statusText: String?
  @State private var errorText: String?

  var body: some View {
    List {
      Section {
        Button {
          showPicker = true
        } label: {
          HStack {
            Image(systemName: "waveform.badge.magnifyingglass")
            Text("选择音频生成文稿")
            Spacer()
            if isWorking { ProgressView() }
          }
        }
        .disabled(isWorking)

        if let statusText {
          Text(statusText).font(.footnote).foregroundColor(.secondary)
        }
        if let errorText {
          Text(errorText).font(.footnote).foregroundColor(.red)
        }
      } header: {
        Text("生成")
      }

      Section {
        if store.transcripts.isEmpty {
          Text("还没有文稿。先选一个音频文件（mp3 / m4a / m4b 等）做本机识别。")
            .font(.footnote)
            .foregroundColor(.secondary)
        } else {
          ForEach(store.transcripts) { transcript in
            NavigationLink {
              TranscriptDetailView(transcript: transcript)
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text(transcript.title).font(.body)
                Text("\(transcript.lines.count) 句 · \(transcript.aligned ? "已对齐原文" : "仅识别文本")")
                  .font(.caption)
                  .foregroundColor(.secondary)
              }
            }
            .swipeActions {
              Button(role: .destructive) {
                store.delete(transcript)
              } label: {
                Label("删除", systemImage: "trash")
              }
            }
          }
        }
      } header: {
        Text("我的文稿")
      }
    }
    .navigationTitle("文稿")
    .fileImporter(isPresented: $showPicker, allowedContentTypes: [.audio, .audiovisualContent], allowsMultipleSelection: false) { result in
      switch result {
      case .success(let urls):
        guard let url = urls.first else { return }
        startTranscribe(url)
      case .failure(let error):
        errorText = error.localizedDescription
      }
    }
  }

  private func startTranscribe(_ url: URL) {
    errorText = nil
    statusText = "正在识别（本机离线）…"
    isWorking = true

    let accessed = url.startAccessingSecurityScopedResource()
    let localURL = OSPaths.uniqueFileURL(in: OSPaths.cache, preferredName: url.deletingPathExtension().lastPathComponent, pathExtension: url.pathExtension)
    try? FileManager.default.removeItem(at: localURL)
    do {
      try FileManager.default.copyItem(at: url, to: localURL)
    } catch {
      errorText = "无法读取所选文件：\(error.localizedDescription)"
      isWorking = false
      statusText = nil
      if accessed { url.stopAccessingSecurityScopedResource() }
      return
    }
    if accessed { url.stopAccessingSecurityScopedResource() }

    SpeechTranscriber.shared.transcribe(audioURL: localURL, localeIdentifier: "zh-CN") { result in
      isWorking = false
      switch result {
      case .success(let lines):
        let title = localURL.deletingPathExtension().lastPathComponent
        let transcript = Transcript(
          id: "\(title)-\(Int(Date().timeIntervalSince1970))",
          title: title,
          audioName: localURL.lastPathComponent,
          aligned: false,
          updatedAt: Date(),
          lines: lines
        )
        TranscriptStore.shared.save(transcript)
        statusText = "已生成 \(lines.count) 句文稿，可在列表里打开对照原文"
      case .failure(let error):
        statusText = nil
        errorText = error.localizedDescription
      }
    }
  }
}
