import AppKit
import Foundation
import GhosttyTerminal
import MecoSerialBridgeProtocol

@MainActor
final class ConnectionController: ObservableObject {
    @Published private(set) var isConnected = false
    /// Started by the user; stays true while the device is away so the
    /// session reconnects when it returns.
    @Published private(set) var isStarted = false
    @Published private(set) var connectionError: String?
    @Published var baudRate: Int
    @Published private(set) var isLogging = false
    @Published private(set) var lastLogFilePath: String?

    let port: SerialPort
    let terminalState: TerminalViewState
    let terminalSession: InMemoryTerminalSession

    private let serialSession: SerialSession
    private let settingsStore = DeviceSettingsStore.shared
    private let logger = SessionLogger()
    private let mcpRXBuffer = MCPRXBuffer()
    private var lineTimestampPrefixer = LineTimestampPrefixer()

    var mcpBufferedByteCount: Int {
        mcpRXBuffer.bufferedByteCount
    }

    init(port: SerialPort, settings: DeviceSettings = .default) {
        let initialSettings = DeviceSettings(
            baudRate: settings.baudRate,
            dataBits: settings.dataBits,
            parity: settings.parity,
            stopBits: settings.stopBits,
            flowControl: settings.flowControl
        )
        self.port = port
        self.baudRate = initialSettings.baudRate
        serialSession = SerialSession(path: port.path, settings: initialSettings)

        // receive() buffers output until Ghostty attaches a surface.
        terminalSession = InMemoryTerminalSession(
            write: { [serialSession] data in
                serialSession.write(data)
            },
            resize: { _ in }
        )

        // Opaque bg: transparent Ghostty leaves stale glyphs on partial redraws.
        terminalState = TerminalViewState(
            controller: TerminalController()
        )
        terminalState.configuration = TerminalSurfaceOptions(
            backend: .inMemory(terminalSession)
        )
        terminalState.makePlatformView = { [weak self] in
            let view = SerialAppTerminalView(frame: .zero)
            view.onClearTerminal = { self?.resetTerminal() }
            return view
        }

        serialSession.setHandlers(
            receive: { [weak self] data in
                Task { @MainActor in
                    self?.handleReceive(data)
                }
            },
            state: { [weak self] state in
                // main.async keeps state changes in the order they happened.
                DispatchQueue.main.async {
                    self?.apply(state)
                }
            }
        )
    }

    func start() {
        let latest = settingsStore.settings(for: port.id)
        baudRate = latest.baudRate
        serialSession.applySettings(latest)
        guard !isStarted else { return }
        isStarted = true
        connectionError = nil
        lineTimestampPrefixer.reset()
        serialSession.open()
    }

    func stop() {
        isStarted = false
        serialSession.close()
    }

    var isWaitingForDevice: Bool {
        isStarted && !isConnected
    }

    private func apply(_ state: SerialSessionState) {
        switch state {
        case .connected:
            isConnected = true
            connectionError = nil
        case let .waiting(error):
            isConnected = false
            connectionError = error
        case let .closed(error):
            isConnected = false
            connectionError = error
            // stop() already cleared isStarted; a late .closed(nil) from it
            // must not cancel a start() that followed. Only a failure that
            // made the session give up stops it here.
            if error != nil {
                isStarted = false
            }
        }
    }

    /// Clears the local screen and scrollback; nothing is sent to the device.
    func resetTerminal() {
        lineTimestampPrefixer.reset()
        if !terminalState.performBindingAction("clear_screen") {
            terminalSession.receive("\u{1b}[H\u{1b}[2J\u{1b}[3J")
        }
    }

    func applyBaudRate(_ rate: Int) {
        let clamped = BaudRate.clamp(rate)
        baudRate = clamped
        settingsStore.setBaudRate(clamped, for: port.id)
        serialSession.setBaudRate(clamped)
    }

    func applyDeviceSettings(_ settings: DeviceSettings) {
        var normalized = settings
        normalized.baudRate = BaudRate.clamp(normalized.baudRate)
        baudRate = normalized.baudRate
        settingsStore.update(normalized, for: port.id)
        serialSession.applySettings(normalized)
    }

    func mcpWrite(text: String, lineEnding: LineEnding = .none) {
        var payload = text
        switch lineEnding {
        case .none:
            break
        case .lf:
            payload += "\n"
        case .crlf:
            payload += "\r\n"
        }
        serialSession.write(Data(payload.utf8))
    }

    func mcpWriteHex(_ hex: String) throws {
        let cleaned = hex
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "0x", with: "")
            .replacingOccurrences(of: "0X", with: "")
        guard !cleaned.isEmpty, cleaned.count.isMultiple(of: 2) else {
            throw BridgeHandlerError.invalidParams("Hex payload must contain full byte pairs.")
        }

        var bytes = Data()
        bytes.reserveCapacity(cleaned.count / 2)
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index ..< next], radix: 16) else {
                throw BridgeHandlerError.invalidParams("Invalid hex byte near '\(cleaned[index ..< next])'.")
            }
            bytes.append(byte)
            index = next
        }
        serialSession.write(bytes)
    }

    func mcpRead(
        maxBytes: Int? = nil,
        maxLines: Int? = nil,
        includeHostTime: Bool = false
    ) -> (data: Data, truncated: Bool) {
        mcpRXBuffer.readLines(
            maxLines: maxLines,
            maxBytes: maxBytes,
            includeHostTime: includeHostTime
        )
    }

    func mcpTail(
        maxLines: Int,
        maxBytes: Int? = nil,
        includeHostTime: Bool = true
    ) -> (data: Data, truncated: Bool) {
        mcpRXBuffer.tailLines(
            maxLines: maxLines,
            maxBytes: maxBytes,
            includeHostTime: includeHostTime
        )
    }

    func mcpWaitFor(
        pattern: String,
        useRegex: Bool,
        timeoutMs: Int,
        contextLines: Int = 0,
        includeHostTime: Bool = true
    ) async throws -> (matched: Bool, text: String, truncated: Bool) {
        guard !pattern.isEmpty else {
            throw BridgeHandlerError.invalidParams("pattern must not be empty.")
        }

        let timeout = max(1, timeoutMs)
        let deadline = ContinuousClock.now + .milliseconds(timeout)

        while ContinuousClock.now < deadline {
            let outcome = mcpRXBuffer.matchBlock(
                pattern: pattern,
                useRegex: useRegex,
                contextLines: contextLines,
                maxBytes: 16 * 1024,
                includeHostTime: includeHostTime
            )
            if outcome.matched {
                return (true, outcome.text, outcome.truncated)
            }
            try await Task.sleep(for: .milliseconds(25))
        }

        // On timeout, hand back a small tail for diagnosis without consuming
        // the buffer, so a later wait/read still sees the data.
        let tail = mcpRXBuffer.tailLines(
            maxLines: 20,
            maxBytes: 4 * 1024,
            includeHostTime: includeHostTime
        )
        return (false, String(decoding: tail.data, as: UTF8.self), tail.truncated)
    }

    func toggleLogging() {
        if isLogging {
            stopLoggingAndSave()
            return
        }

        logger.start()
        isLogging = true
        connectionError = nil
    }

    func shutdown() {
        isStarted = false
        serialSession.close()
        if isLogging {
            stopLoggingAndSave()
        } else {
            logger.discard()
        }
        mcpRXBuffer.clear()
    }

    private func stopLoggingAndSave() {
        guard let export = logger.stopAndExport() else {
            isLogging = false
            return
        }
        isLogging = false

        let panel = NSSavePanel()
        panel.title = "Save Session Log"
        panel.nameFieldStringValue = defaultLogFileName()
        panel.allowedContentTypes = [.plainText, .data]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false

        guard panel.runModal() == .OK, let url = panel.url else { return }

        let logURL = normalizedLogURL(from: url)
        do {
            try export.write(to: logURL, options: .atomic)
            lastLogFilePath = logURL.path
        } catch {
            connectionError = error.localizedDescription
        }
    }

    private func handleReceive(_ data: Data) {
        let now = Date()
        let displayData: Data
        let logData: Data
        if AppSettingsStore.shared.timestampLinesEnabled {
            let chunk = lineTimestampPrefixer.process(data, at: now)
            displayData = chunk.display
            logData = chunk.log
        } else {
            lineTimestampPrefixer.reset()
            displayData = data
            logData = data
        }
        logger.logRX(logData)
        mcpRXBuffer.append(data, at: now)
        terminalSession.receive(displayData)
    }

    private func defaultLogFileName() -> String {
        let deviceName = port.displayName
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        return "\(deviceName)-\(stamp).log"
    }

    private func normalizedLogURL(from url: URL) -> URL {
        if url.pathExtension.lowercased() == "log" {
            return url
        }
        return url.appendingPathExtension("log")
    }
}
