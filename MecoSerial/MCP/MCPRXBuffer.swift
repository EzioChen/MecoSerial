import Foundation

/// Bounded receive buffer for MCP read/wait_for while still teeing to the terminal.
final class MCPRXBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()
    private var readCursor = 0
    private let maxBytes: Int
    private let timestampFormatter: DateFormatter

    /// Chunk arrival anchors: absolute storage index where a received chunk
    /// began, plus the host time it was processed. Used to stamp returned
    /// lines with host time only when the caller asks for it.
    private var anchors: [(offset: Int, date: Date)] = []
    private let maxAnchors = 4096

    init(maxBytes: Int = 256 * 1024, timeZone: TimeZone = .current) {
        self.maxBytes = maxBytes
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm:ss.SSS"
        timestampFormatter = formatter
    }

    func append(_ data: Data, at date: Date = Date()) {
        guard !data.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }

        anchors.append((storage.endIndex, date))
        if anchors.count > maxAnchors {
            anchors.removeFirst(anchors.count - maxAnchors)
        }

        storage.append(data)
        if storage.count > maxBytes {
            let overflow = storage.count - maxBytes
            storage.removeFirst(overflow)
            // removeFirst only advances startIndex; existing element indices
            // stay put. Drop a cursor that fell behind, never rebase it.
            readCursor = max(readCursor, storage.startIndex)
        }

        // Keep one anchor at or before the retained window as a baseline.
        while anchors.count > 1, anchors[1].offset <= storage.startIndex {
            anchors.removeFirst()
        }
    }

    func read(maxBytes: Int? = nil) -> Data {
        lock.lock()
        defer { lock.unlock() }

        let lower = max(readCursor, storage.startIndex)
        let upper = storage.endIndex
        guard lower < upper else {
            readCursor = upper
            return Data()
        }
        let end: Int
        if let maxBytes, maxBytes > 0 {
            end = maxBytes >= upper - lower ? upper : lower + maxBytes
        } else {
            end = upper
        }
        let slice = storage[lower ..< end]
        readCursor = end
        return Data(slice)
    }

    func unreadText(from cursor: Int) -> String {
        lock.lock()
        defer { lock.unlock() }
        let lower = max(cursor, storage.startIndex)
        guard lower < storage.endIndex else { return "" }
        return String(decoding: storage[lower...], as: UTF8.self)
    }

    var bufferedByteCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return max(0, storage.endIndex - max(readCursor, storage.startIndex))
    }

    var totalStoredBytes: Int {
        lock.lock()
        defer { lock.unlock() }
        return storage.count
    }

    func snapshotFromReadCursor() -> String {
        lock.lock()
        defer { lock.unlock() }
        let lower = max(readCursor, storage.startIndex)
        guard lower < storage.endIndex else { return "" }
        return String(decoding: storage[lower...], as: UTF8.self)
    }

    /// Consumes up to `maxLines` complete lines (or `maxBytes`), leaving the
    /// rest buffered. If a line is longer than the byte budget the partial
    /// line is returned so prompts without newlines still make progress.
    func readLines(
        maxLines: Int?,
        maxBytes: Int?,
        includeHostTime: Bool = false
    ) -> (data: Data, truncated: Bool) {
        lock.lock()
        defer { lock.unlock() }

        let start = max(readCursor, storage.startIndex)
        let end = storage.endIndex
        guard start < end else {
            readCursor = end
            return (Data(), false)
        }

        let lineLimit = maxLines.map { max(1, $0) }
        let hardEnd: Int
        if let maxBytes, maxBytes > 0 {
            let budget = min(maxBytes, end - start)
            hardEnd = start + budget
        } else {
            hardEnd = end
        }

        var cursor = start
        var lines = 0
        var cut = hardEnd
        while cursor < hardEnd {
            if storage[cursor] == 0x0A {
                lines += 1
                if let lineLimit, lines >= lineLimit {
                    cut = cursor + 1
                    break
                }
            }
            cursor += 1
        }

        let data = render(from: start, to: cut, includeHostTime: includeHostTime)
        readCursor = cut
        return (data, cut < end)
    }

    /// Returns the newest `maxLines` lines without advancing the read cursor.
    /// Used for cheap "what just happened" peeks.
    func tailLines(
        maxLines: Int,
        maxBytes: Int?,
        includeHostTime: Bool = false
    ) -> (data: Data, truncated: Bool) {
        lock.lock()
        defer { lock.unlock() }

        let start = storage.startIndex
        let end = storage.endIndex
        guard start < end else { return (Data(), false) }

        var lineStarts = [start]
        for index in start ..< end where storage[index] == 0x0A && index + 1 < end {
            lineStarts.append(index + 1)
        }
        let take = max(1, maxLines)
        var first = lineStarts[max(0, lineStarts.count - take)]
        if let maxBytes, maxBytes > 0, end - first > maxBytes {
            first = end - maxBytes
        }
        let data = render(from: first, to: end, includeHostTime: includeHostTime)
        return (data, first > start)
    }

    /// Finds the first line matching `pattern`, returns that line plus
    /// `contextLines` on each side, and consumes through the block. Data after
    /// the block stays buffered for later reads. Returns `matched == false`
    /// without consuming anything when no line matches yet.
    func matchBlock(
        pattern: String,
        useRegex: Bool,
        contextLines: Int,
        maxBytes: Int,
        includeHostTime: Bool = false
    ) -> (matched: Bool, text: String, truncated: Bool) {
        lock.lock()
        defer { lock.unlock() }

        let start = max(readCursor, storage.startIndex)
        let end = storage.endIndex
        guard start < end else { return (false, "", false) }

        // Build line ranges; `consumeEnd` includes the trailing newline.
        var lines: [(start: Int, contentEnd: Int, consumeEnd: Int)] = []
        var lineStart = start
        for index in start ..< end where storage[index] == 0x0A {
            lines.append((lineStart, index, index + 1))
            lineStart = index + 1
        }
        if lineStart < end {
            lines.append((lineStart, end, end))
        }
        guard !lines.isEmpty else { return (false, "", false) }

        let regex: NSRegularExpression? = useRegex
            ? try? NSRegularExpression(pattern: pattern)
            : nil
        var matchedIndex: Int?
        for (index, line) in lines.enumerated() {
            let text = String(decoding: storage[line.start ..< line.contentEnd], as: UTF8.self)
            if let regex {
                let range = NSRange(text.startIndex..., in: text)
                if regex.firstMatch(in: text, range: range) != nil {
                    matchedIndex = index
                    break
                }
            } else if text.contains(pattern) {
                matchedIndex = index
                break
            }
        }
        guard let matchedIndex else { return (false, "", false) }

        let context = max(0, contextLines)
        let firstLine = max(0, matchedIndex - context)
        let lastLine = min(lines.count - 1, matchedIndex + context)
        let blockStart = lines[firstLine].start
        let blockEnd = lines[lastLine].consumeEnd

        let cappedEnd = min(blockEnd, blockStart + max(1, maxBytes))
        let data = render(from: blockStart, to: cappedEnd, includeHostTime: includeHostTime)
        readCursor = cappedEnd
        return (true, String(decoding: data, as: UTF8.self), cappedEnd < blockEnd)
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll(keepingCapacity: false)
        anchors.removeAll(keepingCapacity: false)
        readCursor = 0
    }

    // MARK: - Host timestamps

    /// Renders raw bytes, optionally inserting `[HOST HH:mm:ss.SSS]` at line
    /// starts. A continuation chunk that begins mid-line is not stamped.
    private func render(from start: Int, to end: Int, includeHostTime: Bool) -> Data {
        guard start < end else { return Data() }
        guard includeHostTime else { return Data(storage[start ..< end]) }

        let startsAtLineBoundary = start == storage.startIndex || storage[start - 1] == 0x0A
        var output = Data()
        output.reserveCapacity(end - start + 32)
        var atLineStart = startsAtLineBoundary

        for index in start ..< end {
            let byte = storage[index]
            if atLineStart, byte != 0x0A {
                output.append(hostPrefix(at: index))
                atLineStart = false
            }
            output.append(byte)
            if byte == 0x0A {
                atLineStart = true
            }
        }
        return output
    }

    private func hostPrefix(at index: Int) -> Data {
        Data("[HOST \(timestampFormatter.string(from: hostDate(at: index)))] ".utf8)
    }

    /// Last chunk anchor at or before `index`; chunk-level resolution.
    private func hostDate(at index: Int) -> Date {
        guard !anchors.isEmpty else { return Date() }
        var low = 0
        var high = anchors.count - 1
        var best: Date?
        while low <= high {
            let mid = (low + high) / 2
            if anchors[mid].offset <= index {
                best = anchors[mid].date
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return best ?? anchors[0].date
    }
}
