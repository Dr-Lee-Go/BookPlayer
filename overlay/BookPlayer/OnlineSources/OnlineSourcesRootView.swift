//
//  OnlineSourcesRootView.swift
//  BookPlayer
//
//  在线书源 / 夸克网盘 / 下载 / 文稿 四个页面的容器
//

import SwiftUI
import UIKit

struct OnlineSourcesRootView: View {
  @StateObject private var store = PluginStore()

  var body: some View {
    TabView {
      NavigationStack {
        PluginsView()
      }
      .tabItem {
        Label("书源", systemImage: "square.stack.3d.down.right")
      }

      NavigationStack {
        QuarkView()
      }
      .tabItem {
        Label("夸克网盘", systemImage: "cloud")
      }

      NavigationStack {
        DownloadsView()
      }
      .tabItem {
        Label("下载", systemImage: "arrow.down.circle")
      }

      NavigationStack {
        TranscriptsView()
      }
      .tabItem {
        Label("文稿", systemImage: "text.book.closed")
      }
    }
    .environmentObject(store)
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
