//
//  QuarkView.swift
//  BookPlayer
//
//  夸克网盘：账号登录 → 浏览目录 → 音频加入下载队列
//

import SwiftUI

struct QuarkView: View {
  private struct Crumb: Identifiable, Hashable {
    let fid: String
    let name: String
    var id: String { fid }
  }

  @ObservedObject private var downloads = DownloadCenter.shared

  @State private var showLogin = false
  @State private var showCookieEditor = false
  @State private var cookieInput = ""
  @State private var crumbs: [Crumb] = [Crumb(fid: "0", name: "根目录")]
  @State private var items: [QuarkItem] = []
  @State private var isLoading = false
  @State private var errorMessage: String?
  @State private var loaded = false

  private var currentFid: String { crumbs.last?.fid ?? "0" }

  var body: some View {
    List {
      Section {
        if QuarkClient.shared.hasCookie {
          HStack {
            Image(systemName: "person.crop.circle.badge.checkmark")
              .foregroundColor(.green)
            Text("已登录夸克网盘")
            Spacer()
            Button("重新登录") { showLogin = true }
              .font(.footnote)
          }
          Button("退出登录") {
            QuarkClient.shared.clear()
            items = []
            crumbs = [Crumb(fid: "0", name: "根目录")]
            errorMessage = nil
            PluginLog.shared.add("已清除夸克登录态")
          }
          .foregroundColor(.red)
        } else {
          Button {
            showLogin = true
          } label: {
            HStack {
              Image(systemName: "person.crop.circle")
              Text("账号登录夸克网盘")
            }
          }
        }
      } footer: {
        Text("登录在你自己的网页会话里完成，App 只读取登录后的 Cookie 保存在本机，不会上传到别处。")
          .font(.caption2)
      }

      Section {
        Button("手动粘贴 Cookie（备用）") {
          cookieInput = QuarkClient.shared.cookie
          showCookieEditor = true
        }
        .font(.footnote)
      }

      if let errorMessage = errorMessage {
        Section {
          Text(errorMessage)
            .font(.footnote)
            .foregroundColor(.red)
        }
      }

      if QuarkClient.shared.hasCookie {
        Section {
          if crumbs.count > 1 {
            Button {
              crumbs.removeLast()
              load()
            } label: {
              Label("返回上级", systemImage: "arrow.up.left")
            }
          }

          if isLoading {
            HStack {
              ProgressView()
              Text("读取中…")
                .font(.footnote)
                .foregroundColor(.secondary)
            }
          }

          ForEach(items) { item in
            if item.isFolder {
              Button {
                crumbs.append(Crumb(fid: item.fid, name: item.name))
                load()
              } label: {
                HStack {
                  Image(systemName: "folder")
                  Text(item.name)
                    .foregroundColor(.primary)
                  Spacer()
                  Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
              }
            } else {
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                  Text(item.name)
                  Text(item.sizeText)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                }
                Spacer()
                if item.isAudioCandidate {
                  Button {
                    downloads.enqueueQuark(item: item)
                    PluginLog.shared.add("已加入下载：\(item.name)")
                  } label: {
                    Image(systemName: "arrow.down.circle")
                  }
                  .buttonStyle(.borderless)
                } else {
                  Text("非音频")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                }
              }
            }
          }
        } header: {
          Text(crumbs.map { $0.name }.joined(separator: " / "))
        } footer: {
          Text("音频文件右侧箭头可加入下载队列，下载完成后自动导入书库。")
            .font(.caption2)
        }
      }
    }
    .navigationTitle("夸克网盘")
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        Button {
          load()
        } label: {
          Image(systemName: "arrow.clockwise")
        }
        .disabled(isLoading || !QuarkClient.shared.hasCookie)
      }
    }
    .sheet(isPresented: $showLogin) {
      QuarkLoginView { cookie in
        guard let cookie = cookie, !cookie.isEmpty else { return }
        QuarkClient.shared.cookie = cookie
        PluginLog.shared.add("夸克登录态已保存（\(cookie.count) 字符）")
        crumbs = [Crumb(fid: "0", name: "根目录")]
        load()
      }
    }
    .alert("夸克 Cookie", isPresented: $showCookieEditor) {
      TextField("__puus=...; __pus=...;", text: $cookieInput)
        .autocapitalization(.none)
        .disableAutocorrection(true)
      Button("保存") {
        QuarkClient.shared.cookie = cookieInput
        crumbs = [Crumb(fid: "0", name: "根目录")]
        load()
      }
      Button("取消", role: .cancel) {}
    } message: {
      Text("粘贴完整的 Cookie 请求头")
    }
    .onAppear {
      guard !loaded else { return }
      loaded = true
      if QuarkClient.shared.hasCookie {
        load()
      }
    }
  }

  private func load() {
    guard QuarkClient.shared.hasCookie else { return }
    isLoading = true
    errorMessage = nil
    let fid = currentFid
    Task {
      do {
        let page = try await QuarkClient.shared.list(fid: fid)
        await MainActor.run {
          items = page.items
          isLoading = false
          PluginLog.shared.add("夸克目录 \(fid) 共 \(page.items.count) 项")
        }
      } catch {
        await MainActor.run {
          items = []
          isLoading = false
          errorMessage = error.localizedDescription
          PluginLog.shared.add("夸克目录读取失败：\(error.localizedDescription)")
        }
      }
    }
  }
}
