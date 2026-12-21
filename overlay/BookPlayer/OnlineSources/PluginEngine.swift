//
//  PluginEngine.swift
//  BookPlayer
//
//  JavaScriptCore 沙箱：跑插件里的脚本
//  兼容多类写法：search/searchBook/searchBooks/find；tracks/chapters/getChapters/chapterList
//  返回结构：数组，或 { data | list | items | results | books: [...] }
//

import Foundation
import JavaScriptCore

final class PluginEngine {
  let manifest: PluginManifest
  private let context: JSContext
  private let logHandler: (String) -> Void
  private let dataDirectory: URL

  private static let searchNames = ["search", "searchBook", "searchBooks", "find", "search_books"]
  private static let trackNames = ["tracks", "chapters", "getChapters", "chapterList", "getTracks", "bookChapters"]

  private static let defaultUserAgent =
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

  init(manifest: PluginManifest,
       script: String,
       dataDirectory: URL,
       logHandler: @escaping (String) -> Void = { _ in }) throws {
    guard let context = JSContext() else {
      throw PluginError.scriptError("无法创建 JavaScript 上下文")
    }
    self.manifest = manifest
    self.context = context
    self.logHandler = logHandler
    self.dataDirectory = dataDirectory

    context.exceptionHandler = { _, exception in
      logHandler("JS 异常：\(exception?.toString() ?? "unknown")")
    }

    let getBlock: @convention(block) (String, String?) -> String = { [weak self] url, headers in
      self?.request(method: "GET", url: url, body: nil, headersJSON: headers) ?? ""
    }
    let postBlock: @convention(block) (String, String?, String?) -> String = { [weak self] url, body, headers in
      self?.request(method: "POST", url: url, body: body, headersJSON: headers) ?? ""
    }
    let logBlock: @convention(block) (String) -> Void = { message in
      logHandler("[js] \(message)")
    }
    let b64EncodeBlock: @convention(block) (String) -> String = { value in
      Data(value.utf8).base64EncodedString()
    }
    let b64DecodeBlock: @convention(block) (String) -> String = { value in
      guard let data = Data(base64Encoded: value) else { return "" }
      return String(data: data, encoding: .utf8) ?? ""
    }
    let matchBlock: @convention(block) (String, String) -> String = { text, pattern in
      guard let regex = try? NSRegularExpression(pattern: pattern) else { return "" }
      let range = NSRange(text.startIndex..<text.endIndex, in: text)
      guard let result = regex.firstMatch(in: text, range: range) else { return "" }
      let groupRange = result.numberOfRanges > 1 ? result.range(at: 1) : result.range(at: 0)
      guard let swiftRange = Range(groupRange, in: text) else { return "" }
      return String(text[swiftRange])
    }
    let matchAllBlock: @convention(block) (String, String) -> String = { text, pattern in
      guard let regex = try? NSRegularExpression(pattern: pattern) else { return "[]" }
      let range = NSRange(text.startIndex..<text.endIndex, in: text)
      let matches = regex.matches(in: text, range: range)
      var results: [String] = []
      for match in matches {
        let groupRange = match.numberOfRanges > 1 ? match.range(at: 1) : match.range(at: 0)
        if let swiftRange = Range(groupRange, in: text) {
          results.append(String(text[swiftRange]))
        }
      }
      guard let data = try? JSONSerialization.data(withJSONObject: results),
            let json = String(data: data, encoding: .utf8) else { return "[]" }
      return json
    }
    let cookieBlock: @convention(block) () -> String = { [weak self] in
      self?.storedCookie() ?? ""
    }
    let saveCookieBlock: @convention(block) (String) -> Void = { [weak self] value in
      self?.storeCookie(value)
    }

    context.setObject(unsafeBitCast(getBlock, to: AnyObject.self), forKeyedSubscript: "httpGet" as NSString)
    context.setObject(unsafeBitCast(postBlock, to: AnyObject.self), forKeyedSubscript: "httpPost" as NSString)
    context.setObject(unsafeBitCast(logBlock, to: AnyObject.self), forKeyedSubscript: "log" as NSString)
    context.setObject(unsafeBitCast(b64EncodeBlock, to: AnyObject.self), forKeyedSubscript: "b64Encode" as NSString)
    context.setObject(unsafeBitCast(b64DecodeBlock, to: AnyObject.self), forKeyedSubscript: "b64Decode" as NSString)
    context.setObject(unsafeBitCast(matchBlock, to: AnyObject.self), forKeyedSubscript: "match" as NSString)
    context.setObject(unsafeBitCast(matchAllBlock, to: AnyObject.self), forKeyedSubscript: "matchAll" as NSString)
    context.setObject(unsafeBitCast(cookieBlock, to: AnyObject.self), forKeyedSubscript: "cookie" as NSString)
    context.setObject(unsafeBitCast(saveCookieBlock, to: AnyObject.self), forKeyedSubscript: "saveCookie" as NSString)

    context.evaluateScript("var __pluginId = '\(manifest.id)';")
    context.evaluateScript(script)

    if let exception = context.exception {
      let message = exception.toString() ?? "unknown"
      context.exception = nil
      throw PluginError.scriptError(message)
    }

    let definedSearch = Self.searchNames.filter { isFunctionDefined($0) }
    let definedTracks = Self.trackNames.filter { isFunctionDefined($0) }
    logHandler("脚本已加载：search=\(definedSearch) tracks=\(definedTracks)")
    if definedSearch.isEmpty && definedTracks.isEmpty {
      throw PluginError.scriptError("脚本里没有可用的搜索函数（需要 search(keyword) 或 searchBook(keyword)）")
    }
  }

  // MARK: - 对外接口

  func search(keyword: String) throws -> [PluginSearchItem] {
    let raw = try callFirst(names: Self.searchNames, argument: keyword, label: "搜索")
    let array = Self.unwrapArray(raw)
    logHandler("搜索「\(keyword)」返回 \(array.count) 条")
    return array.compactMap { PluginSearchItem(json: $0) }
  }

  func tracks(id: String) throws -> [PluginTrack] {
    let raw = try callFirst(names: Self.trackNames, argument: id, label: "目录")
    let array = Self.unwrapArray(raw)
    logHandler("目录「\(id)」返回 \(array.count) 条")
    let tracks = array.enumerated().compactMap { index, json in
      PluginTrack(json: json, index: index)
    }
    if tracks.isEmpty && !array.isEmpty {
      throw PluginError.badResponse("音轨里没有可用的 url/play_url 字段")
    }
    return tracks
  }

  // MARK: - 内部

  private func isFunctionDefined(_ name: String) -> Bool {
    let value = context.evaluateScript("typeof \(name) === 'function'")
    return value?.toBool() ?? false
  }

  private func callFirst(names: [String], argument: String, label: String) throws -> Any {
    let candidates = names.filter { isFunctionDefined($0) }
    guard let name = candidates.first else {
      throw PluginError.scriptError("插件没有实现 \(names.joined(separator: " / ")) 中的任何一个（\(label)）")
    }

    context.exception = nil
    context.setObject(argument, forKeyedSubscript: "__arg" as NSString)

    let script = """
    (function () {
      try {
        var fn = (typeof \(name) === 'function') ? \(name) : null;
        if (!fn) { return JSON.stringify({ __error: '插件未实现 \(name)()' }); }
        var out = fn(String(__arg));
        if (out === undefined || out === null) { return '[]'; }
        if (typeof out === 'string') {
          var trimmed = out.trim();
          try { return JSON.stringify(JSON.parse(trimmed)); }
          catch (e) { return JSON.stringify({ __error: '返回的不是 JSON：' + trimmed.slice(0, 120) }); }
        }
        return JSON.stringify(out);
      } catch (e) {
        return JSON.stringify({ __error: String(e && e.message ? e.message : e) });
      }
    })()
    """

    guard let value = context.evaluateScript(script), let text = value.toString() else {
      let message = context.exception?.toString() ?? "脚本无返回值"
      context.exception = nil
      throw PluginError.scriptError(message)
    }

    guard let data = text.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) else {
      throw PluginError.badResponse(String(text.prefix(180)))
    }

    if let dict = object as? [String: Any], let error = dict["__error"] as? String {
      throw PluginError.scriptError(error)
    }

    return object
  }

  private static func unwrapArray(_ object: Any) -> [[String: Any]] {
    if let array = object as? [[String: Any]] { return array }
    if let array = object as? [Any] {
      return array.compactMap { $0 as? [String: Any] }
    }
    if let dict = object as? [String: Any] {
      for key in ["data", "list", "items", "results", "books", "result", "rows", "content"] {
        if let nested = dict[key] {
          let unwrapped = unwrapArray(nested)
          if !unwrapped.isEmpty { return unwrapped }
        }
      }
      if dict["id"] != nil || dict["url"] != nil || dict["title"] != nil || dict["name"] != nil {
        return [dict]
      }
    }
    return []
  }

  private func request(method: String, url: String, body: String?, headersJSON: String?) -> String {
    guard let requestURL = URL(string: url) else { return "" }

    var request = URLRequest(url: requestURL)
    request.httpMethod = method
    request.timeoutInterval = 30
    request.setValue(Self.defaultUserAgent, forHTTPHeaderField: "User-Agent")

    if let headersJSON = headersJSON,
       let data = headersJSON.data(using: .utf8),
       let object = try? JSONSerialization.jsonObject(with: data),
       let dict = object as? [String: Any] {
      for (key, value) in dict {
        request.setValue(String(describing: value), forHTTPHeaderField: key)
      }
    }

    if let body = body, method != "GET" {
      request.httpBody = body.data(using: .utf8)
    }

    var payload = Data()
    var statusCode = 0
    let semaphore = DispatchSemaphore(value: 0)
    let task = URLSession.shared.dataTask(with: request) { data, response, _ in
      if let data = data { payload = data }
      if let http = response as? HTTPURLResponse { statusCode = http.statusCode }
      semaphore.signal()
    }
    task.resume()
    _ = semaphore.wait(timeout: .now() + 40)

    logHandler("\(method) \(String(url.prefix(120))) -> \(statusCode) \(payload.count)B")
    return String(data: payload, encoding: .utf8) ?? ""
  }

  // MARK: - 插件 Cookie 存储

  private var cookieFileURL: URL {
    dataDirectory.appendingPathComponent("cookie.txt")
  }

  private func storedCookie() -> String {
    (try? String(contentsOf: cookieFileURL, encoding: .utf8)) ?? ""
  }

  private func storeCookie(_ value: String) {
    OSPaths.ensure(dataDirectory)
    try? value.write(to: cookieFileURL, atomically: true, encoding: .utf8)
  }
}
