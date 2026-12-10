//
//  FileBrowserView.swift
//  worse_query
//
//  Drill-down browser for an escaped container. Keeps one extension for the whole session.
//

import SwiftUI

struct FileBrowserView: View {
    @StateObject private var browser: FileBrowser
    @State private var preview: FilePreview?

    init(root: String, startPath: String, group: String) {
        _browser = StateObject(wrappedValue: FileBrowser(root: root, startPath: startPath, group: group))
    }

    var body: some View {
        List {
            if let error = browser.errorText {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }

            if browser.items.isEmpty && browser.errorText == nil {
                Section {
                    HStack {
                        ProgressView()
                        Text(browser.isLoading ? "读取中…" : "目录为空")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Section {
                    ForEach(browser.items) { node in
                        Button {
                            if node.isDirectory {
                                browser.enter(node)
                            } else {
                                preview = FileBrowser.preview(of: node)
                            }
                        } label: {
                            FileRow(node: node)
                        }
                        .buttonStyle(.plain)
                    }
                } footer: {
                    Text("\(browser.items.count) 项 · \(browser.isEscaped ? "扩展已持有" : "扩展未持有")")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle((browser.currentPath as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) {
            breadcrumb
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("刷新", systemImage: "arrow.clockwise") { browser.reload() }
                    Button("上一级", systemImage: "arrow.up") { browser.goUp() }
                        .disabled(!browser.canGoUp)
                    Button("回到容器根", systemImage: "house") { browser.go(to: browser.root) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onAppear { browser.open() }
        .onDisappear { browser.close() }
        .sheet(item: $preview) { value in
            FilePreviewView(preview: value)
        }
    }

    // MARK: Breadcrumb

    private var breadcrumb: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    ForEach(Array(browser.breadcrumbs.enumerated()), id: \.offset) { index, path in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.tertiary)
                        }
                        let name = (path as NSString).lastPathComponent
                        Button {
                            browser.go(to: path)
                        } label: {
                            Text(name)
                                .font(.caption2.monospaced())
                                .lineLimit(1)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(
                                    index == browser.breadcrumbs.count - 1
                                        ? Color.accentColor.opacity(0.18)
                                        : Color(uiColor: .tertiarySystemFill),
                                    in: Capsule()
                                )
                                .foregroundStyle(index == browser.breadcrumbs.count - 1 ? Color.accentColor : .primary)
                        }
                        .buttonStyle(.plain)
                        .id(index)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .onChange(of: browser.currentPath) { _, _ in
                withAnimation {
                    proxy.scrollTo(max(0, browser.breadcrumbs.count - 1), anchor: .trailing)
                }
            }
        }
        .background(.bar)
    }
}

// MARK: - Row

struct FileRow: View {
    let node: FileNode

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: node.symbol)
                .font(.footnote)
                .foregroundStyle(node.isDirectory ? Color.accentColor : .secondary)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(node.name)
                        .font(.subheadline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if node.isSymlink {
                        Image(systemName: "arrowshape.turn.up.right")
                            .font(.system(size: 8))
                            .foregroundStyle(.tertiary)
                    }
                }
                if let modified = node.modified {
                    Text(Fmt.date(modified))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer(minLength: 8)

            Text(node.sizeDescription)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)

            if node.isDirectory {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }
}

// MARK: - Preview

struct FilePreviewView: View {
    let preview: FilePreview
    @Environment(\.dismiss) private var dismiss
    @State private var showAttributes = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let image = preview.image, preview.kind == .image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 320)
                            .frame(maxWidth: .infinity)
                    } else if let text = preview.text {
                        ScrollView(.vertical) {
                            Text(text)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 420)
                    } else if let error = preview.errorText {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                } header: {
                    HStack {
                        Text(preview.kind.title)
                        Spacer()
                        Text("\(Fmt.bytes(Int64(preview.byteCount)))\(preview.truncated ? " · 已截断" : "")")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    ForEach(preview.attributes) { item in
                        InfoRow(item: item)
                    }
                } header: {
                    Label("文件属性", systemImage: "info.circle")
                }

                if !preview.xattrs.isEmpty {
                    Section {
                        ForEach(preview.xattrs) { attribute in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(attribute.name)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                Text(attribute.value)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                            }
                        }
                    } header: {
                        Label("扩展属性", systemImage: "tag")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(preview.node.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let text = preview.text {
                            Button("复制内容", systemImage: "doc.on.doc") {
                                UIPasteboard.general.string = text
                            }
                        }
                        Button("复制路径", systemImage: "link") {
                            UIPasteboard.general.string = preview.node.path
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
    }
}
