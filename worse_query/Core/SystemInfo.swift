//
//  SystemInfo.swift
//  worse_query
//
//  Collects "key system information" for the dashboard: device identity, SoC / memory,
//  storage, power and thermal state, display, networking, locale, process environment,
//  code-signing entitlements and common jailbreak / debugger artifacts.
//

import Foundation
import UIKit
import Darwin

// MARK: - Models

struct InfoItem: Identifiable, Hashable, Sendable {
    let label: String
    let value: String
    var footnote: String?
    var mono: Bool

    init(_ label: String, _ value: String, footnote: String? = nil, mono: Bool = false) {
        self.label = label
        self.value = value
        self.footnote = footnote
        self.mono = mono
    }

    var id: String { "\(label)|\(value)|\(footnote ?? "")" }
}

struct InfoSection: Identifiable, Hashable, Sendable {
    let title: String
    let symbol: String
    let items: [InfoItem]

    var id: String { title }

    init(_ title: String, symbol: String, items: [InfoItem]) {
        self.title = title
        self.symbol = symbol
        self.items = items
    }
}

// MARK: - sysctl helpers

enum Sysctl {
    static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size + 1)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    static func uint64(_ name: String) -> UInt64? {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0, size == MemoryLayout<UInt64>.size else { return nil }
        return value
    }

    static func int32(_ name: String) -> Int32? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0, size == MemoryLayout<Int32>.size else { return nil }
        return value
    }

    static func timevalValue(_ name: String) -> timeval? {
        var value = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }

    /// Flattens a fixed-size C char tuple (utsname fields, statfs fields, …) into a String.
    static func cString<T>(_ value: T) -> String {
        var copy = value
        return withUnsafePointer(to: &copy) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<T>.size) { chars in
                String(cString: chars)
            }
        }
    }
}

// MARK: - Collector

enum SystemInfoCollector {

    static func collect() -> [InfoSection] {
        var sections: [InfoSection] = []
        sections.append(deviceSection())
        sections.append(hardwareSection())
        sections.append(storageSection())
        sections.append(powerSection())
        sections.append(displaySection())
        sections.append(networkSection())
        sections.append(localeSection())
        sections.append(processSection())
        sections.append(signingSection())
        sections.append(securityPostureSection())
        return sections
    }

    // MARK: Device

    static func deviceSection() -> InfoSection {
        let device = UIDevice.current
        var items: [InfoItem] = []

        items.append(InfoItem("设备名称", device.name))
        items.append(InfoItem("机型", device.model))
        items.append(InfoItem("本地化机型", device.localizedModel))
        if let identifier = Sysctl.string("hw.model") {
            items.append(InfoItem("机型标识", identifier, mono: true))
        }
        items.append(InfoItem("系统", "\(device.systemName) \(device.systemVersion)"))
        if let build = Sysctl.string("kern.osversion") {
            items.append(InfoItem("系统构建号", build, mono: true))
        }
        items.append(InfoItem("版本描述", ProcessInfo.processInfo.operatingSystemVersionString))

        if let unameInfo = unameValues() {
            items.append(InfoItem("内核", unameInfo.release, mono: true))
            items.append(InfoItem("内核版本", unameInfo.version, footnote: "Darwin \(unameInfo.release)", mono: true))
            items.append(InfoItem("架构", unameInfo.machine, mono: true))
            items.append(InfoItem("主机名", unameInfo.nodename, mono: true))
            items.append(InfoItem("内核类型", unameInfo.sysname, mono: true))
        }

        items.append(InfoItem("平台", AppConfig.platformLabel))
        items.append(InfoItem("启动时间", Fmt.date(bootDate()), footnote: "已运行 \(Fmt.uptime(ProcessInfo.processInfo.systemUptime))"))
        items.append(InfoItem("设备家族", targetDeviceFamily()))

        if let simulator = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] {
            items.append(InfoItem("模拟器", simulator))
        }

        return InfoSection("设备与系统", symbol: "iphone", items: items)
    }

    // MARK: Hardware

    static func hardwareSection() -> InfoSection {
        var items: [InfoItem] = []

        let cores = ProcessInfo.processInfo.processorCount
        let active = ProcessInfo.processInfo.activeProcessorCount
        items.append(InfoItem("CPU 核心", "\(cores) 核（活跃 \(active)）"))

        if let physical = Sysctl.int32("hw.physicalcpu") {
            items.append(InfoItem("物理核心", "\(physical)"))
        }
        if let logical = Sysctl.int32("hw.logicalcpu") {
            items.append(InfoItem("逻辑核心", "\(logical)"))
        }
        if let cpuType = Sysctl.int32("hw.cputype") {
            items.append(InfoItem("CPU 类型", "\(cpuType)", footnote: "cputype", mono: true))
        }
        if let subType = Sysctl.int32("hw.cpusubtype") {
            items.append(InfoItem("CPU 子类型", "\(subType)", footnote: "cpusubtype", mono: true))
        }
        if let family = Sysctl.int32("hw.cpufamily") {
            items.append(InfoItem("CPU Family", Fmt.hex(UInt64(UInt32(bitPattern: family))), mono: true))
        }
        if let l1 = Sysctl.uint64("hw.l1icachesize") {
            items.append(InfoItem("L1 指令缓存", Fmt.bytes(Int64(l1))))
        }
        if let l2 = Sysctl.uint64("hw.l2cachesize") {
            items.append(InfoItem("L2 缓存", Fmt.bytes(Int64(l2))))
        }
        if let line = Sysctl.uint64("hw.cachelinesize") {
            items.append(InfoItem("缓存行大小", Fmt.bytes(Int64(line))))
        }
        if let pageSize = Sysctl.uint64("hw.pagesize") {
            items.append(InfoItem("内存页大小", Fmt.bytes(Int64(pageSize))))
        }

        if let memory = Sysctl.uint64("hw.memsize") {
            items.append(InfoItem("物理内存", Fmt.bytes(Int64(memory))))
        }
        if let footprint = processFootprint() {
            items.append(InfoItem("进程占用", Fmt.bytes(Int64(footprint))))
        }

        items.append(InfoItem("GPU", gpuDescription()))

        return InfoSection("芯片与内存", symbol: "cpu", items: items)
    }

    // MARK: Storage

    static func storageSection() -> InfoSection {
        var items: [InfoItem] = []
        let home = NSHomeDirectory()

        if let attributes = try? FileManager.default.attributesOfFileSystem(forPath: home) {
            let total = (attributes[.systemSize] as? NSNumber)?.int64Value
            let free = (attributes[.systemFreeSize] as? NSNumber)?.int64Value
            if let total {
                items.append(InfoItem("总容量", Fmt.bytes(total)))
            }
            if let free {
                items.append(InfoItem("可用容量", Fmt.bytes(free)))
            }
            if let total, let free, total > 0 {
                items.append(InfoItem("已用容量", Fmt.bytes(total - free), footnote: "占用 \(Fmt.percent(Double(total - free) / Double(total)))"))
            }
        }

        if let values = try? URL(fileURLWithPath: home).resourceValues(forKeys: [
            .volumeNameKey,
            .volumeIsReadOnlyKey,
            .volumeIsBrowsableKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]) {
            if let name = values.volumeName {
                items.append(InfoItem("数据卷", name))
            }
            if let important = values.volumeAvailableCapacityForImportantUsage {
                items.append(InfoItem("可供重要用途", Fmt.bytes(Int64(important))))
            }
            if let readOnly = values.volumeIsReadOnly {
                items.append(InfoItem("只读卷", Fmt.bool(readOnly)))
            }
        }

        items.append(InfoItem("文件系统", fileSystemType(at: home), mono: true))
        items.append(InfoItem("沙盒根目录", home, mono: true))
        items.append(InfoItem("临时目录", NSTemporaryDirectory(), mono: true))

        return InfoSection("存储", symbol: "internaldrive", items: items)
    }

    // MARK: Power & thermal

    static func powerSection() -> InfoSection {
        var items: [InfoItem] = []
        let device = UIDevice.current

        device.isBatteryMonitoringEnabled = true
        let level = device.batteryLevel
        if level >= 0 {
            items.append(InfoItem("电量", Fmt.percent(Double(level))))
        } else {
            items.append(InfoItem("电量", "不可用"))
        }
        items.append(InfoItem("电池状态", batteryStateText(device.batteryState)))
        items.append(InfoItem("低电量模式", Fmt.bool(ProcessInfo.processInfo.isLowPowerModeEnabled)))
        items.append(InfoItem("散热状态", thermalStateText(ProcessInfo.processInfo.thermalState)))

        return InfoSection("电源与散热", symbol: "battery.75percent", items: items)
    }

    // MARK: Display

    static func displaySection() -> InfoSection {
        var items: [InfoItem] = []

        if let screen = primaryScreen() {
            let bounds = screen.bounds
            let native = screen.nativeBounds
            items.append(InfoItem("屏幕尺寸", String(format: "%.0f × %.0f pt", bounds.width, bounds.height)))
            items.append(InfoItem("原生分辨率", String(format: "%.0f × %.0f px", native.width, native.height)))
            items.append(InfoItem("缩放", String(format: "@%.0fx", screen.scale)))
            items.append(InfoItem("亮度", Fmt.percent(Double(screen.brightness))))
        } else {
            items.append(InfoItem("屏幕", "未连接"))
        }

        items.append(InfoItem("界面样式", traitStyle()))
        items.append(InfoItem("方向", interfaceOrientation()))

        return InfoSection("显示", symbol: "display", items: items)
    }

    // MARK: Network

    static func networkSection() -> InfoSection {
        var items: [InfoItem] = []

        if let host = Sysctl.string("kern.hostname") {
            items.append(InfoItem("主机名", host, mono: true))
        }
        items.append(InfoItem("本地主机名", ProcessInfo.processInfo.hostName, mono: true))

        let interfaces = NetworkInterface.all()
        if interfaces.isEmpty {
            items.append(InfoItem("网络接口", "未发现"))
        } else {
            for interface in interfaces {
                items.append(InfoItem(interface.name, interface.address, footnote: interface.family, mono: true))
            }
        }

        return InfoSection("网络", symbol: "network", items: items)
    }

    // MARK: Locale

    static func localeSection() -> InfoSection {
        var items: [InfoItem] = []
        let locale = Locale.current
        let timeZone = TimeZone.current

        items.append(InfoItem("区域", locale.identifier))
        items.append(InfoItem("语言", locale.language.languageCode?.identifier ?? "未知", footnote: Locale.preferredLanguages.joined(separator: ", ")))
        items.append(InfoItem("时区", timeZone.identifier, footnote: timeZone.abbreviation() ?? ""))
        items.append(InfoItem("UTC 偏移", "\(timeZone.secondsFromGMT() / 3600) 小时"))
        items.append(InfoItem("日历", "\(locale.calendar.identifier)"))
        items.append(InfoItem("货币", locale.currency?.identifier ?? "未知"))
        items.append(InfoItem("测量单位", locale.measurementSystem == .metric ? "公制" : "英制"))

        return InfoSection("区域", symbol: "globe", items: items)
    }

    // MARK: Process

    static func processSection() -> InfoSection {
        var items: [InfoItem] = []
        let process = ProcessInfo.processInfo
        let bundle = Bundle.main

        items.append(InfoItem("进程名", process.processName))
        items.append(InfoItem("PID", "\(process.processIdentifier)", footnote: "父进程 \(getppid())", mono: true))
        items.append(InfoItem("UID / GID", "\(getuid()) / \(getgid())", footnote: "euid \(geteuid())"))
        items.append(InfoItem("用户", NSUserName()))
        items.append(InfoItem("启动时间", Fmt.date(processStartDate())))
        items.append(InfoItem("App 版本", AppConfig.versionDescription))
        items.append(InfoItem("Bundle ID", AppConfig.bundleIdentifier, mono: true))
        items.append(InfoItem("可执行文件", bundle.executablePath ?? "未知", mono: true))
        items.append(InfoItem("Bundle 路径", bundle.bundlePath, mono: true))

        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.groupIdentifier) {
            items.append(InfoItem("App Group", AppConfig.groupIdentifier, footnote: groupURL.path, mono: true))
        } else {
            items.append(InfoItem("App Group", "不可用", footnote: AppConfig.groupIdentifier))
        }

        items.append(InfoItem("已消费扩展", "\(SandboxEscape.shared.activeCount)", footnote: "累计 \(SandboxEscape.shared.statistics.acquired) 次"))

        if let sdk = bundle.infoDictionary?["DTSDKName"] as? String {
            items.append(InfoItem("构建 SDK", sdk, mono: true))
        }

        return InfoSection("运行环境", symbol: "gearshape", items: items)
    }

    // MARK: Signing

    static func signingSection() -> InfoSection {
        var items: [InfoItem] = []

        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") else {
            items.append(InfoItem("描述文件", "未嵌入", footnote: "App Store / 已剥离签名描述文件"))
            items.append(InfoItem("get-task-allow", "未知"))
            return InfoSection("签名与权限", symbol: "signature", items: items)
        }

        guard let data = try? Data(contentsOf: url) else {
            items.append(InfoItem("描述文件", "读取失败"))
            return InfoSection("签名与权限", symbol: "signature", items: items)
        }

        guard let xmlStart = data.range(of: Data("<?xml".utf8)),
              let xmlEnd = data.range(of: Data("</plist>".utf8), in: xmlStart.lowerBound..<data.count) else {
            items.append(InfoItem("描述文件", "解析失败", footnote: "未找到内嵌 plist"))
            return InfoSection("签名与权限", symbol: "signature", items: items)
        }

        let plistData = data.subdata(in: xmlStart.lowerBound..<xmlEnd.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            items.append(InfoItem("描述文件", "解析失败"))
            return InfoSection("签名与权限", symbol: "signature", items: items)
        }

        let entitlements = plist["Entitlements"] as? [String: Any] ?? [:]

        if let name = plist["Name"] as? String {
            items.append(InfoItem("描述文件", name))
        }
        if let team = plist["TeamIdentifier"] as? [String], let first = team.first {
            items.append(InfoItem("团队 ID", first, mono: true))
        }
        if let appIdentifier = entitlements["application-identifier"] as? String {
            items.append(InfoItem("应用标识", appIdentifier, mono: true))
        }
        if let getTaskAllow = entitlements["get-task-allow"] as? Bool {
            items.append(InfoItem("调试权限", Fmt.bool(getTaskAllow), footnote: "get-task-allow"))
        }
        if let groups = entitlements["com.apple.security.application-groups"] as? [String] {
            items.append(InfoItem("App Groups", "\(groups.count) 个", footnote: groups.joined(separator: "\n"), mono: true))
        }
        if let expiration = plist["ExpirationDate"] as? Date {
            let expired = expiration < Date()
            items.append(InfoItem("过期时间", Fmt.date(expiration), footnote: expired ? "已过期" : "有效"))
        }
        if let provisionsAllDevices = plist["ProvisionsAllDevices"] as? Bool {
            items.append(InfoItem("企业签名", Fmt.bool(provisionsAllDevices)))
        }

        return InfoSection("签名与权限", symbol: "signature", items: items)
    }

    // MARK: Security posture

    static func securityPostureSection() -> InfoSection {
        var items: [InfoItem] = []

        let jailbreakPaths: [(String, String)] = [
            ("/var/jb", "Rootless 越狱根"),
            ("/Applications/Cydia.app", "Cydia"),
            ("/Applications/Sileo.app", "Sileo"),
            ("/usr/sbin/sshd", "SSH 守护进程"),
            ("/bin/bash", "Bash"),
            ("/usr/lib/libsubstrate.dylib", "Substrate"),
            ("/Library/MobileSubstrate", "MobileSubstrate"),
            ("/var/lib/dpkg/status", "dpkg 数据库"),
        ]

        let found = jailbreakPaths.filter { FileManager.default.fileExists(atPath: $0.0) }
        items.append(InfoItem("越狱痕迹", found.isEmpty ? "未发现" : "\(found.count) 项"))
        for entry in found {
            items.append(InfoItem(entry.1, "存在", footnote: entry.0, mono: true))
        }

        let environment = ProcessInfo.processInfo.environment
        let debugKeys = ["DYLD_INSERT_LIBRARIES", "DYLD_LIBRARY_PATH", "DYLD_FRAMEWORK_PATH"]
        let injected = debugKeys.compactMap { key in environment[key].map { (key, $0) } }
        items.append(InfoItem("DYLD 注入", injected.isEmpty ? "无" : "\(injected.count) 项"))
        for entry in injected {
            items.append(InfoItem(entry.0, entry.1, mono: true))
        }

        let tmpHome = NSTemporaryDirectory()
        let probeURL = URL(fileURLWithPath: tmpHome).appendingPathComponent("wq_write_probe_\(UUID().uuidString)")
        let writable = (try? "probe".write(to: probeURL, atomically: true, encoding: .utf8)) != nil
        try? FileManager.default.removeItem(at: probeURL)
        items.append(InfoItem("沙盒可写", Fmt.bool(writable)))

        items.append(InfoItem("扩展状态", SandboxEscape.shared.activeCount > 0 ? "已持有 \(SandboxEscape.shared.activeCount) 个" : "未持有"))

        return InfoSection("安全态势", symbol: "lock.shield", items: items)
    }

    // MARK: - Helpers

    struct UnameValues {
        let sysname: String
        let nodename: String
        let release: String
        let version: String
        let machine: String
    }

    static func unameValues() -> UnameValues? {
        var info = utsname()
        guard uname(&info) == 0 else { return nil }
        return UnameValues(
            sysname: Sysctl.cString(info.sysname),
            nodename: Sysctl.cString(info.nodename),
            release: Sysctl.cString(info.release),
            version: Sysctl.cString(info.version),
            machine: Sysctl.cString(info.machine)
        )
    }

    static func bootDate() -> Date? {
        guard let tv = Sysctl.timevalValue("kern.boottime") else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(tv.tv_sec) + TimeInterval(tv.tv_usec) / 1_000_000)
    }

    static func processStartDate() -> Date? {
        let uptime = ProcessInfo.processInfo.systemUptime
        guard let boot = bootDate() else { return nil }
        return boot.addingTimeInterval(uptime)
    }

    static func processFootprint() -> UInt64? {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return info.resident_size
    }

    static func fileSystemType(at path: String) -> String {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return "未知" }
        return Sysctl.cString(info.f_fstypename)
    }

    static func gpuDescription() -> String {
        #if targetEnvironment(simulator)
        return "模拟器 GPU"
        #else
        return Sysctl.string("hw.model").map { "Apple GPU (\($0))" } ?? "Apple GPU"
        #endif
    }

    static func targetDeviceFamily() -> String {
        switch UIDevice.current.userInterfaceIdiom {
        case .phone: return "iPhone"
        case .pad: return "iPad"
        case .tv: return "Apple TV"
        case .carPlay: return "CarPlay"
        case .mac: return "Mac"
        case .vision: return "Vision"
        case .unspecified: return "未知"
        @unknown default: return "未知"
        }
    }

    static func primaryScreen() -> UIScreen? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let screen = scenes.first?.screen { return screen }
        if let screen = scenes.flatMap({ $0.windows }).first?.screen { return screen }
        return nil
    }

    static func batteryStateText(_ state: UIDevice.BatteryState) -> String {
        switch state {
        case .unknown: return "未知"
        case .unplugged: return "使用电池"
        case .charging: return "充电中"
        case .full: return "已充满"
        @unknown default: return "未知"
        }
    }

    static func thermalStateText(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "正常"
        case .fair: return "偏高"
        case .serious: return "严重"
        case .critical: return "临界"
        @unknown default: return "未知"
        }
    }

    static func traitStyle() -> String {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let style = scenes.first?.traitCollection.userInterfaceStyle
        switch style {
        case .dark: return "深色"
        case .light: return "浅色"
        default: return "跟随系统"
        }
    }

    static func interfaceOrientation() -> String {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        switch scenes.first?.effectiveGeometry.interfaceOrientation {
        case .portrait: return "竖屏"
        case .portraitUpsideDown: return "竖屏（倒置）"
        case .landscapeLeft: return "横屏（左）"
        case .landscapeRight: return "横屏（右）"
        default: return "未知"
        }
    }
}

// MARK: - Network interfaces

struct NetworkInterface: Identifiable, Sendable {
    let name: String
    let address: String
    let family: String

    var id: String { "\(name)|\(family)|\(address)" }

    static func all() -> [NetworkInterface] {
        var results: [NetworkInterface] = []
        var head: UnsafeMutablePointer<ifaddrs>?

        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let pointer = cursor {
            let entry = pointer.pointee
            defer { cursor = entry.ifa_next }

            guard let address = entry.ifa_addr else { continue }
            let family = address.pointee.sa_family
            guard family == UInt8(AF_INET) || family == UInt8(AF_INET6) else { continue }

            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            guard result == 0 else { continue }

            let name = entry.ifa_name.map { String(cString: $0) } ?? "?"
            let text = String(cString: host)
            if text.hasPrefix("fe80::") { continue } // link-local noise

            results.append(NetworkInterface(name: name, address: text, family: family == UInt8(AF_INET) ? "IPv4" : "IPv6"))
        }

        return results.sorted { lhs, rhs in
            if lhs.family != rhs.family { return lhs.family > rhs.family }
            if lhs.name != rhs.name { return lhs.name < rhs.name }
            return lhs.address < rhs.address
        }
    }
}
