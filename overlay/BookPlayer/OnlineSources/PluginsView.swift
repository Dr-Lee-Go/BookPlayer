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
      InstalledPluginsSection(
        plugins: store.plugins,
        onDelete: { plugin in
          store.remove(plugin)
        },
        onSelfTest: { plugin in
          store.selfTest(plugin: plugin) { _ in }
          showReport = true
        }
      )

      DiagnosticsSection(
        firstName: store.plugins.first?.manifest.name,
        logCount: log.entries.count,
        isTesting: store.isSelfTesting,
        onSelfTest: runFirstSelfTest,
        onShowLog: { showLog = true }
      )
    }
    .navigationTitle("书源")
    .toolbar { toolbarContent }
    .fileImporter(
      isPresented: $showImporter,
      allowedContentTypes: [.item],
      allowsMultipleSelection: false,
      onCompletion: handleImport
    )
    .sheet(isPresented: $showReport) {
      ReportSheet(title: "自检报告", text: reportText)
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

  @ToolbarContentBuilder
  private var toolbarContent: some ToolbarContent {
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

  private var reportText: String {
    if let report = store.selfTestReport {
      return report
    }
    return store.isSelfTesting ? "正在自检…" : "暂无报告"
  }

  private func runFirstSelfTest() {
    guard let first = store.plugins.first else {
      alertMessage = "还没有插件可自检"
      showAlert = true
      return
    }
    store.selfTest(plugin: first) { _ in }
    showReport = true
  }

  private func handleImport(_ result: Result<[URL], Error>) {
    switch result {
    case .success(let urls):
      guard let url = urls.first else { return }
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      do {
        let local = OSPaths.cache
          .appendingPathComponent("import-\(UUID().uuidString)-\(url.lastPathComponent)")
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

// MARK: - 已安装列表

private struct InstalledPluginsSection: View {
  let plugins: [InstalledPlugin]
  let onDelete: (InstalledPlugin) -> Void
  let onSelfTest: (InstalledPlugin) -> Void

  var body: some View {
    Section {
      if plugins.isEmpty {
        Text("还没有书源。点右上角「+」导入插件包（zip/.jdr）；左滑某个插件可以「自检」。")
          .font(.footnote)
          .foregroundColor(.secondary)
      } else {
        ForEach(plugins) { plugin in
          row(for: plugin)
        }
      }
    } header: {
      Text("已安装书源")
    } footer: {
      Text("插件包结构：manifest.json + main.js（可打包为 zip 并改名 .jdr）。脚本实现 search(keyword)；有目录时实现 tracks(id)。左滑可自检或删除。")
    }
  }

  private func row(for plugin: InstalledPlugin) -> some View {
    NavigationLink {
      PluginSearchView(plugin: plugin)
    } label: {
      PluginRow(plugin: plugin)
    }
    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
      Button(role: .destructive) {
        onDelete(plugin)
      } label: {
        Label("删除", systemImage: "trash")
      }
      Button {
        onSelfTest(plugin)
      } label: {
        Label("自检", systemImage: "stethoscope")
      }
      .tint(.blue)
    }
  }
}

// MARK: - 诊断

private struct DiagnosticsSection: View {
  let firstName: String?
  let logCount: Int
  let isTesting: Bool
  let onSelfTest: () -> Void
  let onShowLog: () -> Void

  var body: some View {
    Section("诊断") {
      Button(action: onSelfTest) {
        HStack {
          Image(systemName: "stethoscope")
          Text("运行自检（\(firstName ?? "无插件")）")
          Spacer()
          if isTesting {
            ProgressView()
          }
        }
      }
      .disabled(isTesting)

      Button(action: onShowLog) {
        HStack {
          Image(systemName: "text.alignleft")
          Text("查看运行日志（\(logCount) 条）")
        }
      }
    }
  }
}

// MARK: - 行

private struct PluginRow: View {
  let plugin: InstalledPlugin

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(plugin.manifest.name)
        .font(.body)
      metaLine
      descriptionLine
    }
    .padding(.vertical, 2)
  }

  private var metaLine: some View {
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
  }

  @ViewBuilder
  private var descriptionLine: some View {
    if let description = plugin.manifest.description, !description.isEmpty {
      Text(description)
        .font(.caption2)
        .foregroundColor(.secondary)
        .lineLimit(2)
    }
  }
}

// MARK: - 文本报告页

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
