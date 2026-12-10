//
//  AppModel.swift
//  worse_query
//
//  Root observable object shared by every screen.
//

import Foundation
import UIKit
import Combine

enum RootTab: String, Hashable, CaseIterable {
    case overview
    case system
    case containers
    case sandbox
    case logs

    var title: String {
        switch self {
        case .overview: return "概览"
        case .system: return "系统"
        case .containers: return "容器"
        case .sandbox: return "沙盒"
        case .logs: return "日志"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .system: return "cpu"
        case .containers: return "shippingbox"
        case .sandbox: return "lock.open"
        case .logs: return "terminal"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    let log = LogConsole.shared
    let containers = ContainerStore()

    @Published var selectedTab: RootTab = .overview
    @Published private(set) var systemSections: [InfoSection] = []
    @Published private(set) var probes: [EscapeProbe] = []
    @Published private(set) var isProbing = false
    @Published var escapeRevision = 0
    @Published var exportURL: ExportItem?
    @Published var lastRefresh = Date.distantPast

    @Published var groupIdentifier: String {
        didSet { AppConfig.groupIdentifier = groupIdentifier }
    }

    @Published var flagsMode: EscapeFlagsMode {
        didSet { UserDefaults.standard.set(flagsMode.rawValue, forKey: AppConfig.flagsModeKey) }
    }

    init() {
        let storedGroup = UserDefaults.standard.string(forKey: AppConfig.groupIdentifierKey) ?? ""
        self.groupIdentifier = storedGroup.isEmpty ? AppConfig.defaultGroupIdentifier : storedGroup

        let storedMode = UserDefaults.standard.string(forKey: AppConfig.flagsModeKey) ?? ""
        self.flagsMode = EscapeFlagsMode(rawValue: storedMode) ?? .auto

        refreshSystemInfo()

        #if DEBUG
        // Developer convenience: `-startTab system|containers|sandbox|logs`
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-startTab"), index + 1 < arguments.count,
           let tab = RootTab(rawValue: arguments[index + 1]) {
            selectedTab = tab
        }
        if arguments.contains("-autoScan") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.startScan() }
        }
        if arguments.contains("-autoProbe") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.probeAll() }
        }
        if arguments.contains("-probeAlt") {
            self.probes = SandboxEscape.shared.probeAll(group: self.groupIdentifier, mode: .alternate)
            self.escapeRevision += 1
            self.writeDebugReport(named: "report-alt.json")
        }
        if arguments.contains("-autoExport") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                self.probeAll()
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                    self.refreshSystemInfo()
                    self.writeDebugReport()
                }
            }
        }
        #endif
    }

    // MARK: Derived state

    var activeExtensionCount: Int { SandboxEscape.shared.activeCount }

    var escapeActive: Bool { activeExtensionCount > 0 }

    var groupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.groupIdentifier) != nil
    }

    var deviceSummary: String {
        #if targetEnvironment(simulator)
        let name = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? UIDevice.current.model
        return "\(name) · 模拟器"
        #else
        return "\(UIDevice.current.name) · \(Sysctl.string("hw.model") ?? UIDevice.current.model)"
        #endif
    }

    var osSummary: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let build = Sysctl.string("kern.osversion") ?? ""
        return "iOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion) \(build)"
    }

    // MARK: Actions

    func refreshSystemInfo() {
        systemSections = SystemInfoCollector.collect()
        lastRefresh = Date()
    }

    func probeAll() {
        guard !isProbing else { return }
        isProbing = true
        let group = groupIdentifier
        let mode = flagsMode

        Task.detached(priority: .userInitiated) {
            let results = SandboxEscape.shared.probeAll(group: group, mode: mode)
            await MainActor.run {
                self.probes = results
                self.isProbing = false
                self.escapeRevision += 1
                for probe in results {
                    let path = probe.preset.path
                    if probe.ok {
                        LogConsole.shared.log("可达 \(path) · \(probe.message)", level: .success)
                    } else {
                        LogConsole.shared.log("不可达 \(path) · \(probe.message)", level: .debug)
                    }
                }
                let reachable = results.filter(\.ok).count
                LogConsole.shared.log("可达性探测完成：\(reachable) / \(results.count) 个容器根可达",
                                      level: reachable > 0 ? .success : .warning)
            }
        }
    }

    func releaseAll() {
        SandboxEscape.shared.releaseAll()
        escapeRevision += 1
        log.log("已释放全部沙盒扩展", level: .info)
    }

    func exportReport() {
        guard let url = ReportBuilder.writeTemporaryReport(sections: systemSections,
                                                           records: containers.records,
                                                           summary: containers.summary,
                                                           probes: probes) else { return }
        exportURL = ExportItem(url: url)
    }

    func startScan() {
        containers.start(group: groupIdentifier, mode: flagsMode)
    }

    #if DEBUG
    /// Dumps the current system information + probe results into Documents/report.json so it can be
    /// pulled off the device with `devicectl device copy from`.
    func writeDebugReport(named name: String = "report.json") {
        guard let data = ReportBuilder.jsonData(sections: systemSections,
                                                records: containers.records,
                                                summary: containers.summary,
                                                probes: probes) else { return }
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = documents.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            log.log("调试报告已写入 Documents/report.json", level: .success)
        } catch {
            log.log("写入调试报告失败：\(error.localizedDescription)", level: .error)
        }
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.groupIdentifier) {
            let marker = group.appendingPathComponent("group-ok.txt")
            try? "group container reachable at \(Date())".write(to: marker, atomically: true, encoding: .utf8)
        }
    }
    #endif
}
