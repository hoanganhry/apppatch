//
//  LogsView.swift
//  worse_query
//
//  In-app log with level filtering, stdout capture toggle and export.
//

import SwiftUI

struct LogsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var log = LogConsole.shared

    @State private var levels: Set<LogConsole.Level> = Set(LogConsole.Level.allCases)
    @State private var search = ""
    @State private var exportItem: ExportItem?

    private var filtered: [LogConsole.Entry] {
        let query = search.trimmingCharacters(in: .whitespaces)
        return log.entries.reversed().filter { entry in
            guard levels.contains(entry.level) else { return false }
            guard !query.isEmpty else { return true }
            return entry.message.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(filtered) { entry in
                        entryRow(entry)
                    }
                } footer: {
                    Text("\(filtered.count) / \(log.entries.count) 条 · 最多保留 800 条")
                }
            }
            .listStyle(.plain)
            .navigationTitle("日志")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索日志")
            .safeAreaInset(edge: .top) {
                levelChips
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        if log.isCapturing { log.stopCapture() } else { log.startCapture() }
                    } label: {
                        Image(systemName: log.isCapturing ? "stop.circle.fill" : "play.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("复制全部", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = log.plainText()
                        }
                        .disabled(log.entries.isEmpty)

                        Button("导出日志", systemImage: "square.and.arrow.up") {
                            exportLog()
                        }
                        .disabled(log.entries.isEmpty)

                        Divider()

                        Button("清空", systemImage: "trash", role: .destructive) {
                            log.clear()
                        }
                        .disabled(log.entries.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(item: $exportItem) { item in
                NavigationStack {
                    VStack(spacing: 16) {
                        Image(systemName: "text.alignleft")
                            .font(.system(size: 40))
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
                    .navigationTitle("导出日志")
                    .navigationBarTitleDisplayMode(.inline)
                }
                .presentationDetents([.height(260)])
            }
        }
    }

    // MARK: Chips

    private var levelChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(LogConsole.Level.allCases) { level in
                    Button {
                        if levels.contains(level) {
                            levels.remove(level)
                        } else {
                            levels.insert(level)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: level.symbol)
                                .font(.caption2)
                            Text(level.title)
                                .font(.caption2.weight(.medium))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            levels.contains(level) ? color(for: level).opacity(0.18) : Color(uiColor: .tertiarySystemFill),
                            in: Capsule()
                        )
                        .foregroundStyle(levels.contains(level) ? color(for: level) : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }

    private func entryRow(_ entry: LogConsole.Entry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: entry.level.symbol)
                .font(.caption2)
                .foregroundStyle(color(for: entry.level))
                .frame(width: 16)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.message)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text(entry.timeText)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
    }

    private func color(for level: LogConsole.Level) -> Color {
        switch level {
        case .debug: return .secondary
        case .info: return .blue
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }

    private func exportLog() {
        let text = log.plainText()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("worse_query-log-\(Int(Date().timeIntervalSince1970)).txt")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            exportItem = ExportItem(url: url)
        } catch {
            log.log("导出日志失败：\(error.localizedDescription)", level: .error)
        }
    }
}
