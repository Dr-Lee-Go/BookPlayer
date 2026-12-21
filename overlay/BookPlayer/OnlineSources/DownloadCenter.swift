//
//  DownloadCenter.swift
//  BookPlayer
//

import Combine
import Foundation

final class DownloadCenter: NSObject, ObservableObject, URLSessionDownloadDelegate {
  static let shared = DownloadCenter()

  enum State: String {
    case waiting
    case downloading
    case finished
    case failed
  }

  struct Item: Identifiable, Equatable {
    let id = UUID()
    let title: String
    var progress: Double = 0
    var state: State = .waiting
    var message: String = ""

    static func == (lhs: Item, rhs: Item) -> Bool {
      lhs.id == rhs.id && lhs.progress == rhs.progress && lhs.state == rhs.state && lhs.message == rhs.message
    }
  }

  @Published private(set) var items: [Item] = []

  private var session: URLSession!
  private var mapping: [Int: UUID] = [:]
  private let lock = NSLock()

  private override init() {
    super.init()
    let configuration = URLSessionConfiguration.default
    configuration.timeoutIntervalForRequest = 60
    configuration.timeoutIntervalForResource = 60 * 60
    session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
  }

  @discardableResult
  func enqueue(url: URL, title: String, headers: [String: String] = [:]) -> UUID? {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }

    var request = URLRequest(url: url)
    request.setValue(
      "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36",
      forHTTPHeaderField: "User-Agent"
    )
    for (key, value) in headers {
      request.setValue(value, forHTTPHeaderField: key)
    }

    let item = Item(title: trimmed, state: .waiting)
    DispatchQueue.main.async {
      self.items.insert(item, at: 0)
    }

    let task = session.downloadTask(with: request)
    lock.lock()
    mapping[task.taskIdentifier] = item.id
    lock.unlock()
    task.resume()
    return item.id
  }

  func enqueueQuark(item: QuarkItem) {
    enqueueQuark(fid: item.fid, title: item.name)
  }

  func enqueueQuark(fid: String, title: String) {
    Task { [weak self] in
      guard let self = self else { return }
      do {
        let url = try await QuarkClient.shared.downloadURL(fid: fid)
        DispatchQueue.main.async {
          self.enqueue(url: url, title: title, headers: ["Referer": "https://pan.quark.cn/"])
        }
      } catch {
        DispatchQueue.main.async {
          var failed = Item(title: title, state: .failed)
          failed.message = error.localizedDescription
          self.items.insert(failed, at: 0)
        }
      }
    }
  }

  func clearFinished() {
    items = items.filter { $0.state == .downloading || $0.state == .waiting }
  }

  private func update(id: UUID, progress: Double? = nil, state: State? = nil, message: String? = nil) {
    DispatchQueue.main.async {
      guard let index = self.items.firstIndex(where: { $0.id == id }) else { return }
      if let progress = progress { self.items[index].progress = progress }
      if let state = state { self.items[index].state = state }
      if let message = message { self.items[index].message = message }
    }
  }

  private func id(for task: URLSessionTask) -> UUID? {
    lock.lock()
    defer { lock.unlock() }
    return mapping[task.taskIdentifier]
  }

  func urlSession(_ session: URLSession,
                  downloadTask: URLSessionDownloadTask,
                  didWriteData bytesWritten: Int64,
                  totalBytesWritten: Int64,
                  totalBytesExpectedToWrite: Int64) {
    guard totalBytesExpectedToWrite > 0, let id = id(for: downloadTask) else { return }
    let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
    update(id: id, progress: progress, state: .downloading)
  }

  func urlSession(_ session: URLSession,
                  downloadTask: URLSessionDownloadTask,
                  didFinishDownloadingTo location: URL) {
    guard let id = id(for: downloadTask) else { return }
    let title = items.first(where: { $0.id == id })?.title ?? "audio"

    let sourceExtension = downloadTask.originalRequest?.url?.pathExtension.lowercased() ?? ""
    let cleanExtension = sourceExtension.isEmpty ? "mp3" : sourceExtension
    let destination = OSPaths.uniqueFileURL(in: OSPaths.importInbox, preferredName: title, pathExtension: cleanExtension)

    do {
      try FileManager.default.moveItem(at: location, to: destination)
      update(id: id, progress: 1, state: .finished, message: "已加入导入队列")
    } catch {
      update(id: id, state: .failed, message: error.localizedDescription)
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    guard let error = error, let id = id(for: task) else { return }
    update(id: id, state: .failed, message: error.localizedDescription)
  }
}
