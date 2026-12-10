//
//  LogConsole.swift
//  worse_query
//
//  Structured in-app log with optional stdout / stderr capture.
//  Replaces the old pipe-only Console implementation.
//

import Foundation
import Combine

final class LogConsole: ObservableObject, @unchecked Sendable {
    enum Level: String, CaseIterable, Identifiable, Sendable {
        case debug
        case info
        case success
        case warning
        case error

        var id: String { rawValue }

        var title: String {
            switch self {
            case .debug: return "调试"
            case .info: return "信息"
            case .success: return "成功"
            case .warning: return "警告"
            case .error: return "错误"
            }
        }

        var symbol: String {
            switch self {
            case .debug: return "ant"
            case .info: return "info.circle"
            case .success: return "checkmark.circle"
            case .warning: return "exclamationmark.triangle"
            case .error: return "xmark.octagon"
            }
        }
    }

    struct Entry: Identifiable, Sendable {
        let id = UUID()
        let date: Date
        let timeText: String
        let level: Level
        let message: String
    }

    static let shared = LogConsole()

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var isCapturing = false

    private let maxEntries = 800
    private let queue = DispatchQueue(label: "cc.forcequit.worse-query.log")
    private var pipe: Pipe?
    private var originalOut: Int32 = -1
    private var pendingText = ""

    // MARK: - Public API

    func log(_ message: String, level: Level = .info) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        let now = Date()
        let entry = Entry(date: now, timeText: formatter.string(from: now), level: level, message: message)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.entries.append(entry)
            if self.entries.count > self.maxEntries {
                self.entries.removeFirst(self.entries.count - self.maxEntries)
            }
        }
    }

    func clear() {
        DispatchQueue.main.async { [weak self] in
            self?.entries.removeAll()
        }
    }

    func plainText() -> String {
        entries.map { "\($0.timeText) [\($0.level.title)] \($0.message)" }.joined(separator: "\n")
    }

    // MARK: - stdout capture

    func startCapture() {
        guard !isCapturing else { return }

        let newPipe = Pipe()
        let saved = dup(STDOUT_FILENO)
        guard saved >= 0 else {
            log("无法复制 stdout 句柄", level: .error)
            return
        }
        originalOut = saved

        dup2(newPipe.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
        setvbuf(stdout, nil, _IONBF, 0)

        newPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self, !data.isEmpty else { return }

            // Mirror to the original console so Xcode / Console.app still sees it.
            if self.originalOut >= 0 {
                data.withUnsafeBytes { raw in
                    _ = write(self.originalOut, raw.baseAddress, data.count)
                }
            }
            self.ingest(data)
        }

        pipe = newPipe
        isCapturing = true
        log("已接管 stdout，C / Objective-C 输出会显示在这里", level: .debug)
    }

    func stopCapture() {
        guard isCapturing else { return }

        pipe?.fileHandleForReading.readabilityHandler = nil
        try? pipe?.fileHandleForWriting.close()
        if originalOut >= 0 {
            dup2(originalOut, STDOUT_FILENO)
            close(originalOut)
            originalOut = -1
        }
        pipe = nil
        isCapturing = false
        log("已恢复原始 stdout", level: .debug)
    }

    private func ingest(_ data: Data) {
        let text = String(decoding: data, as: UTF8.self)
        guard !text.isEmpty else { return }

        queue.async { [weak self] in
            guard let self else { return }
            self.pendingText += text
            var lines: [String] = []
            while let index = self.pendingText.firstIndex(of: "\n") {
                lines.append(String(self.pendingText[self.pendingText.startIndex..<index]))
                self.pendingText = String(self.pendingText[self.pendingText.index(after: index)...])
            }
            if self.pendingText.count > 4_096 {
                lines.append(self.pendingText)
                self.pendingText = ""
            }
            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                self.log("[stdio] \(trimmed)", level: .debug)
            }
        }
    }
}
