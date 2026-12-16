import Foundation

/// Captures received serial bytes in memory and writes a transcript file on stop.
///
/// Only RX is recorded — that is the same stream fed to Ghostty, so the log
/// matches what appears on screen (including remote echo of typed keys).
final class SessionLogger: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.meco.MecoSerial.session-logger")
    private var buffer = Data()
    private var startedAt: Date?
    private(set) var isLogging = false

    /// Soft cap so a long session cannot grow without bound.
    private let maxBufferBytes = 32 * 1024 * 1024
    /// Trim in batches: copying the whole buffer on every RX chunk at high
    /// baud rates burns the CPU and allocates for no benefit.
    private let trimSlackBytes = 4 * 1024 * 1024

    var bufferedByteCount: Int {
        queue.sync { buffer.count }
    }

    func start() {
        queue.sync {
            buffer.removeAll(keepingCapacity: true)
            startedAt = Date()
            isLogging = true
        }
    }

    /// Stops capture and returns the transcript bytes (header + RX), or `nil` if empty.
    func stopAndExport() -> Data? {
        queue.sync {
            defer {
                isLogging = false
                buffer.removeAll(keepingCapacity: false)
                startedAt = nil
            }

            guard !buffer.isEmpty || startedAt != nil else { return nil }

            var export = Data()
            let stamp = Self.timestampFormatter.string(from: startedAt ?? Date())
            if let header = "# MecoSerial session log started \(stamp)\n".data(using: .utf8) {
                export.append(header)
            }
            export.append(buffer)
            return export
        }
    }

    func discard() {
        queue.sync {
            isLogging = false
            buffer.removeAll(keepingCapacity: false)
            startedAt = nil
        }
    }

    func logRX(_ data: Data) {
        guard !data.isEmpty else { return }
        queue.async {
            guard self.isLogging else { return }
            self.buffer.append(data)
            if self.buffer.count > self.maxBufferBytes + self.trimSlackBytes {
                self.buffer.removeFirst(self.buffer.count - self.maxBufferBytes)
            }
        }
    }

    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()
}
