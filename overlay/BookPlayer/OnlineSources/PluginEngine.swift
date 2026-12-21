//
//  PluginEngine.swift
//  BookPlayer
//
//  JavaScriptCore 沙箱
//
//  插件脚本需实现：
//    function search(keyword) -> [{ id, title, author, cover, description }]
//    function tracks(id)      -> [{ title, url, headers }]
//
//  宿主注入：httpGet / httpPost / log / b64Encode / b64Decode / match / matchAll
//

import Foundation
import JavaScriptCore

final class PluginEngine {
  let manifest: PluginManifest
  private let context: JSContext
  private let logHandler: (String) -> Void

  private static let defaultUserAgent =
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

  init(manifest: PluginManifest, script: String, logHandler: @escaping (String) -> Void = { _ in }) throws {
    guard let context = JSContext() else {
      throw PluginError.scriptError("无法创建 JavaScript 上下文")
    }
    self.manifest = manifest
    self.context = context
    self.logHandler = logHandler

    context.exceptionHandler = { _, exception in
      logHandler("JS exception: \(exception?.toString() ?? "unknown")")
    }

    let getBlock: @convention(block) (String, String?) -> String = { [weak self] url, headers in
      self?.request(method: "GET", url: url, body: nil, headersJSON: headers) ?? ""
    }
    let postBlock: @convention(block) (String, String?, String?) -> String = { [weak self] url, body, headers in
      self?.request(method: "POST", url: url, body: body, headersJSON: headers) ?? ""
    }
    let logBlock: @convention(block) (String) -> Void = { message in
      logHandler(message)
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

    context.setObject(unsafeBitCast(getBlock, to: AnyObject.self), forKeyedSubscript: "httpGet" as NSString)
    context.setObject(unsafeBitCast(postBlock, to: AnyObject.self), forKeyedSubscript: "httpPost" as NSString)
    context.setObject(unsafeBitCast(logBlock, to: AnyObject.self), forKeyedSubscript: "log" as NSString)
    context.setObject(unsafeBitCast(b64EncodeBlock, to: AnyObject.self), forKeyedSubscript: "b64Encode" as NSString)
    context.setObject(unsafeBitCast(b64DecodeBlock, to: AnyObject.self), forKeyedSubscript: "b64Decode" as NSString)
    context.setObject(unsafeBitCast(matchBlock, to: AnyObject.self), forKeyedSubscript: "match" as NSString)
    context.setObject(unsafeBitCast(matchAllBlock, to: AnyObject.self), forKeyedSubscript: "matchAll" as NSString)

    context.evaluateScript("var __plugin = { id: '\(manifest.id)', name: '\(manifest.name)' };")
    context.evaluateScript(script)

    if let exception = context.exception {
      let message = exception.toString() ?? "unknown"
      context.exception = nil
      throw PluginError.scriptError(message)
    }
  }

  func search(keyword: String) throws -> [PluginSearchItem] {
    let array = try callJSONFunction("search", argument: keyword)
    return array.compactMap { PluginSearchItem(json: $0) }
  }

  func tracks(id: String) throws -> [PluginTrack] {
    let array = try callJSONFunction("tracks", argument: id)
    let tracks = array.enumerated().compactMap { index, json in
      PluginTrack(json: json, index: index)
    }
    if tracks.isEmpty && !array.isEmpty {
      throw PluginError.badResponse("音轨缺少 url 字段")
    }
    return tracks
  }

  private func callJSONFunction(_ name: String, argument: String) throws -> [[String: Any]] {
    context.exception = nil
    context.setObject(argument, forKeyedSubscript: "__arg" as NSString)

    let script = """
    (function () {
      try {
        var fn = (typeof \(name) === 'function') ? \(name) : null;
        if (!fn) { return JSON.stringify({ __error: '插件未实现 \(name)()' }); }
        var out = fn(String(__arg));
        if (out === undefined || out === null) { return '[]'; }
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
      throw PluginError.badResponse(String(text.prefix(160)))
    }

    if let dict = object as? [String: Any], let error = dict["__error"] as? String {
      throw PluginError.scriptError(error)
    }

    guard let array = object as? [[String: Any]] else {
      throw PluginError.badResponse(String(text.prefix(160)))
    }

    return array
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
    let semaphore = DispatchSemaphore(value: 0)
    let task = URLSession.shared.dataTask(with: request) { data, _, _ in
      if let data = data { payload = data }
      semaphore.signal()
    }
    task.resume()
    _ = semaphore.wait(timeout: .now() + 40)

    return String(data: payload, encoding: .utf8) ?? ""
  }
}
