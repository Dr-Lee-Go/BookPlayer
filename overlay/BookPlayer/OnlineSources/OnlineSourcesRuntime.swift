//
//  OnlineSourcesRuntime.swift
//  BookPlayer
//
//  全局弱引用持有播放器，供「文稿」页面跟随播放进度高亮
//

import Foundation

final class OnlineSourcesRuntime {
  static let shared = OnlineSourcesRuntime()

  weak var playerManager: PlayerManagerProtocol?

  private init() {}

  var currentTime: Double {
    playerManager?.currentItem?.currentTime ?? 0
  }

  var isPlaying: Bool {
    playerManager?.isPlaying ?? false
  }

  var currentFileName: String? {
    playerManager?.currentItem?.filename
  }

  func jump(to time: Double) {
    playerManager?.jumpTo(time, recordBookmark: false)
  }
}
