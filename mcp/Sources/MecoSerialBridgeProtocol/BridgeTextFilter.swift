import Foundation

/// Text-only helpers for MCP consumers. They never touch the bytes the app
/// buffers or renders; callers opt in per request.
public enum BridgeTextFilter {
    /// Removes ANSI escape sequences and non-printing C0 controls while
    /// keeping line structure. Device colours and cursor movements are noise
    /// to an agent reading a transcript.
    public static func stripANSI(_ text: String) -> String {
        guard text.unicodeScalars.contains("\u{1B}") || text.unicodeScalars.contains(where: isUnprintable) else {
            return text
        }

        let scalars = text.unicodeScalars
        var output = String.UnicodeScalarView()
        output.reserveCapacity(scalars.count)
        var index = scalars.startIndex

        while index < scalars.endIndex {
            let scalar = scalars[index]
            guard scalar == "\u{1B}" else {
                if !isUnprintable(scalar) {
                    output.append(scalar)
                }
                index = scalars.index(after: index)
                continue
            }

            index = scalars.index(after: index)
            guard index < scalars.endIndex else { break }
            let kind = scalars[index]

            if kind == "[" {
                // CSI: parameter/intermediate bytes end with 0x40...0x7E.
                index = scalars.index(after: index)
                while index < scalars.endIndex {
                    let value = scalars[index].value
                    index = scalars.index(after: index)
                    if value >= 0x40, value <= 0x7E { break }
                }
            } else if kind == "]" {
                // OSC: ends at BEL or ST (ESC \).
                index = scalars.index(after: index)
                while index < scalars.endIndex {
                    let value = scalars[index].value
                    if value == 0x07 {
                        index = scalars.index(after: index)
                        break
                    }
                    if value == 0x1B {
                        let next = scalars.index(after: index)
                        if next < scalars.endIndex, scalars[next] == "\\" {
                            index = scalars.index(after: next)
                            break
                        }
                    }
                    index = scalars.index(after: index)
                }
            } else {
                // Two-byte escape (e.g. ESC 7 / ESC 8).
                index = scalars.index(after: index)
            }
        }
        return String(output)
    }

    /// Collapses runs of identical consecutive lines into `line  [xN]` to
    /// keep repetitive boot logs from flooding the caller's context. Empty
    /// lines are left untouched.
    public static func collapseRepeatedLines(_ text: String) -> String {
        guard !text.isEmpty else { return text }

        let lines = text.components(separatedBy: "\n")
        var output: [String] = []
        output.reserveCapacity(lines.count)
        var previous: String?
        var repeats = 1

        func flush() {
            guard let previous else { return }
            output.append(repeats > 1 ? "\(previous)  [x\(repeats)]" : previous)
        }

        for line in lines {
            if line == previous, !line.isEmpty {
                repeats += 1
            } else {
                flush()
                previous = line
                repeats = 1
            }
        }
        flush()
        return output.joined(separator: "\n")
    }

    public static func apply(_ text: String, stripANSI: Bool, collapseRepeats: Bool) -> String {
        var result = text
        if stripANSI {
            result = Self.stripANSI(result)
        }
        if collapseRepeats {
            result = Self.collapseRepeatedLines(result)
        }
        return result
    }

    private static func isUnprintable(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
        case "\n", "\r", "\t":
            return false
        default:
            return (scalar.value < 0x20 && scalar.value != 0x0A && scalar.value != 0x0D && scalar.value != 0x09)
                || scalar.value == 0x7F
        }
    }
}
