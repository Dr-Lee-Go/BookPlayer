//
//  OnlineSourcesRootView.swift
//  BookPlayer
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
    }
    .environmentObject(store)
  }
}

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
