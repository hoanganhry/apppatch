//
//  ContainerScanner.swift
//  worse_query
//
//  Enumerates the container roots that worse_query can reach and turns them into records the
//  UI can present: identifier, content class, on-disk footprint, preference domains, etc.
//
//  Two strategies:
//   1. fast path  – take an extension on the root directory, list children directly
//   2. slow path  – fall back to pathleak (inode brute force) for roots that refuse a
//                   directory extension, then take one extension per child
//

import Foundation

// MARK: - Container class

enum ContainerClass: String, CaseIterable, Identifiable, Sendable {
    // Ordered by usefulness: group containers answer a directory extension first, the app data
    // containers usually need the slower inode enumeration.
    case appGroup
    case systemGroup
    case application
    case internalDaemon
    case pluginKit
    case systemData

    var id: String { rawValue }

    var rootPath: String {
        switch self {
        case .application: return "/private/var/mobile/Containers/Data/Application"
        case .appGroup: return "/private/var/mobile/Containers/Shared/AppGroup"
        case .internalDaemon: return "/private/var/mobile/Containers/Data/InternalDaemon"
        case .pluginKit: return "/private/var/mobile/Containers/Data/PluginKitPlugin"
        case .systemData: return "/private/var/containers/Data/System"
        case .systemGroup: return "/private/var/containers/Shared/SystemGroup"
        }
    }

    var title: String {
        switch self {
        case .application: return "App 数据容器"
        case .appGroup: return "App Group"
        case .internalDaemon: return "内建守护进程"
        case .pluginKit: return "插件容器"
        case .systemData: return "系统数据容器"
        case .systemGroup: return "系统组容器"
        }
    }

    var shortTitle: String {
        switch self {
        case .application: return "App"
        case .appGroup: return "Group"
        case .internalDaemon: return "Daemon"
        case .pluginKit: return "Plugin"
        case .systemData: return "System"
        case .systemGroup: return "SysGroup"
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

    var footnote: String? {
        switch self {
        case .systemData, .systemGroup: return "iOS 27"
        default: return nil
        }
    }

    var preset: EscapePreset {
        switch self {
        case .application: return .application
        case .appGroup: return .appGroup
        case .internalDaemon: return .internalDaemon
        case .pluginKit: return .pluginKit
        case .systemData: return .systemData
        case .systemGroup: return .systemGroup
        }
    }
}

// MARK: - Record

struct ContainerRecord: Identifiable, Hashable, Sendable {
    let path: String
    let containerClass: ContainerClass

    var identifier: String?
    var contentClass: Int?
    var sizeBytes: Int64?
    var fileCount: Int?
    var sizeTruncated: Bool = false
    var preferenceDomains: [String] = []
    var modified: Date?
    var accessible: Bool = false
    var note: String?

    var id: String { path }

    var displayIdentifier: String {
        if let identifier, !identifier.isEmpty { return identifier }
        return (path as NSString).lastPathComponent
    }

    var sizeDescription: String {
        guard accessible else { return note ?? "不可读" }
        return Fmt.sizeSummary(byteCount: sizeBytes, files: fileCount, truncated: sizeTruncated)
    }
}

// MARK: - Scan plumbing

struct ScanOptions: Sendable {
    var measureSizes: Bool = true
    var sizeLimit: Int = 20_000
    var inodeMargin: UInt64 = 65_536
    var maxInodeCap: UInt64 = 6_000_000
    var includeInaccessible: Bool = true
}

struct ScanProgress: Sendable {
    var phase: String = ""
    var detail: String = ""
    var fraction: Double = 0
    var completed: Int = 0
    var total: Int = 0
}

struct ScanSummary: Sendable {
    var total: Int = 0
    var accessible: Int = 0
    var bytes: Int64 = 0
    var elapsed: TimeInterval = 0
    var perClass: [String: Int] = [:]
    var bytesPerClass: [String: Int64] = [:]
    var cancelled: Bool = false
    var startedAt: Date = Date()
    var finishedAt: Date = Date()

    func count(for containerClass: ContainerClass) -> Int { perClass[containerClass.rawValue] ?? 0 }
    func bytes(for containerClass: ContainerClass) -> Int64 { bytesPerClass[containerClass.rawValue] ?? 0 }
}

enum ScanEvent: Sendable {
    case phase(String)
    case note(String)
    case progress(ScanProgress)
    case record(ContainerRecord)
    case finished(ScanSummary)
}

// MARK: - Scanner

enum ContainerScanner {

    static func events(classes: [ContainerClass],
                       group: String,
                       mode: EscapeFlagsMode,
                       options: ScanOptions) -> AsyncStream<ScanEvent> {
        AsyncStream { continuation in
            let task = Task.detached(priority: .userInitiated) {
                let started = Date()
                var summary = ScanSummary(startedAt: started)
                let escape = SandboxEscape.shared
                let classCount = max(classes.count, 1)
                let span = 1.0 / Double(classCount)

                for (classIndex, containerClass) in classes.enumerated() {
                    if Task.isCancelled {
                        summary.cancelled = true
                        break
                    }

                    let base = Double(classIndex) * span
                    continuation.yield(.phase("扫描 \(containerClass.title)"))
                    continuation.yield(.progress(ScanProgress(phase: containerClass.title,
                                                              detail: "请求目录扩展",
                                                              fraction: base,
                                                              completed: 0,
                                                              total: 0)))

                    // Fast path: a directory extension on the root lets us list children directly.
                    var rootHandle: Int64?
                    if case .success(let handle) = escape.acquire(containerClass.rootPath, group: group, mode: mode) {
                        rootHandle = handle
                    }

                    var listedChildren: [String]?
                    if rootHandle != nil {
                        listedChildren = listChildDirectories(containerClass.rootPath)
                    }
                    if listedChildren == nil, rootHandle != nil {
                        escape.release(path: containerClass.rootPath)
                        rootHandle = nil
                    }

                    let needsOwnExtension = rootHandle == nil
                    var processed = 0
                    var discovered = 0

                    // Streams every hit into the UI: records appear while the enumeration is still running.
                    func handlePath(_ path: String) {
                        if Task.isCancelled { return }
                        discovered += 1

                        var record = inspect(path: path,
                                             containerClass: containerClass,
                                             group: group,
                                             mode: mode,
                                             needsOwnExtension: needsOwnExtension,
                                             options: options)

                        // A parent-directory extension is not guaranteed to be recursive on every
                        // build, so retry with a dedicated extension before declaring the container unreadable.
                        if !record.accessible && !needsOwnExtension {
                            record = inspect(path: path,
                                             containerClass: containerClass,
                                             group: group,
                                             mode: mode,
                                             needsOwnExtension: true,
                                             options: options)
                        }

                        if record.accessible {
                            summary.accessible += 1
                        } else if !options.includeInaccessible {
                            return
                        }

                        summary.total += 1
                        summary.perClass[containerClass.rawValue, default: 0] += 1
                        summary.bytes += record.sizeBytes ?? 0
                        summary.bytesPerClass[containerClass.rawValue, default: 0] += record.sizeBytes ?? 0
                        processed += 1
                        continuation.yield(.record(record))

                        if let total = listedChildren?.count, total > 0 {
                            let fraction = Double(processed) / Double(total)
                            continuation.yield(.progress(ScanProgress(phase: "读取 \(containerClass.title)",
                                                                      detail: "\(processed) / \(total) · \(record.displayIdentifier)",
                                                                      fraction: base + span * fraction * 0.9,
                                                                      completed: processed,
                                                                      total: total)))
                        }
                    }

                    if let children = listedChildren {
                        continuation.yield(.note("\(containerClass.title)：目录扩展可用，直接枚举到 \(children.count) 个容器"))
                        for child in children {
                            if Task.isCancelled {
                                summary.cancelled = true
                                break
                            }
                            handlePath(child)
                        }
                    } else {
                        let baseline = baselineInode()
                        if baseline > 1 {
                            let limit = min(baseline &+ options.inodeMargin, options.maxInodeCap)
                            continuation.yield(.note("\(containerClass.title)：回退到 inode 枚举（上限 \(limit)），命中会实时显示"))

                            var lastEmit = Date.distantPast
                            _ = pathleak_scan(containerClass.rootPath, limit, { current, total -> Bool in
                                if Task.isCancelled { return false }
                                let now = Date()
                                if now.timeIntervalSince(lastEmit) > 0.05 {
                                    lastEmit = now
                                    let fraction = Double(current) / Double(max(total, 1))
                                    continuation.yield(.progress(ScanProgress(phase: "inode 枚举 · \(containerClass.title)",
                                                                              detail: "\(current) / \(total) · 命中 \(discovered)",
                                                                              fraction: base + span * fraction * 0.9,
                                                                              completed: Int(current),
                                                                              total: Int(total))))
                                }
                                return true
                            }, { path in
                                handlePath(path)
                            })
                        } else {
                            continuation.yield(.note("\(containerClass.title)：无法建立 inode 基线，跳过"))
                        }
                    }

                    if rootHandle != nil {
                        escape.release(path: containerClass.rootPath)
                    }

                    if Task.isCancelled {
                        summary.cancelled = true
                        break
                    }
                }

                summary.finishedAt = Date()
                summary.elapsed = summary.finishedAt.timeIntervalSince(started)
                continuation.yield(.finished(summary))
                continuation.finish()
            }

            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: One container

    static func inspect(path: String,
                        containerClass: ContainerClass,
                        group: String,
                        mode: EscapeFlagsMode,
                        needsOwnExtension: Bool,
                        options: ScanOptions) -> ContainerRecord {
        var record = ContainerRecord(path: path, containerClass: containerClass)
        let escape = SandboxEscape.shared

        var ownHandle: Int64?
        if needsOwnExtension {
            switch escape.acquire(path, group: group, mode: mode) {
            case .success(let handle):
                ownHandle = handle
            case .failure(let error):
                record.note = error.title
                return record
            }
        }
        defer {
            if ownHandle != nil { escape.release(path: path) }
        }

        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else {
            record.note = "目录不可读"
            return record
        }
        record.accessible = true
        record.identifier = xattrString(path, "com.apple.containermanager.identifier")

        let metadata = containerMetadata(path: path)
        if let rawClass = metadata?["MCMMetadataContentClass"] as? Int {
            record.contentClass = rawClass
        }
        if record.identifier == nil {
            record.identifier = metadata?["MCMMetadataIdentifier"] as? String
        }
        if let version = metadata?["MCMMetadataInfo"] as? [String: Any] {
            if let bundleIdentifier = version["bundleIdentifier"] as? String, record.identifier == nil {
                record.identifier = bundleIdentifier
            }
        }

        if let attributes = try? FileManager.default.attributesOfItem(atPath: path) {
            record.modified = attributes[.modificationDate] as? Date
        }

        record.preferenceDomains = preferenceDomains(path: path, childNames: names)
        record.fileCount = names.count

        if options.measureSizes {
            let measured = measure(path: path, limit: options.sizeLimit)
            record.sizeBytes = measured.bytes
            record.fileCount = measured.files
            record.sizeTruncated = measured.truncated
        }

        return record
    }

    // MARK: Filesystem helpers

    static func listChildDirectories(_ path: String) -> [String]? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return nil }
        var children: [String] = []
        children.reserveCapacity(names.count)

        for name in names where !name.hasPrefix(".") {
            let child = (path as NSString).appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: child, isDirectory: &isDirectory), isDirectory.boolValue else {
                continue
            }
            children.append(child)
        }
        return children.sorted()
    }

    static func baselineInode() -> UInt64 {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(".wq_baseline_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }

        guard (try? "worse_query".write(to: url, atomically: true, encoding: .utf8)) != nil else { return 0 }

        var info = stat()
        guard stat(url.path, &info) == 0 else { return 0 }
        return UInt64(info.st_ino)
    }

    static func measure(path: String, limit: Int) -> (bytes: Int64, files: Int, truncated: Bool) {
        var bytes: Int64 = 0
        var files = 0
        var truncated = false

        guard let enumerator = FileManager.default.enumerator(atPath: path) else {
            return (0, 0, false)
        }

        for case let relative as String in enumerator {
            if files >= limit {
                truncated = true
                break
            }
            let full = (path as NSString).appendingPathComponent(relative)
            var info = stat()
            guard lstat(full, &info) == 0 else { continue }
            files += 1
            if (info.st_mode & S_IFMT) == S_IFREG {
                bytes += Int64(info.st_blocks) * 512
            }
        }

        return (bytes, files, truncated)
    }

    static func containerMetadata(path: String) -> [String: Any]? {
        let url = URL(fileURLWithPath: path)
            .appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }

    static func preferenceDomains(path: String, childNames: [String]) -> [String] {
        var domains: [String] = []

        let preferences = (path as NSString).appendingPathComponent("Library/Preferences")
        if let names = try? FileManager.default.contentsOfDirectory(atPath: preferences) {
            domains.append(contentsOf: names
                .filter { $0.hasSuffix(".plist") }
                .map { ($0 as NSString).deletingPathExtension }
                .sorted())
        }

        if domains.isEmpty {
            // Some containers keep their preferences one level up (system groups).
            domains.append(contentsOf: childNames.filter { $0.hasSuffix(".plist") }.map { ($0 as NSString).deletingPathExtension })
        }

        return Array(domains.prefix(12))
    }

    // MARK: xattr

    static func xattrString(_ path: String, _ name: String) -> String? {
        let size = getxattr(path, name, nil, 0, 0, 0)
        guard size > 0 else { return nil }

        var buffer = [UInt8](repeating: 0, count: size)
        let read = getxattr(path, name, &buffer, size, 0, 0)
        guard read > 0 else { return nil }

        return String(decoding: buffer.prefix(read), as: UTF8.self)
    }

    static func xattrNames(_ path: String) -> [String] {
        let size = listxattr(path, nil, 0, 0)
        guard size > 0 else { return [] }

        var buffer = [UInt8](repeating: 0, count: size)
        let read = listxattr(path, &buffer, size, 0)
        guard read > 0 else { return [] }

        let data = Data(buffer.prefix(read))
        return data.split(separator: 0).compactMap { String(data: Data($0), encoding: .utf8) }.sorted()
    }
}
