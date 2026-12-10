//
//  ContainersView.swift
//  worse_query
//
//  Container inventory: scan controls, class grouping, search and navigation into file browsing.
//

import SwiftUI

struct ContainersView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var store: ContainerStore

    @State private var search = ""
    @State private var onlyAccessible = false
    @State private var showOptions = false
    @State private var sortBySize = false

    private var visibleRecords: [ContainerRecord] {
        var records = store.filtered(search: search, onlyAccessible: onlyAccessible)
        if sortBySize {
            records.sort { ($0.sizeBytes ?? 0) > ($1.sizeBytes ?? 0) }
        }
        return records
    }

    var body: some View {
        NavigationStack {
            List {
                summarySection

                ForEach(ContainerClass.allCases) { containerClass in
                    let records = visibleRecords.filter { $0.containerClass == containerClass }
                    if !records.isEmpty {
                        Section {
                            ForEach(records) { record in
                                NavigationLink {
                                    ContainerDetailView(record: record)
                                } label: {
                                    ContainerRow(record: record)
                                }
                            }
                        } header: {
                            HStack(spacing: 6) {
                                Image(systemName: containerClass.symbol)
                                    .font(.caption2)
                                Text(containerClass.title)
                                Text("\(records.count)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(Fmt.bytes(records.reduce(0) { $0 + ($1.sizeBytes ?? 0) }))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("容器")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "按标识或路径过滤")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("排序", selection: $sortBySize) {
                            Text("按标识排序").tag(false)
                            Text("按占用排序").tag(true)
                        }
                        Toggle("仅显示可读", isOn: $onlyAccessible)
                        Divider()
                        Button("扫描选项", systemImage: "slider.horizontal.3") { showOptions = true }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    if store.isScanning {
                        Button("取消", role: .destructive) { store.cancel() }
                    } else {
                        Button {
                            model.startScan()
                        } label: {
                            Label("扫描", systemImage: "magnifyingglass")
                        }
                    }
                }
            }
            .overlay {
                if store.records.isEmpty && !store.isScanning {
                    ContentUnavailableView {
                        Label("尚无容器数据", systemImage: "shippingbox")
                    } description: {
                        Text("点击右上角“扫描”，通过沙盒扩展枚举当前系统可达的容器。\n首次扫描某个容器根可能回退到 inode 枚举，耗时较长。")
                    } actions: {
                        Button("开始扫描") { model.startScan() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .safeAreaInset(edge: .top) {
                if store.isScanning {
                    scanBanner
                }
            }
            .sheet(isPresented: $showOptions) {
                ScanOptionsView(store: store, group: model.groupIdentifier)
            }
        }
    }

    // MARK: Summary

    private var summarySection: some View {
        Section {
            HStack(spacing: 12) {
                StatTile(title: "记录",
                         value: "\(store.records.count)",
                         detail: "可读 \(store.accessibleCount)",
                         symbol: "shippingbox",
                         tint: .blue)
                StatTile(title: "占用",
                         value: Fmt.bytes(store.totalBytes),
                         detail: store.summary.map { Fmt.duration($0.elapsed) } ?? "—",
                         symbol: "internaldrive",
                         tint: .green)
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            .listRowBackground(Color.clear)
        }
    }

    // MARK: Banner

    private var scanBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ProgressView(value: max(0.02, min(1, store.progress.fraction)))
                    .progressViewStyle(.linear)
                Text(Fmt.percent(store.progress.fraction))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 38)
            }
            HStack(spacing: 6) {
                Text(store.progress.phase.isEmpty ? "扫描中" : store.progress.phase)
                    .font(.caption.weight(.medium))
                Text(store.progress.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Text("\(store.records.count) 项")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }
}

// MARK: - Row

struct ContainerRow: View {
    let record: ContainerRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(record.displayIdentifier)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !record.accessible {
                    StatusPill(text: "不可读", symbol: "lock", tone: .warning)
                }
                Spacer(minLength: 0)
                Text(record.accessible ? Fmt.bytes(record.sizeBytes) : "—")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Text(record.path)
                .font(.caption2.monospaced())
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)

            HStack(spacing: 6) {
                if let contentClass = record.contentClass {
                    Text("class \(contentClass)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if let files = record.fileCount {
                    Text("\(files) 项")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if record.sizeTruncated {
                    Text("已截断")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                if !record.preferenceDomains.isEmpty {
                    Text("含 \(record.preferenceDomains.count) 个偏好域")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Scan options

struct ScanOptionsView: View {
    @ObservedObject var store: ContainerStore
    let group: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("容器类别") {
                    ForEach(ContainerClass.allCases) { containerClass in
                        Button {
                            store.toggle(containerClass)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: containerClass.symbol)
                                    .foregroundStyle(.tint)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(containerClass.title)
                                        .foregroundStyle(.primary)
                                    Text(containerClass.rootPath)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: store.selectedClasses.contains(containerClass) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(store.selectedClasses.contains(containerClass) ? Color.accentColor : .secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                Section("统计选项") {
                    Toggle("统计磁盘占用", isOn: Binding(
                        get: { store.options.measureSizes },
                        set: { store.options.measureSizes = $0 }
                    ))
                    Stepper("单项上限 \(store.options.sizeLimit) 项", value: Binding(
                        get: { store.options.sizeLimit },
                        set: { store.options.sizeLimit = $0 }
                    ), in: 2_000...200_000, step: 10_000)
                    Toggle("保留不可读容器", isOn: Binding(
                        get: { store.options.includeInaccessible },
                        set: { store.options.includeInaccessible = $0 }
                    ))
                }

                Section {
                    Text("App Group：\(group)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Text("目录扩展失败时会自动回退到 inode 枚举；上限为基线 inode + 65,536，可用“取消”随时中断。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("扫描选项")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
