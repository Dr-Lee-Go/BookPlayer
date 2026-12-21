//
//  PluginSearchView.swift
//  BookPlayer
//
//  单个书源的搜索 → 条目 → 音轨 → 下载
//

import SwiftUI

struct PluginSearchView: View {
  let plugin: InstalledPlugin

  @EnvironmentObject private var store: PluginStore

  @State private var keyword = ""
  @State private var results: [PluginSearchItem] = []
  @State private var isSearching = false
  @State private var errorMessage: String?
  @State private var selectedItem: PluginSearchItem?

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        TextField("关键词（可留空）", text: $keyword)
          .textFieldStyle(.roundedBorder)
          .autocapitalization(.none)
          .disableAutocorrection(true)
          .onSubmit { performSearch() }
        Button(action: performSearch) {
          if isSearching {
            ProgressView()
          } else {
            Text("搜索")
          }
        }
        .disabled(isSearching)
      }
      .padding(12)

      if let errorMessage = errorMessage {
        Text(errorMessage)
          .font(.footnote)
          .foregroundColor(.red)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 12)
          .padding(.bottom, 8)
      }

      List(results) { item in
        Button {
          selectedItem = item
        } label: {
          VStack(alignment: .leading, spacing: 4) {
            Text(item.title)
              .foregroundColor(.primary)
            if !item.author.isEmpty {
              Text(item.author)
                .font(.caption)
                .foregroundColor(.secondary)
            }
            if !item.detail.isEmpty {
              Text(item.detail)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(2)
            }
          }
          .padding(.vertical, 2)
        }
      }
      .listStyle(.plain)
      .overlay {
        if results.isEmpty && !isSearching {
          Text("搜索结果会显示在这里")
            .font(.footnote)
            .foregroundColor(.secondary)
        }
      }
    }
    .navigationTitle(plugin.manifest.name)
    .navigationBarTitleDisplayMode(.inline)
    .sheet(item: $selectedItem) { item in
      TrackListView(plugin: plugin, item: item)
        .environmentObject(store)
    }
  }

  private func performSearch() {
    let query = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    isSearching = true
    errorMessage = nil
    store.search(plugin: plugin, keyword: query) { result in
      isSearching = false
      switch result {
      case .success(let items):
        results = items
        if items.isEmpty {
          errorMessage = "没有搜索结果"
        }
      case .failure(let error):
        results = []
        errorMessage = error.localizedDescription
      }
    }
  }
}

private struct TrackListView: View {
  let plugin: InstalledPlugin
  let item: PluginSearchItem

  @EnvironmentObject private var store: PluginStore
  @Environment(\.dismiss) private var dismiss

  @State private var tracks: [PluginTrack] = []
  @State private var isLoading = true
  @State private var errorMessage: String?

  var body: some View {
    NavigationStack {
      List {
        if let errorMessage = errorMessage {
          Text(errorMessage)
            .font(.footnote)
            .foregroundColor(.red)
        }
        ForEach(tracks) { track in
          Button {
            if let url = URL(string: track.url) {
              DownloadCenter.shared.enqueue(
                url: url,
                title: track.title,
                headers: track.headers
              )
              PluginLog.shared.add("加入下载：\(track.title)")
            }
          } label: {
            HStack {
              Text(track.title)
                .foregroundColor(.primary)
              Spacer()
              Image(systemName: "arrow.down.circle")
            }
          }
        }
      }
      .overlay {
        if isLoading {
          ProgressView("正在解析音轨…")
        } else if tracks.isEmpty && errorMessage == nil {
          Text("没有音轨")
            .font(.footnote)
            .foregroundColor(.secondary)
        }
      }
      .navigationTitle(item.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .navigationBarTrailing) {
          Button("完成") { dismiss() }
        }
      }
      .onAppear(perform: loadTracks)
    }
  }

  private func loadTracks() {
    guard isLoading else { return }
    store.tracks(plugin: plugin, itemID: item.id) { result in
      isLoading = false
      switch result {
      case .success(let value):
        tracks = value
      case .failure(let error):
        errorMessage = error.localizedDescription
      }
    }
  }
}
