import Foundation

/// Bounded receive buffer for MCP read/wait_for while still teeing to the terminal.
final class MCPRXBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()
    private var readCursor = 0
    private let maxBytes: Int

    init(maxBytes: Int = 256 * 1024) {
        self.maxBytes = maxBytes
    }

    func append(_ data: Data) {
        guard !data.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }

        storage.append(data)
        if storage.count > maxBytes {
            let overflow = storage.count - maxBytes
            storage.removeFirst(overflow)
            readCursor = max(0, readCursor - overflow)
        }
    }

    func read(maxBytes: Int? = nil) -> Data {
        lock.lock()
        defer { lock.unlock() }

        guard readCursor < storage.count else { return Data() }
        let upperBound = storage.count
        let end: Int
        if let maxBytes, maxBytes > 0 {
            end = min(readCursor + maxBytes, upperBound)
        } else {
            end = upperBound
        }
        let slice = storage[readCursor ..< end]
        readCursor = end
        return Data(slice)
    }

    func unreadText(from cursor: Int) -> String {
        lock.lock()
        defer { lock.unlock() }
        guard cursor < storage.count else { return "" }
        return String(decoding: storage[cursor...], as: UTF8.self)
    }

    var bufferedByteCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return max(0, storage.count - readCursor)
    }

    var totalStoredBytes: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage.count
    }

    func snapshotFromReadCursor() -> String {
        lock.lock()
        defer { lock.unlock() }
        guard readCursor < storage.count else { return "" }
        return String(decoding: storage[readCursor...], as: UTF8.self)
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll(keepingCapacity: false)
        readCursor = 0
    }
}
