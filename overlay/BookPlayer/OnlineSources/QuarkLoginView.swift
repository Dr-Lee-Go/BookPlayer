//
//  QuarkLoginView.swift
//  BookPlayer
//
//  夸克网盘账号登录：内嵌网页完成手机号/扫码登录，然后从网页 Cookie 里抓取登录态
//

import SwiftUI
import WebKit

struct QuarkLoginView: View {
  var onFinish: (String?) -> Void

  @Environment(\.dismiss) private var dismiss

  @State private var capturedCookie: String = ""
  @State private var statusText = "请在下方页面登录夸克网盘（手机号/验证码或扫码）"

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 4) {
          Text(statusText)
            .font(.footnote)
            .foregroundColor(.secondary)
          if !capturedCookie.isEmpty {
            Text("已抓取登录态（\(capturedCookie.count) 字符）")
              .font(.caption2)
              .foregroundColor(.green)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)

        QuarkWebView { cookie in
          capturedCookie = cookie
          if !cookie.isEmpty {
            statusText = "已检测到登录态，点右上角「完成」保存"
          }
        }
      }
      .navigationTitle("夸克账号登录")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .navigationBarLeading) {
          Button("取消") {
            onFinish(nil)
            dismiss()
          }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
          Button("完成") {
            let cookie = capturedCookie.isEmpty ? QuarkWebView.lastKnownCookie : capturedCookie
            onFinish(cookie.isEmpty ? nil : cookie)
            dismiss()
          }
          .bold()
        }
      }
    }
  }
}

/// 内嵌网页：登录完成后自动抓取 quark 域下的 Cookie
struct QuarkWebView: UIViewRepresentable {
  static var lastKnownCookie: String = ""

  let onCookieChanged: (String) -> Void

  func makeCoordinator() -> Coordinator {
    Coordinator(onCookieChanged: onCookieChanged)
  }

  func makeUIView(context: Context) -> WKWebView {
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .default()

    let webView = WKWebView(frame: .zero, configuration: configuration)
    webView.navigationDelegate = context.coordinator
    webView.allowsBackForwardNavigationGestures = true
    webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    if let url = URL(string: "https://pan.quark.cn/") {
      webView.load(URLRequest(url: url))
    }
    return webView
  }

  func updateUIView(_ webView: WKWebView, context: Context) {}

  final class Coordinator: NSObject, WKNavigationDelegate {
    let onCookieChanged: (String) -> Void

    init(onCookieChanged: @escaping (String) -> Void) {
      self.onCookieChanged = onCookieChanged
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      harvest(from: webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
      PluginLog.shared.add("夸克登录页加载失败：\(error.localizedDescription)")
    }

    private func harvest(from webView: WKWebView) {
      webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
        let relevant = cookies.filter { $0.domain.contains("quark.cn") }
        guard !relevant.isEmpty else { return }

        var pairs: [String] = []
        var seen = Set<String>()
        for cookie in relevant.sorted(by: { $0.name < $1.name }) {
          if seen.contains(cookie.name) { continue }
          seen.insert(cookie.name)
          pairs.append("\(cookie.name)=\(cookie.value)")
        }
        let joined = pairs.joined(separator: "; ")
        QuarkWebView.lastKnownCookie = joined

        let hasLogin = relevant.contains { $0.name == "__puus" || $0.name == "__pus" }
        if hasLogin {
          DispatchQueue.main.async {
            self.onCookieChanged(joined)
          }
        }
      }
    }
  }
}
