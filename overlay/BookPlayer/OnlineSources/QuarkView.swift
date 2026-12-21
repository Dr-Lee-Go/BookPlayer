//
//  QuarkView.swift
//  BookPlayer
//

import SwiftUI

struct QuarkView: View {
  private struct Crumb: Identifiable, Hashable {
    let fid: String
    let name: String
    var id: String { fid }
  }

  @ObservedObject private var downloads = DownloadCenter.shared

  @State private var cookieInput = ""
  @State private var showCookieEditor = false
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
            Image(systemName: "checkmark.seal.fill")
              .foregroundColor(.green)
            Text("已保存 Cookie")
            Spacer()
            Button("更换") {
              cookieInput = ""
              showCookieEditor = true
            }
            .font(.footnote)
          }
        } else {
          Button("填写夸克 Cookie") {
            showCookieEditor = true
          }
        }
      } footer: {
        Text("在电脑浏览器登录 pan.quark.cn，开发者工具里复制请求头 Cookie 整串粘贴进来。Cookie 只保存在本机。")
          .font(.caption2)
      }

      if let errorMessage = errorMessage {
        Section {
          Text(errorMessage)
            .font(.footnote)
            .foregroundColor(.red)
        }
      }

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
        Text("只列出当前目录；音频文件右侧箭头可直接加入下载队列。")
          .font(.caption2)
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
        }
      } catch {
        await MainActor.run {
          items = []
          isLoading = false
          errorMessage = error.localizedDescription
        }
      }
    }
  }
}
