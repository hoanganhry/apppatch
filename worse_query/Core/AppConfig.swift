//
//  AppConfig.swift
//  worse_query
//
//  Central configuration for the sandbox escape tool.
//

import Foundation

enum AppConfig {
    /// Default App Group identifier. A group you control is required for the escape to work.
    static let defaultGroupIdentifier = "group.cc.forcequit.worse-query"

    static let groupIdentifierKey = "sandbox.groupIdentifier"
    static let flagsModeKey = "sandbox.flagsMode"

    static var groupIdentifier: String {
        get {
            let stored = UserDefaults.standard.string(forKey: groupIdentifierKey) ?? ""
            return stored.isEmpty ? defaultGroupIdentifier : stored
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(trimmed.isEmpty ? defaultGroupIdentifier : trimmed, forKey: groupIdentifierKey)
        }
    }

    static var versionDescription: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "2.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    static var bundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? "unknown"
    }

    static var operatingSystemMajor: Int {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    }

    /// Human readable iOS generation label used across the UI.
    static var platformLabel: String {
        "iOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)"
    }
}
