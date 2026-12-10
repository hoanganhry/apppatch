//
//  Report.swift
//  worse_query
//
//  Builds a JSON snapshot of the system information + container inventory so results can be
//  exported / shared off-device.
//

import Foundation

struct ExportItem: Identifiable {
    let id = UUID()
    let url: URL
}

enum ReportBuilder {
    static func dictionary(sections: [InfoSection],
                           records: [ContainerRecord],
                           summary: ScanSummary?,
                           probes: [EscapeProbe]) -> [String: Any] {
        var root: [String: Any] = [:]
        root["tool"] = "worse_query"
        root["version"] = AppConfig.versionDescription
        root["generatedAt"] = ISO8601DateFormatter().string(from: Date())
        root["appGroup"] = AppConfig.groupIdentifier
        root["system"] = sections.map { section -> [String: Any] in
            [
                "title": section.title,
                "items": section.items.map { item -> [String: Any] in
                    var entry: [String: Any] = ["label": item.label, "value": item.value]
                    if let footnote = item.footnote { entry["footnote"] = footnote }
                    return entry
                },
            ]
        }

        root["containers"] = records.map { record -> [String: Any] in
            var entry: [String: Any] = [
                "path": record.path,
                "class": record.containerClass.rawValue,
                "identifier": record.displayIdentifier,
                "accessible": record.accessible,
            ]
            if let contentClass = record.contentClass { entry["contentClass"] = contentClass }
            if let size = record.sizeBytes { entry["bytes"] = size }
            if let files = record.fileCount { entry["items"] = files }
            entry["truncated"] = record.sizeTruncated
            if let modified = record.modified { entry["modified"] = ISO8601DateFormatter().string(from: modified) }
            if !record.preferenceDomains.isEmpty { entry["preferenceDomains"] = record.preferenceDomains }
            if let note = record.note { entry["note"] = note }
            return entry
        }

        if let summary {
            root["scan"] = [
                "containers": summary.total,
                "accessible": summary.accessible,
                "bytes": summary.bytes,
                "elapsed": summary.elapsed,
                "cancelled": summary.cancelled,
                "startedAt": ISO8601DateFormatter().string(from: summary.startedAt),
                "finishedAt": ISO8601DateFormatter().string(from: summary.finishedAt),
                "perClass": summary.perClass,
            ]
        }

        root["probes"] = probes.map { probe -> [String: Any] in
            [
                "preset": probe.preset.rawValue,
                "path": probe.preset.path,
                "reachable": probe.ok,
                "message": probe.message,
                "children": probe.childCount ?? -1,
                "elapsed": probe.elapsed,
            ]
        }

        return root
    }

    static func jsonData(sections: [InfoSection],
                         records: [ContainerRecord],
                         summary: ScanSummary?,
                         probes: [EscapeProbe]) -> Data? {
        let dictionary = dictionary(sections: sections, records: records, summary: summary, probes: probes)
        return try? JSONSerialization.data(withJSONObject: dictionary, options: [.prettyPrinted, .sortedKeys])
    }

    static func writeTemporaryReport(sections: [InfoSection],
                                     records: [ContainerRecord],
                                     summary: ScanSummary?,
                                     probes: [EscapeProbe]) -> URL? {
        guard let data = jsonData(sections: sections, records: records, summary: summary, probes: probes) else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "worse_query-\(formatter.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            LogConsole.shared.log("报告已写入 \(url.lastPathComponent)（\(Fmt.bytes(Int64(data.count)))）", level: .success)
            return url
        } catch {
            LogConsole.shared.log("写入报告失败：\(error.localizedDescription)", level: .error)
            return nil
        }
    }
}
