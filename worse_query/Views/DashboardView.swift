//
//  DashboardView.swift
//  worse_query
//
//  Landing screen: device identity, escape status, quick actions and container statistics.
//

import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var store: ContainerStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    header
                    stats
                    quickActions
                    escapeStatus
                    snapshot
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("worse_query")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("刷新系统信息", systemImage: "arrow.clockwise") { model.refreshSystemInfo() }
                        Button("探测容器可达性", systemImage: "dot.radiowaves.left.and.right") { model.probeAll() }
                        Button("导出 JSON 报告", systemImage: "square.and.arrow.up") { model.exportReport() }
                        Divider()
                        Button("释放全部扩展", systemImage: "xmark.circle", role: .destructive) { model.releaseAll() }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(item: $model.exportURL) { item in
                NavigationStack {
                    VStack(spacing: 16) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 44))
                            .foregroundStyle(.tint)
                        Text("报告已生成")
                            .font(.headline)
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
                .presentationDetents([.height(280)])
            }
        }
    }

    // MARK: Header

    private var header: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: model.escapeActive ? "lock.open" : "lock")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(model.escapeActive ? Color.accentColor : .secondary)
                        .frame(width: 44, height: 44)
                        .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.deviceSummary)
                            .font(.headline)
                            .lineLimit(1)
                        Text(model.osSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    StatusPill(text: model.escapeActive ? "扩展已激活" : "未激活",
                               symbol: model.escapeActive ? "checkmark.seal" : "seal",
                               tone: model.escapeActive ? .success : .neutral)
                    StatusPill(text: model.groupAvailable ? "App Group 正常" : "App Group 缺失",
                               symbol: model.groupAvailable ? "square.grid.2x2" : "exclamationmark.triangle",
                               tone: model.groupAvailable ? .success : .danger)
                    StatusPill(text: AppConfig.versionDescription, symbol: "tag")
                }
            }
        }
    }

    // MARK: Stats

    private var stats: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            StatTile(title: "容器记录",
                     value: "\(store.records.count)",
                     detail: store.hasResults ? "可读 \(store.accessibleCount)" : "尚未扫描",
                     symbol: "shippingbox",
                     tint: .blue)

            StatTile(title: "已测占用",
                     value: Fmt.bytes(store.totalBytes),
                     detail: store.summary.map { "耗时 \(Fmt.duration($0.elapsed))" } ?? "—",
                     symbol: "internaldrive",
                     tint: .green)

            StatTile(title: "沙盒扩展",
                     value: "\(model.activeExtensionCount)",
                     detail: "累计 \(SandboxEscape.shared.statistics.acquired) 次",
                     symbol: "lock.open",
                     tint: .orange)

            StatTile(title: "容器根可用",
                     value: "\(model.probes.filter(\.ok).count)/\(EscapePreset.allCases.count)",
                     detail: model.probes.isEmpty ? "未探测" : "最近一次探测",
                     symbol: "dot.radiowaves.left.and.right",
                     tint: .purple)
        }
    }

    // MARK: Quick actions

    private var quickActions: some View {
        Card("快捷操作", symbol: "bolt") {
            VStack(spacing: 10) {
                actionRow(title: store.isScanning ? "扫描中…" : "扫描全部容器",
                          detail: "目录扩展 + inode 枚举，读取标识与占用",
                          symbol: "magnifyingglass",
                          disabled: store.isScanning) {
                    model.selectedTab = .containers
                    model.startScan()
                }

                actionRow(title: "探测 6 个容器根",
                          detail: "逐一尝试签发扩展，验证当前系统版本可达性",
                          symbol: "dot.radiowaves.left.and.right",
                          disabled: model.isProbing) {
                    model.probeAll()
                    model.selectedTab = .sandbox
                }

                actionRow(title: "打开系统信息",
                          detail: "设备、芯片、存储、网络、签名权限",
                          symbol: "cpu") {
                    model.selectedTab = .system
                }
            }
        }
    }

    private func actionRow(title: String, detail: String, symbol: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tint)
                    .frame(width: 30, height: 30)
                    .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }

    // MARK: Escape status

    private var escapeStatus: some View {
        Card("沙盒扩展", symbol: "lock.shield") {
            VStack(spacing: 8) {
                KeyValueLine(key: "App Group", value: model.groupAvailable ? "可用" : "不可用")
                KeyValueLine(key: "标识符", value: model.groupIdentifier)
                KeyValueLine(key: "标志模式", value: model.flagsMode.title)
                KeyValueLine(key: "活跃句柄", value: "\(model.activeExtensionCount)")
                if let last = store.lastScan {
                    KeyValueLine(key: "上次扫描", value: Fmt.date(last))
                }
            }
        }
    }

    // MARK: Snapshot

    private var snapshot: some View {
        Card("系统速览", symbol: "list.bullet.rectangle") {
            VStack(spacing: 8) {
                snapshotLine(section: "设备与系统", label: "机型标识", fallback: "—")
                snapshotLine(section: "设备与系统", label: "系统构建号", fallback: "—")
                snapshotLine(section: "芯片与内存", label: "物理内存", fallback: "—")
                snapshotLine(section: "存储", label: "可用容量", fallback: "—")
                snapshotLine(section: "电源与散热", label: "散热状态", fallback: "—")
            }
        }
    }

    private func snapshotLine(section: String, label: String, fallback: String) -> some View {
        let value = model.systemSections
            .first(where: { $0.title == section })?
            .items.first(where: { $0.label == label })?.value ?? fallback
        return KeyValueLine(key: label, value: value)
    }
}
