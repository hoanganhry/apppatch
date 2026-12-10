//
//  SandboxEscape.swift
//  worse_query
//
//  Typed Swift wrapper around the worse_query engine:
//  * maps raw return codes to meaningful errors
//  * keeps a registry of consumed sandbox extensions so they can be released deterministically
//  * serialises the symlink dance (the engine can only point the App Group Caches symlink at one
//    target at a time, so two concurrent queries would corrupt each other)
//

import Foundation

// MARK: - Flags

enum EscapeFlagsMode: String, CaseIterable, Identifiable, Sendable {
    case auto
    case standard
    case alternate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "自动"
        case .standard: return "标准 (0x8000000000)"
        case .alternate: return "兼容 (0x0800000000)"
        }
    }

    var detail: String {
        switch self {
        case .auto: return "App Group 路径在 iOS 26.x 上自动切换到兼容标志"
        case .standard: return "iOS 27 / 其它容器使用"
        case .alternate: return "iOS 26.x App Group 容器使用"
        }
    }
}

// MARK: - Errors

enum EscapeError: Int, Error, Sendable {
    case invalidPath = -100
    case accessGroup = -1
    case symbolResolution = -2
    case queryCreation = -3
    case symlinkCreation = -4
    case queryRejected = -5
    case extensionRefused = -6
    case targetMissing = -255
    case unknown = -999

    init(handle: Int64) {
        self = EscapeError(rawValue: Int(handle)) ?? .unknown
    }

    var title: String {
        switch self {
        case .invalidPath: return "路径无效"
        case .accessGroup: return "无法访问 App Group"
        case .symbolResolution: return "无法解析 containermanager 符号"
        case .queryCreation: return "无法创建容器查询"
        case .symlinkCreation: return "无法创建符号链接"
        case .queryRejected: return "查询被 containermanagerd 拒绝"
        case .extensionRefused: return "内核拒绝签发沙盒扩展"
        case .targetMissing: return "目标路径不存在"
        case .unknown: return "未知错误"
        }
    }

    var detail: String {
        switch self {
        case .invalidPath:
            return "路径必须是以 / 开头的绝对路径。"
        case .accessGroup:
            return "请在 entitlements 中配置一个你拥有的 App Group，并在“沙盒”页确认 identifier 一致。"
        case .symbolResolution:
            return "libsystem_containermanager 中缺少所需导出符号，当前系统版本可能不受支持。"
        case .queryCreation:
            return "container_query_create 返回空，系统资源不足或服务不可用。"
        case .symlinkCreation:
            return "App Group 的 Library/Caches 不是普通目录，先释放已有扩展再重试。"
        case .queryRejected:
            return "该路径不属于本进程可查询的容器类别，或容器 UUID 不存在。"
        case .extensionRefused:
            return "内核在签发阶段拒绝，通常代表目标路径不在该 escape 覆盖的容器范围内。"
        case .targetMissing:
            return "lstat 失败（沙盒下常见），引擎已尝试跳过存在性检查重试。"
        case .unknown:
            return "引擎返回了未定义的错误码。"
        }
    }
}

extension EscapeError: LocalizedError {
    var errorDescription: String? { "\(title)：\(detail)" }
}

// MARK: - Presets

enum EscapePreset: String, CaseIterable, Identifiable, Sendable {
    case application
    case appGroup
    case internalDaemon
    case pluginKit
    case systemData
    case systemGroup

    var id: String { rawValue }

    var path: String {
        switch self {
        case .application: return "/var/mobile/Containers/Data/Application"
        case .appGroup: return "/var/mobile/Containers/Shared/AppGroup"
        case .internalDaemon: return "/var/mobile/Containers/Data/InternalDaemon"
        case .pluginKit: return "/var/mobile/Containers/Data/PluginKitPlugin"
        case .systemData: return "/var/containers/Data/System"
        case .systemGroup: return "/var/containers/Shared/SystemGroup"
        }
    }

    var title: String {
        switch self {
        case .application: return "App 数据容器"
        case .appGroup: return "App Group 容器"
        case .internalDaemon: return "内建守护进程容器"
        case .pluginKit: return "插件容器"
        case .systemData: return "系统数据容器"
        case .systemGroup: return "系统组容器"
        }
    }

    var subtitle: String {
        switch self {
        case .application: return "/var/mobile/Containers/Data/Application"
        case .appGroup: return "/var/mobile/Containers/Shared/AppGroup"
        case .internalDaemon: return "/var/mobile/Containers/Data/InternalDaemon"
        case .pluginKit: return "/var/mobile/Containers/Data/PluginKitPlugin"
        case .systemData: return "/var/containers/Data/System"
        case .systemGroup: return "/var/containers/Shared/SystemGroup"
        }
    }

    var symbol: String {
        switch self {
        case .application: return "app.badge"
        case .appGroup: return "square.grid.2x2"
        case .internalDaemon: return "gearshape.2"
        case .pluginKit: return "puzzlepiece.extension"
        case .systemData: return "internaldrive"
        case .systemGroup: return "shippingbox"
        }
    }

    var osNote: String? {
        switch self {
        case .systemData, .systemGroup: return "iOS 27 新增可达"
        default: return nil
        }
    }
}

// MARK: - Escape manager

final class SandboxEscape: @unchecked Sendable {
    static let shared = SandboxEscape()

    /// Serialises the engine call itself.
    private let engineLock = NSLock()
    /// Guards the handle table and statistics.
    private let stateLock = NSLock()

    private var handles: [String: Int64] = [:]
    private var acquiredTotal = 0
    private var failureTotal = 0
    private var lastErrorCode: Int64 = 0

    // MARK: state accessors

    var activeCount: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return handles.count
    }

    var activePaths: [String] {
        stateLock.lock()
        defer { stateLock.unlock() }
        return handles.keys.sorted()
    }

    var statistics: (acquired: Int, failures: Int, lastError: Int64) {
        stateLock.lock()
        defer { stateLock.unlock() }
        return (acquiredTotal, failureTotal, lastErrorCode)
    }

    func handle(for path: String) -> Int64? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return handles[path]
    }

    // MARK: acquire / release

    @discardableResult
    func acquire(_ path: String, group: String = AppConfig.groupIdentifier, mode: EscapeFlagsMode = .auto) -> Result<Int64, EscapeError> {
        let target = path.trimmingCharacters(in: .whitespacesAndNewlines)

        guard target.hasPrefix("/"), !target.contains("\0") else {
            return .failure(.invalidPath)
        }
        if let existing = handle(for: target) {
            return .success(existing)
        }

        let alternate = resolveAlternateFlags(target, mode: mode)

        engineLock.lock()
        defer { engineLock.unlock() }

        var code = worse_query(target, group, alternate, false)
        if code == -255 {
            // lstat usually fails inside the sandbox even for readable containers;
            // retry with the existence check skipped.
            code = worse_query(target, group, alternate, true)
        }

        stateLock.lock()
        if code > 0 {
            handles[target] = code
            acquiredTotal += 1
        } else {
            failureTotal += 1
            lastErrorCode = code
        }
        stateLock.unlock()

        if code > 0 { return .success(code) }
        return .failure(EscapeError(handle: code))
    }

    func release(path: String) {
        let target = path.trimmingCharacters(in: .whitespacesAndNewlines)

        stateLock.lock()
        let handle = handles.removeValue(forKey: target)
        stateLock.unlock()

        guard let handle else { return }
        worse_query_release(handle)
    }

    func releaseAll() {
        stateLock.lock()
        let all = handles
        handles.removeAll()
        stateLock.unlock()

        for (_, handle) in all {
            worse_query_release(handle)
        }
    }

    /// Acquire, run a body, then always release. Only works while the caller lives on this thread.
    func withExtension<T>(_ path: String, group: String = AppConfig.groupIdentifier, mode: EscapeFlagsMode = .auto, _ body: (String) throws -> T) rethrows -> T {
        let result = acquire(path, group: group, mode: mode)
        defer {
            if case .success = result { release(path: path) }
        }
        return try body(path)
    }

    // MARK: internals

    private func resolveAlternateFlags(_ path: String, mode: EscapeFlagsMode) -> Bool {
        switch mode {
        case .alternate: return true
        case .standard: return false
        case .auto:
            let isAppGroup = path.contains("/var/mobile/Containers/Shared/AppGroup")
            return isAppGroup && AppConfig.operatingSystemMajor == 26
        }
    }
}

// MARK: - Diagnostics

struct EscapeProbe: Identifiable, Sendable {
    let preset: EscapePreset
    let ok: Bool
    let handle: Int64
    let message: String
    let childCount: Int?
    let elapsed: TimeInterval

    var id: String { preset.rawValue }
}

extension SandboxEscape {
    /// Attempts every documented container root once and reports whether the root is reachable.
    func probe(preset: EscapePreset,
               group: String = AppConfig.groupIdentifier,
               mode: EscapeFlagsMode = .auto) -> EscapeProbe {
        let started = Date()
        let path = preset.path
        let alreadyHeld = handle(for: path) != nil

        switch acquire(path, group: group, mode: mode) {
        case .success(let handle):
            var childCount: Int?
            if let names = try? FileManager.default.contentsOfDirectory(atPath: path) {
                childCount = names.count
            }
            let elapsed = Date().timeIntervalSince(started)
            if !alreadyHeld { release(path: path) }
            let message: String
            if let childCount {
                message = "扩展已签发，可枚举 \(childCount) 项"
            } else {
                message = "扩展已签发，但目录不可枚举"
            }
            return EscapeProbe(preset: preset, ok: true, handle: handle, message: message,
                               childCount: childCount, elapsed: elapsed)
        case .failure(let error):
            let elapsed = Date().timeIntervalSince(started)
            return EscapeProbe(preset: preset, ok: false, handle: 0, message: error.title,
                               childCount: nil, elapsed: elapsed)
        }
    }

    func probeAll(group: String = AppConfig.groupIdentifier, mode: EscapeFlagsMode = .auto) -> [EscapeProbe] {
        EscapePreset.allCases.map { probe(preset: $0, group: group, mode: mode) }
    }
}
