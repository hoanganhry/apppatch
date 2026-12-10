//
//  ContainerDetailView.swift
//  worse_query
//
//  Single container: metadata, preference domains and entry points into the file browser.
//

import SwiftUI

struct ContainerDetailView: View {
    @EnvironmentObject private var model: AppModel
    @State private var record: ContainerRecord
    @State private var isMeasuring = false

    private let commonSubdirectories: [(String, String, String)] = [
        ("Library", "folder", "库目录"),
        ("Library/Preferences", "list.bullet.rectangle", "偏好设置"),
        ("Library/Caches", "externaldrive", "缓存"),
        ("Library/Application Support", "folder", "应用支持"),
        ("Documents", "doc.on.doc", "文档"),
        ("tmp", "hourglass", "临时文件"),
    ]

    init(record: ContainerRecord) {
        _record = State(initialValue: record)
    }

    var body: some View {
        List {
            Section {
                ForEach(basicItems) { item in
                    InfoRow(item: item)
                }
            } header: {
                Label("容器信息", systemImage: record.containerClass.symbol)
            }

            if !record.preferenceDomains.isEmpty {
                Section {
                    ForEach(record.preferenceDomains, id: \.self) { domain in
                        Text(domain)
                            .font(.caption.monospaced())
                    }
                } header: {
                    Label("偏好域", systemImage: "list.bullet")
                }
                .textSelection(.enabled)
            }

            Section {
                NavigationLink {
                    FileBrowserView(root: record.path, startPath: record.path, group: model.groupIdentifier)
                } label: {
                    Label("浏览容器根目录", systemImage: "folder")
                }

                ForEach(commonSubdirectories, id: \.0) { entry in
                    NavigationLink {
                        FileBrowserView(root: record.path,
                                        startPath: (record.path as NSString).appendingPathComponent(entry.0),
                                        group: model.groupIdentifier)
                    } label: {
                        Label(entry.2, systemImage: entry.1)
                    }
                }
            } header: {
                Label("文件浏览", systemImage: "doc.text.magnifyingglass")
            } footer: {
                Text("浏览器会在整个会话期间持有一个容器根扩展，因此子目录无需重复逃逸。")
            }

            Section {
                Button {
                    UIPasteboard.general.string = record.path
                } label: {
                    Label("复制容器路径", systemImage: "doc.on.doc")
                }

                Button {
                    remeasure()
                } label: {
                    HStack {
                        Label("重新测量占用", systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        if isMeasuring { ProgressView() }
                    }
                }
                .disabled(isMeasuring || !record.accessible)
            } footer: {
                if let note = record.note {
                    Text(note)
                        .foregroundStyle(.orange)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(record.displayIdentifier)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var basicItems: [InfoItem] {
        var items: [InfoItem] = [
            InfoItem("标识符", record.displayIdentifier, mono: true),
            InfoItem("类别", record.containerClass.title),
            InfoItem("路径", record.path, mono: true),
            InfoItem("可读", record.accessible ? "是" : "否"),
            InfoItem("占用", record.sizeDescription),
            InfoItem("文件项", Fmt.number(record.fileCount), footnote: record.sizeTruncated ? "统计在上限处截断" : nil),
            InfoItem("修改时间", Fmt.date(record.modified)),
        ]
        if let contentClass = record.contentClass {
            items.append(InfoItem("内容类", "\(contentClass)", footnote: "MCMMetadataContentClass", mono: true))
        }
        return items
    }

    private func remeasure() {
        isMeasuring = true
        let path = record.path
        let containerClass = record.containerClass
        let group = model.groupIdentifier
        let mode = model.flagsMode

        Task.detached(priority: .userInitiated) {
            let updated = ContainerScanner.inspect(path: path,
                                                   containerClass: containerClass,
                                                   group: group,
                                                   mode: mode,
                                                   needsOwnExtension: true,
                                                   options: ScanOptions())
            await MainActor.run {
                self.record = updated
                self.isMeasuring = false
            }
        }
    }
}
