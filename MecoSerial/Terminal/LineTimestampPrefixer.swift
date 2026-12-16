import Foundation

/// Raw device bytes paired with the line-prefixed copy used for the screen.
struct PrefixedChunk {
    /// What the terminal renders: a coloured host-time stamp plus raw bytes.
    let display: Data
    /// What the session log stores: the same lines without ANSI escapes.
    let log: Data
}

/// Prefixes each received line with the Mac's wall-clock time so host time is
/// never confused with the device's own timestamps. Device bytes are passed
/// through untouched; only the prefix is added.
///
/// A line is prefixed when its first byte arrives; a line split across reads
/// keeps its original timestamp and is not prefixed again. Raw bytes sent to
/// the MCP bridge are not passed through this type.
struct LineTimestampPrefixer {
    private let formatter: DateFormatter
    private var atLineStart = true

    init(timeZone: TimeZone = .current) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm:ss.SSS"
        self.formatter = formatter
    }

    mutating func reset() {
        atLineStart = true
    }

    mutating func process(_ data: Data, at date: Date) -> PrefixedChunk {
        guard !data.isEmpty else { return PrefixedChunk(display: data, log: data) }

        let stamp = formatter.string(from: date)
        let plainPrefix = Data("[HOST \(stamp)] ".utf8)
        // Bright cyan metadata, then reset so the device's own colours and
        // escapes start from the terminal's defaults.
        let coloredPrefix = Data("\u{1B}[96m[HOST \(stamp)]\u{1B}[0m ".utf8)

        var display = Data()
        var log = Data()
        display.reserveCapacity(data.count + coloredPrefix.count * 4)
        log.reserveCapacity(data.count + plainPrefix.count * 4)

        for byte in data {
            if atLineStart, byte != 0x0A {
                display.append(coloredPrefix)
                log.append(plainPrefix)
                atLineStart = false
            }
            display.append(byte)
            log.append(byte)
            if byte == 0x0A {
                atLineStart = true
            }
        }
        return PrefixedChunk(display: display, log: log)
    }
}
