//
//  OnlineSourcesTab.swift
//  BookPlayer
//

import UIKit

/// 把「书源 / 夸克网盘 / 下载」挂成一个独立标签页。
extension MainCoordinator {
  func installOnlineSourcesTab(on tabBarController: UITabBarController) {
    var controllers = tabBarController.viewControllers ?? []
    let alreadyInstalled = controllers.contains { controller in
      controller.tabBarItem?.title == "书源"
    }
    guard !alreadyInstalled else { return }

    let controller: UIViewController
    if #available(iOS 16.0, *) {
      controller = OnlineSourcesEntry.makeViewController()
    } else {
      return
    }
    controllers.append(controller)
    tabBarController.setViewControllers(controllers, animated: false)
  }
}
