//
//  SandboxToolView.swift
//  worse_query
//
//  Manual escape console: pick a target path, consume / release the sandbox extension,
//  inspect every documented container root.
//

import SwiftUI

struct SandboxToolView: View {
    @EnvironmentObject private var model: AppModel

    @State private var targetPath = EscapePreset.appGroup.path
    @State private var lastAcquire: Int64?
    @State private var lastError: String?

    var body: some View {
        NavigationStack {
            Form {
                groupSection
                targetSection
                statusSection
                probeSection
                documentationSection
            }
            .navigationTitle("沙盒")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("探测") { model.probeAll() }
                        .disabled(model.isProbing)
                }
            }
        }
    }

    // MARK: Group

    private var groupSection: some View {
        Section {
            TextField("group.*", text: $model.groupIdentifier)
                .font(.callout.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { model.groupIdentifier = model.groupIdentifier }

            HStack {
                Label("容器可访问", systemImage: model.groupAvailable ? "checkmark.seal" : "xmark.seal")
                    .font(.subheadline)
                Spacer()
                Text(model.groupAvailable ? "是" : "否")
                    .font(.subheadline.monospaced())
                    .foregroundStyle(model.groupAvailable ? Color.green : Color.red)
            }

            Picker("标志模式", selection: $model.flagsMode) {
                ForEach(EscapeFlagsMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            Text(model.flagsMode.detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
        } header: {
            Label("App Group", systemImage: "square.grid.2x2")
        } footer: {
            Text("必须是 entitlements 中声明的 App Group。工作目录的 Library/Caches 会被临时替换为指向目标的符号链接。")
        }
    }

    // MARK: Target

    private var targetSection: some View {
        Section {
            TextField("/private/var/…", text: $targetPath)
                .font(.callout.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Menu {
                ForEach(EscapePreset.allCases) { preset in
                    Button {
                        targetPath = preset.path
                    } label: {
                        Label {
                            VStack(alignment: .leading) {
                                Text(preset.title)
                                Text(preset.path)
                            }
                        } icon: {
                            Image(systemName: preset.symbol)
                        }
                    }
                }
            } label: {
                Label("选择标准路径", systemImage: "list.bullet")
            }

            Button {
                consume()
            } label: {
                Label("消费沙盒扩展", systemImage: "lock.open")
            }
            .disabled(targetPath.trimmingCharacters(in: .whitespaces).isEmpty)

            Button(role: .destructive) {
                release()
            } label: {
                Label("释放该路径的扩展", systemImage: "lock")
            }
            .disabled(SandboxEscape.shared.handle(for: targetPath) == nil)

            if let lastAcquire {
                HStack {
                    Label("句柄", systemImage: "number")
                    Spacer()
                    Text("\(lastAcquire)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }

            if let lastError {
                Label(lastError, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            Label("目标路径", systemImage: "folder")
        }
    }

    // MARK: Status

    private var statusSection: some View {
        Section {
            HStack {
                Label("活跃扩展", systemImage: "lock.open.fill")
                Spacer()
                Text("\(model.activeExtensionCount)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            let stats = SandboxEscape.shared.statistics
            KeyValueLine(key: "累计签发", value: "\(stats.acquired)")
            KeyValueLine(key: "失败次数", value: "\(stats.failures)")

            if model.activeExtensionCount > 0 {
                let paths = SandboxEscape.shared.activePaths
                ForEach(paths, id: \.self) { path in
                    HStack(spacing: 8) {
                        Text(path)
                            .font(.caption2.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button {
                            SandboxEscape.shared.release(path: path)
                            model.escapeRevision += 1
                            model.log.log("已释放 \(path)", level: .info)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button(role: .destructive) {
                    model.releaseAll()
                } label: {
                    Label("全部释放", systemImage: "xmark.bin")
                }
            }
        } header: {
            Label("扩展状态", systemImage: "lock.shield")
        }
        .id(model.escapeRevision)
    }

    // MARK: Probes

    private var probeSection: some View {
        Section {
            if model.probes.isEmpty {
                if model.isProbing {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("正在探测容器根…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Button {
                        model.probeAll()
                    } label: {
                        Label("探测 6 个容器根", systemImage: "dot.radiowaves.left.and.right")
                    }
                }
            } else {
                ForEach(model.probes, id: \.id) { probe in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: probe.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(probe.ok ? Color.green : Color.red)
                            Text(probe.preset.title)
                                .font(.subheadline.weight(.medium))
                            if let note = probe.preset.osNote {
                                StatusPill(text: note, tone: .neutral)
                            }
                            Spacer()
                            Text(Fmt.duration(probe.elapsed))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                        Text(probe.preset.path)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.tertiary)
                        Text(probe.message)
                            .font(.caption2)
                            .foregroundStyle(probe.ok ? Color.secondary : Color.orange)
                    }
                    .padding(.vertical, 2)
                }

                Button {
                    model.probeAll()
                } label: {
                    Label("重新探测", systemImage: "arrow.clockwise")
                }
                .disabled(model.isProbing)
            }
        } header: {
            Label("可达性", systemImage: "wave.3.right")
        } footer: {
            Text("探测会逐个尝试签发扩展并立刻释放，用于确认当前系统版本与标志模式是否匹配。")
        }
    }

    // MARK: Docs

    private var documentationSection: some View {
        Section {
            Text("""
            1. 通过 dlopen 加载 libsystem_containermanager，创建 class 7（App Group）容器查询。
            2. 查询的 part 指向工作目录 Library/Caches，由 containermanagerd 解析为符号链接目标。
            3. 内核据此为目标路径签发 sandbox extension，进程 consume 后即可读写该容器。
            4. 目录扩展覆盖整棵子树，因此取得容器根扩展后可直接浏览内部文件。
            """)
            .font(.caption)
            .foregroundStyle(.secondary)

            Text("支持范围：iOS 26.0 – 26.7.2 与 27.x。系统容器（/var/containers/Data/System、/var/containers/Shared/SystemGroup）仅 iOS 27 可达。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        } header: {
            Label("工作原理", systemImage: "book")
        }
    }

    // MARK: Actions

    private func consume() {
        let path = targetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        switch SandboxEscape.shared.acquire(path, group: model.groupIdentifier, mode: model.flagsMode) {
        case .success(let handle):
            lastAcquire = handle
            lastError = nil
            model.escapeRevision += 1
            model.log.log("已取得扩展：\(path) → \(handle)", level: .success)
        case .failure(let error):
            lastAcquire = nil
            lastError = error.title
            model.escapeRevision += 1
            model.log.log("取得扩展失败：\(path) · \(error.title)", level: .error)
        }
    }

    private func release() {
        let path = targetPath.trimmingCharacters(in: .whitespacesAndNewlines)
        SandboxEscape.shared.release(path: path)
        lastAcquire = nil
        model.escapeRevision += 1
        model.log.log("已释放：\(path)", level: .info)
    }
}
