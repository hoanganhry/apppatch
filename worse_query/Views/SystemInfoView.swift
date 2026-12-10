//
//  SystemInfoView.swift
//  worse_query
//
//  Full system information browser. Sections come from SystemInfoCollector, plus a container
//  inventory summary once a scan has run.
//

import SwiftUI

struct SystemInfoView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var store: ContainerStore
    @State private var search = ""

    private var filteredSections: [InfoSection] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return model.systemSections }
        return model.systemSections.compactMap { section in
            let items = section.items.filter {
                $0.label.localizedCaseInsensitiveContains(query)
                    || $0.value.localizedCaseInsensitiveContains(query)
            }
            if items.isEmpty && !section.title.localizedCaseInsensitiveContains(query) {
                return nil
            }
            return InfoSection(section.title, symbol: section.symbol, items: items.isEmpty ? section.items : items)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filteredSections) { section in
                    Section {
                        ForEach(section.items) { item in
                            InfoRow(item: item)
                        }
                    } header: {
                        Label(section.title, systemImage: section.symbol)
                            .font(.footnote.weight(.semibold))
                    }
                }

                if let summary = store.summary {
                    Section {
                        ForEach(ContainerClass.allCases) { containerClass in
                            let count = summary.count(for: containerClass)
                            if count > 0 {
                                HStack {
                                    Label(containerClass.title, systemImage: containerClass.symbol)
                                        .font(.subheadline)
                                    Spacer()
                                    Text("\(count) 个 · \(Fmt.bytes(summary.bytes(for: containerClass)))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        KeyValueLine(key: "合计占用", value: Fmt.bytes(summary.bytes))
                        KeyValueLine(key: "扫描耗时", value: Fmt.duration(summary.elapsed))
                    } header: {
                        Label("容器统计", systemImage: "shippingbox")
                            .font(.footnote.weight(.semibold))
                    } footer: {
                        Text("统计来自最近一次容器扫描（\(Fmt.date(summary.finishedAt))）。")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("系统信息")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索标签或数值")
            .refreshable { model.refreshSystemInfo() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("刷新", systemImage: "arrow.clockwise") { model.refreshSystemInfo() }
                        Button("导出 JSON", systemImage: "square.and.arrow.up") { model.exportReport() }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                    Text("更新于 \(Fmt.date(model.lastRefresh))")
                    Spacer()
                    Text("\(model.systemSections.reduce(0) { $0 + $1.items.count }) 项")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(.bar)
            }
            .sheet(item: $model.exportURL) { item in
                NavigationStack {
                    VStack(spacing: 16) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 44))
                            .foregroundStyle(.tint)
                        Text(item.url.lastPathComponent)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        ShareLink(item: item.url) {
                            Label("分享 / 存储到文件", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.horizontal, 24)
                    }
                    .padding(24)
                    .navigationTitle("导出")
                    .navigationBarTitleDisplayMode(.inline)
                }
                .presentationDetents([.height(260)])
            }
        }
    }
}
