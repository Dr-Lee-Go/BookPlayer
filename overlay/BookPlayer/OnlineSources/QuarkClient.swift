//
//  QuarkClient.swift
//  BookPlayer
//

import Foundation

struct QuarkItem: Identifiable, Hashable {
  let fid: String
  let name: String
  let isFolder: Bool
  let size: Int64
  let updatedAt: TimeInterval?

  var id: String { fid }

  var sizeText: String {
    guard size > 0 else { return "" }
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    return formatter.string(fromByteCount: size)
  }

  var isAudioCandidate: Bool {
    let audioExtensions: Set<String> = ["mp3", "m4a", "m4b", "aac", "flac", "wav", "ogg", "opus", "wma", "ape", "alac", "mka"]
    return audioExtensions.contains((name as NSString).pathExtension.lowercased())
  }
}

struct QuarkPage {
  let items: [QuarkItem]
  let total: Int
}

enum QuarkError: LocalizedError {
  case missingCookie
  case http(Int)
  case api(String)
  case decoding

  var errorDescription: String? {
    switch self {
    case .missingCookie:
      return "还没有填写夸克 Cookie"
    case .http(let code):
      return "夸克接口 HTTP \(code)"
    case .api(let message):
      return "夸克接口返回错误：\(message)"
    case .decoding:
      return "夸克接口返回内容无法解析"
    }
  }
}

final class QuarkClient {
  static let shared = QuarkClient()

  private let session: URLSession
  private let cookieKey = "os.quark.cookie"
  private let base = "https://drive-pc.quark.cn/1/clouddrive"

  private static let userAgent =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

  var cookie: String {
    get { UserDefaults.standard.string(forKey: cookieKey) ?? "" }
    set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: cookieKey) }
  }

  var hasCookie: Bool { !cookie.isEmpty }

  private init() {
    let configuration = URLSessionConfiguration.default
    configuration.timeoutIntervalForRequest = 30
    configuration.httpCookieAcceptPolicy = .never
    session = URLSession(configuration: configuration)
  }

  func list(fid: String, page: Int = 1, pageSize: Int = 100) async throws -> QuarkPage {
    var components = URLComponents(string: base + "/file/sort")
    components?.queryItems = [
      URLQueryItem(name: "pr", value: "ucpro"),
      URLQueryItem(name: "fr", value: "pc"),
      URLQueryItem(name: "pdir_fid", value: fid),
      URLQueryItem(name: "_page", value: String(page)),
      URLQueryItem(name: "_size", value: String(pageSize)),
      URLQueryItem(name: "_fetch_total", value: "1"),
      URLQueryItem(name: "_sort", value: "file_type:asc,updated_at:desc"),
      URLQueryItem(name: "uc_param_str", value: "")
    ]
    guard let url = components?.url else { throw QuarkError.decoding }

    let data = try await request(url: url, method: "GET", body: nil)
    return try Self.parseList(data)
  }

  func downloadURL(fid: String) async throws -> URL {
    guard let url = URL(string: base + "/file/download?pr=ucpro&fr=pc") else { throw QuarkError.decoding }
    let body = try JSONSerialization.data(withJSONObject: ["fids": [fid]])
    let data = try await request(url: url, method: "POST", body: body)

    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw QuarkError.decoding
    }
    if let message = Self.apiMessage(root) { throw QuarkError.api(message) }
    guard let payload = root["data"] as? [String: Any],
          let list = payload["list"] as? [[String: Any]],
          let first = list.first,
          let link = (first["download_url"] as? String) ?? (first["url"] as? String),
          let linkURL = URL(string: link) else {
      throw QuarkError.decoding
    }
    return linkURL
  }

  private func request(url: URL, method: String, body: Data?) async throws -> Data {
    guard hasCookie else { throw QuarkError.missingCookie }

    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
    request.setValue(cookie, forHTTPHeaderField: "Cookie")
    request.setValue("https://pan.quark.cn/", forHTTPHeaderField: "Referer")
    request.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
    request.setValue("https://pan.quark.cn", forHTTPHeaderField: "Origin")
    if let body = body {
      request.httpBody = body
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }

    let (data, response) = try await session.data(for: request)
    if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
      throw QuarkError.http(http.statusCode)
    }
    return data
  }

  private static func apiMessage(_ root: [String: Any]) -> String? {
    if let status = root["status"] as? Int, status != 200 {
      let code = (root["code"] as? String) ?? ""
      let message = (root["message"] as? String) ?? "status=\(status)"
      return code.isEmpty ? message : "\(code) \(message)"
    }
    if let code = root["code"] as? Int, code != 0 {
      return (root["message"] as? String) ?? "code=\(code)"
    }
    return nil
  }

  private static func parseList(_ data: Data) throws -> QuarkPage {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw QuarkError.decoding
    }
    if let message = apiMessage(root) { throw QuarkError.api(message) }

    guard let payload = root["data"] as? [String: Any] else { throw QuarkError.decoding }
    let rawList = (payload["list"] as? [[String: Any]]) ?? []
    var items: [QuarkItem] = []
    for raw in rawList {
      let fid = (raw["fid"] as? String) ?? ""
      let name = (raw["file_name"] as? String) ?? (raw["name"] as? String) ?? ""
      guard !fid.isEmpty, !name.isEmpty else { continue }
      let isFolder = (raw["dir"] as? Bool) ?? ((raw["file_type"] as? Int) == 0)
      let size = (raw["size"] as? Int64) ?? Int64((raw["size"] as? Int) ?? 0)
      let updated = (raw["updated_at"] as? TimeInterval) ?? (raw["update_at"] as? TimeInterval)
      items.append(QuarkItem(fid: fid, name: name, isFolder: isFolder, size: size, updatedAt: updated))
    }

    let metadata = payload["metadata"] as? [String: Any]
    let total = (metadata?["_total"] as? Int) ?? items.count
    return QuarkPage(items: items, total: total)
  }
}
