//
//  ContainerStore.swift
//  worse_query
//
//  Main-actor view model that drives ContainerScanner and holds the results.
//

import Foundation
import Combine

@MainActor
final class ContainerStore: ObservableObject {
    @Published private(set) var records: [ContainerRecord] = []
    @Published private(set) var isScanning = false
    @Published private(set) var progress = ScanProgress()
    @Published private(set) var summary: ScanSummary?
    @Published private(set) var lastScan: Date?
    @Published private(set) var selectedClasses: Set<ContainerClass> = Set(ContainerClass.allCases)
    @Published var options = ScanOptions()

    private var task: Task<Void, Never>?

    var hasResults: Bool { !records.isEmpty }

    var accessibleCount: Int { records.filter(\.accessible).count }

    var totalBytes: Int64 { records.reduce(0) { $0 + ($1.sizeBytes ?? 0) } }

    func count(for containerClass: ContainerClass) -> Int {
        records.reduce(0) { $0 + ($1.containerClass == containerClass ? 1 : 0) }
    }

    func records(for containerClass: ContainerClass) -> [ContainerRecord] {
        records.filter { $0.containerClass == containerClass }
    }

    func toggle(_ containerClass: ContainerClass) {
        if selectedClasses.contains(containerClass) {
            selectedClasses.remove(containerClass)
        } else {
            selectedClasses.insert(containerClass)
        }
    }

    func start(group: String = AppConfig.groupIdentifier, mode: EscapeFlagsMode = .auto) {
        guard !isScanning else { return }

        let classes = ContainerClass.allCases.filter { selectedClasses.contains($0) }
        guard !classes.isEmpty else {
            LogConsole.shared.log("没有选择任何容器类别", level: .warning)
            return
        }

        records.removeAll()
        summary = nil
        progress = ScanProgress(phase: "准备中")
        isScanning = true

        let options = options
        LogConsole.shared.log("开始扫描：\(classes.map(\.title).joined(separator: "、"))", level: .info)

        task = Task { [weak self] in
            guard let self else { return }
            let stream = ContainerScanner.events(classes: classes, group: group, mode: mode, options: options)
            for await event in stream {
                if Task.isCancelled { break }
                apply(event)
            }
            self.finishIfNeeded()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        isScanning = false
        progress = ScanProgress(phase: "已取消", detail: "")
    }

    private func apply(_ event: ScanEvent) {
        switch event {
        case .phase(let phase):
            progress.phase = phase
            progress.detail = ""
        case .note(let note):
            LogConsole.shared.log(note, level: .info)
        case .progress(let value):
            progress = value
        case .record(let record):
            records.append(record)
        case .finished(let value):
            summary = value
            lastScan = value.finishedAt
            progress = ScanProgress(phase: value.cancelled ? "已取消" : "完成",
                                    detail: "\(value.total) 个容器 · \(Fmt.bytes(value.bytes))",
                                    fraction: 1)
            LogConsole.shared.log("扫描结束：\(value.total) 个容器，可访问 \(value.accessible)，占用 \(Fmt.bytes(value.bytes))，耗时 \(Fmt.duration(value.elapsed))", level: value.cancelled ? .warning : .success)
            isScanning = false
            task = nil
        }
    }

    private func finishIfNeeded() {
        if isScanning {
            isScanning = false
            task = nil
        }
    }

    // MARK: Filtering

    func filtered(search: String, onlyAccessible: Bool) -> [ContainerRecord] {
        var result = records
        if onlyAccessible {
            result = result.filter(\.accessible)
        }
        let query = search.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            result = result.filter {
                $0.displayIdentifier.localizedCaseInsensitiveContains(query)
                    || $0.path.localizedCaseInsensitiveContains(query)
            }
        }
        return result
    }
}
