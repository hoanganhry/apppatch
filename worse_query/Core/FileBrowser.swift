//
//  FileBrowser.swift
//  worse_query
//
//  Read-only file browser for escaped containers. A session takes one sandbox extension on the
//  container root and keeps it for the whole browsing session, so navigating subdirectories
//  does not re-run the escape for every tap.
//

import Foundation
import UIKit
import Combine

// MARK: - Node

struct FileNode: Identifiable, Hashable, Sendable {
    let path: String
    let name: String
    let isDirectory: Bool
    let isSymlink: Bool
    let size: Int64?
    let modified: Date?

    var id: String { path }

    var symbol: String {
        if isDirectory { return "folder" }
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "plist": return "list.bullet.rectangle"
        case "json": return "curlybraces"
        case "png", "jpg", "jpeg", "gif", "heic", "webp": return "photo"
        case "db", "sqlite", "sqlite3": return "cylinder.split.1x2"
        case "log", "txt": return "doc.text"
        case "dylib", "so": return "shippingbox"
        case "mp4", "mov": return "film"
        case "caf", "m4a", "mp3": return "waveform"
        default: return "doc"
        }
    }

    var sizeDescription: String {
        isDirectory ? "目录" : Fmt.bytes(size)
    }
}

struct XattrItem: Identifiable, Hashable, Sendable {
    let name: String
    let value: String
    var id: String { name }
}

// MARK: - Preview model

enum PreviewKind: String, Sendable {
    case text
    case plist
    case json
    case image
    case binary
    case empty
    case failure

    var title: String {
        switch self {
        case .text: return "文本"
        case .plist: return "属性列表"
        case .json: return "JSON"
        case .image: return "图片"
        case .binary: return "二进制"
        case .empty: return "空文件"
        case .failure: return "无法预览"
        }
    }
}

struct FilePreview: Identifiable {
    let id = UUID()
    let node: FileNode
    let kind: PreviewKind
    let text: String?
    let image: UIImage?
    let attributes: [InfoItem]
    let xattrs: [XattrItem]
    let errorText: String?
    let truncated: Bool
    let byteCount: Int
}

// MARK: - Browser

@MainActor
final class FileBrowser: ObservableObject {
    let root: String
    let group: String
    let mode: EscapeFlagsMode

    @Published private(set) var currentPath: String
    @Published private(set) var items: [FileNode] = []
    @Published private(set) var errorText: String?
    @Published private(set) var isLoading = false
    @Published private(set) var isEscaped = false

    private var rootHandle: Int64?

    init(root: String, startPath: String? = nil, group: String = AppConfig.groupIdentifier, mode: EscapeFlagsMode = .auto) {
        self.root = root
        self.group = group
        self.mode = mode
        self.currentPath = startPath ?? root
    }

    deinit {
        // The handle table is thread safe, so the session can be torn down from deinit.
        if rootHandle != nil {
            SandboxEscape.shared.release(path: root)
        }
    }

    // MARK: Session

    func open() {
        guard rootHandle == nil else {
            reload()
            return
        }

        switch SandboxEscape.shared.acquire(root, group: group, mode: mode) {
        case .success(let handle):
            rootHandle = handle
            isEscaped = true
            LogConsole.shared.log("文件浏览器已取得扩展：\(root)", level: .success)
        case .failure(let error):
            isEscaped = false
            LogConsole.shared.log("无法取得 \(root) 的扩展：\(error.title)", level: .warning)
        }

        reload()
    }

    func close() {
        guard rootHandle != nil else { return }
        rootHandle = nil
        isEscaped = false
        SandboxEscape.shared.release(path: root)
    }

    // MARK: Navigation

    var breadcrumbs: [String] {
        guard currentPath.hasPrefix(root) else { return [currentPath] }
        var result = [root]
        let suffix = currentPath.dropFirst(root.count)
        var building = root
        for component in suffix.split(separator: "/") {
            building += "/" + component
            result.append(building)
        }
        return result
    }

    var canGoUp: Bool { currentPath != root }

    func reload() {
        load(currentPath)
    }

    func enter(_ node: FileNode) {
        guard node.isDirectory else { return }
        load(node.path)
    }

    func goUp() {
        guard canGoUp else { return }
        load((currentPath as NSString).deletingLastPathComponent)
    }

    func go(to path: String) {
        load(path)
    }

    private func load(_ path: String) {
        isLoading = true
        errorText = nil

        var temporaryHandle: Int64?
        if rootHandle == nil {
            if case .success(let handle) = SandboxEscape.shared.acquire(path, group: group, mode: mode) {
                temporaryHandle = handle
            }
        }

        defer {
            if temporaryHandle != nil {
                SandboxEscape.shared.release(path: path)
            }
            isLoading = false
        }

        do {
            items = try FileBrowser.listing(at: path)
            currentPath = path
        } catch {
            errorText = error.localizedDescription
        }
    }

    // MARK: Listing

    static func listing(at path: String) throws -> [FileNode] {
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: path)
        } catch {
            throw BrowserError.listingFailed(error.localizedDescription)
        }

        var nodes: [FileNode] = []
        nodes.reserveCapacity(names.count)

        for name in names {
            let full = (path as NSString).appendingPathComponent(name)
            var info = stat()
            guard lstat(full, &info) == 0 else { continue }

            let mode = info.st_mode & S_IFMT
            let isLink = mode == S_IFLNK
            let isDirectory = mode == S_IFDIR
            let modified = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec))
            let size = isDirectory ? nil : Int64(info.st_size)

            nodes.append(FileNode(path: full,
                                  name: name,
                                  isDirectory: isDirectory,
                                  isSymlink: isLink,
                                  size: size,
                                  modified: modified))
        }

        return nodes.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    static func attributes(of node: FileNode) -> [InfoItem] {
        var info = stat()
        guard lstat(node.path, &info) == 0 else {
            return [InfoItem("状态", "lstat 失败")]
        }

        let type = info.st_mode & S_IFMT
        let typeText: String
        switch type {
        case S_IFDIR: typeText = "目录"
        case S_IFREG: typeText = "普通文件"
        case S_IFLNK: typeText = "符号链接"
        case S_IFIFO: typeText = "命名管道"
        case S_IFSOCK: typeText = "套接字"
        case S_IFCHR: typeText = "字符设备"
        case S_IFBLK: typeText = "块设备"
        default: typeText = "未知"
        }

        var items: [InfoItem] = [
            InfoItem("类型", typeText),
            InfoItem("权限", String(format: "%o (%@)", info.st_mode & 0o7777, permissionString(info.st_mode)), mono: true),
            InfoItem("大小", Fmt.bytes(Int64(info.st_size))),
            InfoItem("占用块", "\(info.st_blocks) 块", footnote: Fmt.bytes(Int64(info.st_blocks) * 512)),
            InfoItem("所有者", "uid \(info.st_uid) / gid \(info.st_gid)", mono: true),
            InfoItem("inode", "\(info.st_ino)", footnote: "链接数 \(info.st_nlink)", mono: true),
            InfoItem("修改时间", Fmt.date(node.modified)),
            InfoItem("访问时间", Fmt.date(Date(timeIntervalSince1970: TimeInterval(info.st_atimespec.tv_sec)))),
            InfoItem("状态变更", Fmt.date(Date(timeIntervalSince1970: TimeInterval(info.st_ctimespec.tv_sec)))),
        ]

        if node.isSymlink {
            let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: node.path)
            items.append(InfoItem("链接目标", destination ?? "无法解析", mono: true))
        }

        let names = ContainerScanner.xattrNames(node.path)
        if !names.isEmpty {
            items.append(InfoItem("扩展属性", "\(names.count) 项"))
        }

        return items
    }

    static func permissionString(_ mode: mode_t) -> String {
        let flags: [(mode_t, String)] = [
            (0o400, "r"), (0o200, "w"), (0o100, "x"),
            (0o040, "r"), (0o020, "w"), (0o010, "x"),
            (0o004, "r"), (0o002, "w"), (0o001, "x"),
        ]
        return flags.map { (mode & $0.0) != 0 ? $0.1 : "-" }.joined()
    }

    static func xattrs(of node: FileNode) -> [XattrItem] {
        ContainerScanner.xattrNames(node.path).compactMap { name in
            guard let value = ContainerScanner.xattrString(node.path, name) else { return nil }
            return XattrItem(name: name, value: value)
        }
    }

    // MARK: Preview

    static func preview(of node: FileNode, limit: Int = 512 * 1024) -> FilePreview {
        let attributes = attributes(of: node)
        let xattrs = xattrs(of: node)

        guard !node.isDirectory else {
            return FilePreview(node: node, kind: .failure, text: nil, image: nil,
                               attributes: attributes, xattrs: xattrs,
                               errorText: "目录请进入后查看内容", truncated: false, byteCount: 0)
        }

        guard let handle = FileHandle(forReadingAtPath: node.path) else {
            return FilePreview(node: node, kind: .failure, text: nil, image: nil,
                               attributes: attributes, xattrs: xattrs,
                               errorText: "无法打开文件", truncated: false, byteCount: 0)
        }
        defer { try? handle.close() }

        let data = (try? handle.read(upToCount: limit)) ?? Data()
        let totalSize = Int(node.size ?? Int64(data.count))
        let truncated = totalSize > data.count

        if data.isEmpty {
            return FilePreview(node: node, kind: .empty, text: nil, image: nil,
                               attributes: attributes, xattrs: xattrs,
                               errorText: nil, truncated: false, byteCount: totalSize)
        }

        let ext = (node.name as NSString).pathExtension.lowercased()

        if ["png", "jpg", "jpeg", "gif", "heic", "heif", "webp", "bmp", "tiff"].contains(ext),
           let image = UIImage(data: data) {
            return FilePreview(node: node, kind: .image, text: nil, image: image,
                               attributes: attributes, xattrs: xattrs,
                               errorText: nil, truncated: truncated, byteCount: totalSize)
        }

        if ext == "plist" || data.starts(with: Data("bplist".utf8)) || isXMLPlist(data) {
            if let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) {
                return FilePreview(node: node, kind: .plist, text: describe(object), image: nil,
                                   attributes: attributes, xattrs: xattrs,
                                   errorText: nil, truncated: truncated, byteCount: totalSize)
            }
        }

        if let object = try? JSONSerialization.jsonObject(with: data, options: []),
           JSONSerialization.isValidJSONObject(object),
           let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
           let text = String(data: pretty, encoding: .utf8) {
            return FilePreview(node: node, kind: .json, text: text, image: nil,
                               attributes: attributes, xattrs: xattrs,
                               errorText: nil, truncated: truncated, byteCount: totalSize)
        }

        if let text = decodeText(data) {
            return FilePreview(node: node, kind: .text, text: text, image: nil,
                               attributes: attributes, xattrs: xattrs,
                               errorText: nil, truncated: truncated, byteCount: totalSize)
        }

        return FilePreview(node: node, kind: .binary, text: hexDump(data.prefix(2_048)), image: nil,
                           attributes: attributes, xattrs: xattrs,
                           errorText: nil, truncated: true, byteCount: totalSize)
    }

    // MARK: Decoding helpers

    static func isXMLPlist(_ data: Data) -> Bool {
        guard let head = String(data: data.prefix(256), encoding: .utf8) else { return false }
        return head.contains("<?xml") && head.contains("plist")
    }

    static func decodeText(_ data: Data) -> String? {
        if let text = String(data: data, encoding: .utf8) {
            // Reject data that is mostly control characters.
            let scalars = text.unicodeScalars
            let controls = scalars.filter { $0.value < 0x09 || ($0.value > 0x0D && $0.value < 0x20) }.count
            if scalars.isEmpty || Double(controls) / Double(scalars.count) < 0.05 {
                return text
            }
        }
        if let text = String(data: data, encoding: .utf16) { return text }
        if let text = String(data: data, encoding: .isoLatin1) {
            let scalars = text.unicodeScalars
            let controls = scalars.filter { $0.value < 0x09 || ($0.value > 0x0D && $0.value < 0x20) }.count
            if !scalars.isEmpty, Double(controls) / Double(scalars.count) < 0.02 { return text }
        }
        return nil
    }

    static func describe(_ object: Any, indent: Int = 0) -> String {
        let pad = String(repeating: "  ", count: indent)

        if let dictionary = object as? [String: Any] {
            if dictionary.isEmpty { return pad + "{}" }
            return dictionary.keys.sorted().map { key in
                let value = dictionary[key] as Any
                if value is [String: Any] || value is [Any] {
                    return "\(pad)\(key):\n\(describe(value, indent: indent + 1))"
                }
                return "\(pad)\(key): \(scalar(value))"
            }.joined(separator: "\n")
        }

        if let array = object as? [Any] {
            if array.isEmpty { return pad + "[]" }
            return array.enumerated().map { index, value in
                if value is [String: Any] || value is [Any] {
                    return "\(pad)[\(index)]:\n\(describe(value, indent: indent + 1))"
                }
                return "\(pad)[\(index)]: \(scalar(value))"
            }.joined(separator: "\n")
        }

        return pad + scalar(object)
    }

    private static func scalar(_ value: Any) -> String {
        switch value {
        case let data as Data:
            return "<\(data.count) 字节>"
        case let date as Date:
            return Fmt.date(date)
        case let number as NSNumber:
            return number.stringValue
        case let string as String:
            return string
        case is NSNull:
            return "null"
        default:
            return "\(value)"
        }
    }

    static func hexDump(_ data: Data) -> String {
        let bytes = [UInt8](data)
        var lines: [String] = []
        var offset = 0

        while offset < bytes.count {
            let end = min(offset + 16, bytes.count)
            let chunk = bytes[offset..<end]
            let hex = chunk.map { String(format: "%02X", $0) }.joined(separator: " ")
            let ascii = chunk.map { byte -> String in
                (byte >= 0x20 && byte < 0x7F) ? String(UnicodeScalar(byte)) : "."
            }.joined()
            let offsetText = String(format: "%08X", UInt32(truncatingIfNeeded: offset))
            let hexColumn = hex.padding(toLength: 47, withPad: " ", startingAt: 0)
            lines.append("\(offsetText)  \(hexColumn)  \(ascii)")
            offset = end
        }
        return lines.joined(separator: "\n")
    }
}

enum BrowserError: LocalizedError {
    case listingFailed(String)

    var errorDescription: String? {
        switch self {
        case .listingFailed(let message): return "无法列出目录：\(message)"
        }
    }
}
