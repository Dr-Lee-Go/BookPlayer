//
//  PluginsView.swift
//  BookPlayer
//

import SwiftUI
import UniformTypeIdentifiers

struct PluginsView: View {
  @EnvironmentObject private var store: PluginStore

  @State private var showImporter = false
  @State private var showRemotePrompt = false
  @State private var remoteURL = ""
  @State private var alertMessage = ""
  @State private var showAlert = false

  var body: some View {
    List {
      Section {
        if store.plugins.isEmpty {
          Text("还没有书源。可用工具栏的「安装」导入 .jdr 插件包，或先试用内置的示例源。")
            .font(.footnote)
            .foregroundColor(.secondary)
        } else {
          ForEach(store.plugins) { plugin in
            NavigationLink {
              PluginSearchView(plugin: plugin)
            } label: {
              PluginRow(plugin: plugin)
            }
          }
          .onDelete { indexSet in
            for index in indexSet {
              store.remove(store.plugins[index])
            }
          }
        }
      } header: {
        Text("已安装书源")
      } footer: {
        Text("插件包结构：manifest.json + main.js，打包成 zip 后改名为 .jdr。脚本需实现 search(keyword) 与 tracks(id)。")
      }

      Section("说明") {
        Text("· 宿主注入 httpGet / httpPost / match / matchAll / b64Encode / b64Decode 等函数。")
        Text("· 下载的音轨会落到文稿目录根下，由 BookPlayer 原有导入流程自动入库。")
      }
      .font(.footnote)
      .foregroundColor(.secondary)
    }
    .navigationTitle("书源")
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        Menu {
          Button("从文件安装 .jdr") { showImporter = true }
          Button("从链接安装 .jdr") { showRemotePrompt = true }
          Button("刷新列表") { store.reload() }
        } label: {
          Image(systemName: "plus.circle")
        }
      }
    }
    .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip, .data], allowsMultipleSelection: false) { result in
      handleImport(result)
    }
    .alert("从链接安装", isPresented: $showRemotePrompt) {
      TextField("https://example.com/source.jdr", text: $remoteURL)
        .keyboardType(.URL)
        .autocapitalization(.none)
      Button("安装") { installFromRemote() }
      Button("取消", role: .cancel) { remoteURL = "" }
    } message: {
      Text("粘贴 .jdr 插件包的直链地址")
    }
    .alert("提示", isPresented: $showAlert) {
      Button("好", role: .cancel) {}
    } message: {
      Text(alertMessage)
    }
  }

  private func handleImport(_ result: Result<[URL], Error>) {
    switch result {
    case .success(let urls):
      guard let url = urls.first else { return }
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      do {
        let local = OSPaths.cache.appendingPathComponent(url.lastPathComponent)
        if FileManager.default.fileExists(atPath: local.path) {
          try FileManager.default.removeItem(at: local)
        }
        try FileManager.default.copyItem(at: url, to: local)
        try store.install(localFile: local)
        try? FileManager.default.removeItem(at: local)
        alertMessage = "安装成功"
      } catch {
        alertMessage = error.localizedDescription
      }
      showAlert = true
    case .failure(let error):
      alertMessage = error.localizedDescription
      showAlert = true
    }
  }

  private func installFromRemote() {
    let trimmed = remoteURL.trimmingCharacters(in: .whitespacesAndNewlines)
    remoteURL = ""
    guard let url = URL(string: trimmed), let scheme = url.scheme, scheme.hasPrefix("http") else {
      alertMessage = "链接无效"
      showAlert = true
      return
    }
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try store.install(remoteURL: url)
        DispatchQueue.main.async {
          alertMessage = "安装成功"
          showAlert = true
        }
      } catch {
        DispatchQueue.main.async {
          alertMessage = error.localizedDescription
          showAlert = true
        }
      }
    }
  }
}

private struct PluginRow: View {
  let plugin: InstalledPlugin

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(plugin.manifest.name)
        .font(.body)
      HStack(spacing: 8) {
        if let version = plugin.manifest.version {
          Text("v\(version)")
        }
        if let author = plugin.manifest.author, !author.isEmpty {
          Text(author)
        }
        if plugin.manifest.requiresLogin {
          Text("需登录")
        }
      }
      .font(.caption)
      .foregroundColor(.secondary)

      if let description = plugin.manifest.description, !description.isEmpty {
        Text(description)
          .font(.caption2)
          .foregroundColor(.secondary)
          .lineLimit(2)
      }
    }
    .padding(.vertical, 2)
  }
}
