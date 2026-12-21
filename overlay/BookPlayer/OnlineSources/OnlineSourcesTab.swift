import UIKit

/// 把「书源 / 夸克网盘 / 下载 / 文稿」挂成一个独立标签页。
/// 由 CI 脚本在 MainCoordinator.start() 里插入一次调用，避免改动大量既有代码。
extension MainCoordinator {
  func installOnlineSourcesTab(on tabBarController: UITabBarController) {
    OnlineSourcesRuntime.shared.playerManager = self.playerManager

    var controllers = tabBarController.viewControllers ?? []
    let alreadyInstalled = controllers.contains { controller in
      controller.tabBarItem?.title == "书源"
    }
    guard !alreadyInstalled else { return }

    let controller = OnlineSourcesEntry.makeViewController()
    controllers.append(controller)
    tabBarController.setViewControllers(controllers, animated: false)
  }
}
