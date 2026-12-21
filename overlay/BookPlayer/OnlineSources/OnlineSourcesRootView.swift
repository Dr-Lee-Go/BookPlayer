//
//  OnlineSourcesRootView.swift
//  BookPlayer
//
//  工具箱入口：书源 / 夸克网盘 / 下载 / 文稿 / 日志
//

import SwiftUI
import UIKit

struct OnlineSourcesRootView: View {
  @StateObject private var store = PluginStore()
  @ObservedObject private var log = PluginLog.shared

  var body: some View {
    NavigationStack {
      List {
        Section {
          NavigationLink {
            PluginsView()
          } label: {
            ToolRow(icon: "square.stack.3d.down.right",
                    title: "书源插件",
                    subtitle: "\(store.plugins.count) 个已安装")
          }

          NavigationLink {
            QuarkView()
          } label: {
            ToolRow(icon: "cloud",
                    title: "夸克网盘",
                    subtitle: QuarkClient.shared.hasCookie ? "已登录" : "未登录")
          }

          NavigationLink {
            DownloadsView()
          } label: {
            ToolRow(icon: "arrow.down.circle",
                    title: "下载中心",
                    subtitle: "\(DownloadCenter.shared.items.count) 个任务")
          }

          NavigationLink {
            TranscriptsView()
          } label: {
            ToolRow(icon: "text.book.closed",
                    title: "文稿（识别 / 原文对照）",
                    subtitle: "\(TranscriptStore.shared.transcripts.count) 份文稿")
          }
        } header: {
          Text("在线听书工具")
        } footer: {
          Text("下载与识别都在本机完成；下载的音频会自动进入书库。")
        }

        Section("运行日志") {
          NavigationLink {
            LogView()
          } label: {
            HStack {
              Image(systemName: "text.alignleft")
              Text("查看日志（\(log.entries.count) 条）")
            }
          }
        }
      }
      .navigationTitle("书源")
    }
    .environmentObject(store)
  }
}

private struct ToolRow: View {
  let icon: String
  let title: String
  let subtitle: String

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .frame(width: 24)
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
        Text(subtitle)
          .font(.caption)
          .foregroundColor(.secondary)
      }
    }
  }
}

struct LogView: View {
  @ObservedObject private var log = PluginLog.shared

  var body: some View {
    ScrollView {
      Text(log.dump.isEmpty ? "暂无日志" : log.dump)
        .font(.system(.caption, design: .monospaced))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .textSelection(.enabled)
    }
    .navigationTitle("运行日志")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        Button("清空") { log.clear() }
      }
    }
  }
}

/// 供 MainCoordinator 挂载成标签页
enum OnlineSourcesEntry {
  static func makeViewController() -> UIViewController {
    let controller = UIHostingController(rootView: OnlineSourcesRootView())
    controller.tabBarItem = UITabBarItem(
      title: "书源",
      image: UIImage(systemName: "square.stack.3d.down.right"),
      selectedImage: UIImage(systemName: "square.stack.3d.down.right.fill")
    )
    return controller
  }
}
