//
//  DownloadsView.swift
//  BookPlayer
//

import SwiftUI

struct DownloadsView: View {
  @ObservedObject private var center = DownloadCenter.shared

  var body: some View {
    List {
      if center.items.isEmpty {
        Text("暂无下载任务。书源音轨或夸克网盘选中的音频会出现在这里。")
          .font(.footnote)
          .foregroundColor(.secondary)
      } else {
        ForEach(center.items) { item in
          VStack(alignment: .leading, spacing: 6) {
            Text(item.title)
              .lineLimit(2)
            switch item.state {
            case .waiting:
              Text("等待中")
                .font(.caption2)
                .foregroundColor(.secondary)
            case .downloading:
              ProgressView(value: item.progress)
            case .finished:
              Text(item.message.isEmpty ? "已完成" : item.message)
                .font(.caption2)
                .foregroundColor(.green)
            case .failed:
              Text(item.message.isEmpty ? "失败" : item.message)
                .font(.caption2)
                .foregroundColor(.red)
            }
          }
          .padding(.vertical, 2)
        }
      }
    }
    .navigationTitle("下载")
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        Button("清理") { center.clearFinished() }
          .font(.footnote)
      }
    }
  }
}
