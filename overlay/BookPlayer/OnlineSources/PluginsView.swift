//
//  PluginsView.swift
//  BookPlayer
//
//  已安装书源列表 + 安装插件包 + 自检 + 运行日志
//

import SwiftUI
import UniformTypeIdentifiers

struct PluginsView: View {
  @EnvironmentObject private var store: PluginStore
  @ObservedObject private var log = PluginLog.shared

  @State private var showImporter = false
  @State private var showRemotePrompt = false
  @State private var showLog = false
  @State private var showReport = false
  @State private var remoteURL = ""
  @State private var alertMessage = ""
  @State private var showAlert = false

  var body: some View {
    List {
      Section {
        if store.plugins.isEmpty {
          Text("还没有书源。点右上角「+」导入插件包（zip/.jdr）；左滑某个插件可以「自检」。")
            .font(.footnote)
            .foregroundColor(.secondary)
        } else {
          ForEach(store.plugins) { plugin in
            NavigationLink {
              PluginSearchView(plugin: plugin)
            } label: {
              PluginRow(plugin: plugin)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
              Button(role: .destructive) {
                store.remove(plugin)
              } label: {
                Label("删除", systemImage: "trash")
              }
              Button {
                store.selfTest(plugin: plugin)
                showReport = true
              } label: {
                Label("自检", systemImage: "stethoscope")
              }
              .tint(.blue)
            }
          }
        }
      } header: {
        Text("已安装书源")
      } footer: {
        Text("插件包结构：manifest.json + main.js（可打包为 zip 并改名 .jdr）。脚本实现 search(keyword)；有目录时实现 tracks(id)。左滑可自检或删除。")
      }

      Section("诊断") {
        Button {
          guard let first = store.plugins.first else {
            alertMessage = "还没有插件可自检"
            showAlert = true
            return
          }
          store.selfTest(plugin: first)
          showReport = true
        } label: {
          HStack {
            Image(systemName: "stethoscope")
            Text("运行自检（\(store.plugins.first?.manifest.name ?? "无插件")）")
            Spacer()
            if store.isSelfTesting { ProgressView() }
          }
        }
        .disabled(store.isSelfTesting)

        Button {
          showLog = true
        } label: {
          HStack {
            Image(systemName: "text.alignleft")
            Text("查看运行日志（\(log.entries.count) 条）")
          }
        }
      }
    }
    .navigationTitle("书源")
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        Menu {
          Button("从文件安装插件包") { showImporter = true }
          Button("从链接安装插件包") { showRemotePrompt = true }
          Button("刷新列表") { store.reload() }
        } label: {
          Image(systemName: "plus.circle")
        }
      }
    }
    .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
      handleImport(result)
    }
    .sheet(isPresented: $showReport) {
      ReportSheet(title: "自检报告",
                  text: store.selfTestReport ?? (store.isSelfTesting ? "正在自检…" : "暂无报告"))
    }
    .sheet(isPresented: $showLog) {
      ReportSheet(title: "运行日志", text: log.dump.isEmpty ? "暂无日志" : log.dump)
    }
    .alert("从链接安装", isPresented: $showRemotePrompt) {
      TextField("https://example.com/source.jdr", text: $remoteURL)
        .keyboardType(.URL)
        .autocapitalization(.none)
      Button("安装") { installFromRemote() }
      Button("取消", role: .cancel) { remoteURL = "" }
    } message: {
      Text("粘贴插件包直链（.jdr / .zip）")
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
        let local = OSPaths.cache.appendingPathComponent("import-\(UUID().uuidString)-\(url.lastPathComponent)")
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

struct ReportSheet: View {
  let title: String
  let text: String

  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        Text(text)
          .font(.system(.footnote, design: .monospaced))
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(12)
          .textSelection(.enabled)
      }
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .navigationBarTrailing) {
          Button("关闭") { dismiss() }
        }
      }
    }
  }
}
