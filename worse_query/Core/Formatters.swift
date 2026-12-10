//
//  Formatters.swift
//  worse_query
//
//  Shared formatting helpers so every screen renders sizes / dates / durations the same way.
//

import Foundation

enum Fmt {
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    /// Locale independent byte formatting so the Chinese UI never shows "Zero bytes".
    static func bytes(_ value: Int64?) -> String {
        guard let value else { return "—" }
        if value <= 0 { return "0 B" }

        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var size = Double(value)
        var unitIndex = 0
        while size >= 1024, unitIndex < units.count - 1 {
            size /= 1024
            unitIndex += 1
        }

        if unitIndex == 0 { return "\(Int(size)) B" }
        return String(format: size >= 100 ? "%.0f %@" : "%.1f %@", size, units[unitIndex])
    }

    static func bytes(_ value: Int) -> String {
        bytes(Int64(value))
    }

    static func date(_ value: Date?) -> String {
        guard let value else { return "—" }
        return dateFormatter.string(from: value)
    }

    static func clock(_ value: Date) -> String {
        timeFormatter.string(from: value)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        if seconds < 1 { return String(format: "%.0f 毫秒", seconds * 1000) }
        if seconds < 60 { return String(format: "%.1f 秒", seconds) }
        let total = Int(seconds.rounded())
        let minutes = total / 60
        let rest = total % 60
        if minutes < 60 { return "\(minutes) 分 \(rest) 秒" }
        return "\(minutes / 60) 小时 \(minutes % 60) 分"
    }

    static func uptime(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 { return "\(days) 天 \(hours) 小时 \(minutes) 分" }
        if hours > 0 { return "\(hours) 小时 \(minutes) 分" }
        return "\(minutes) 分 \(total % 60) 秒"
    }

    static func percent(_ fraction: Double) -> String {
        String(format: "%.0f%%", max(0, min(1, fraction)) * 100)
    }

    static func number(_ value: Int?) -> String {
        guard let value else { return "—" }
        return "\(value)"
    }

    static func hex(_ value: UInt64) -> String {
        String(format: "0x%llX", value)
    }

    static func bool(_ value: Bool) -> String {
        value ? "是" : "否"
    }

    /// "1.2 GB / 3 个文件 / 已截断" style summary.
    static func sizeSummary(byteCount: Int64?, files: Int?, truncated: Bool) -> String {
        var parts: [String] = []
        if let byteCount { parts.append(bytes(byteCount)) }
        if let files { parts.append("\(files) 项") }
        if truncated { parts.append("已截断") }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }
}
