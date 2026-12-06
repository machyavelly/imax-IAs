import AppKit
import Foundation

/// Writes uncaught Objective-C exceptions to ~/Library/Logs/iMax IA/exceptions.log
/// so a sudden quit leaves something readable behind.
enum AppLog {

    static var folder: URL {
        let url = FileManager.default
            .urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/iMax IA", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var file: URL { folder.appendingPathComponent("exceptions.log") }

    static func installExceptionHandler() {
        NSSetUncaughtExceptionHandler { exception in
            let stamp = ISO8601DateFormatter().string(from: Date())
            let text = """
            ===== \(stamp) =====
            \(exception.name.rawValue): \(exception.reason ?? "no reason")
            \(exception.callStackSymbols.joined(separator: "\n"))


            """
            AppLog.append(text)
        }
    }

    static func append(_ text: String) {
        let data = Data(text.utf8)
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: file)
        }
    }

    /// What happened each time Quick Look was asked for, in quicklook.log.
    static func quickLook(_ line: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let data = Data("\(stamp)  \(line)\n".utf8)
        let url = folder.appendingPathComponent("quicklook.log")
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }

    /// What the WhatsApp additions did, in whatsapp.log.
    static func whatsapp(_ line: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let data = Data("\(stamp)  \(line)\n".utf8)
        let url = folder.appendingPathComponent("whatsapp.log")
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }

    /// Every step of sending a file to an assistant, in send.log.
    static func send(_ line: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let data = Data("\(stamp)  \(line)\n".utf8)
        let url = folder.appendingPathComponent("send.log")
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }

    static func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting([file])
    }
}
