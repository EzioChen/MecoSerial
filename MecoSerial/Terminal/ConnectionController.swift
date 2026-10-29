import AppKit
import Foundation
import GhosttyTerminal
import MecoSerialBridgeProtocol

@MainActor
final class ConnectionController: ObservableObject {
    @Published private(set) var isConnected = false
    @Published private(set) var connectionError: String?
    @Published var baudRate: Int
    @Published private(set) var isLogging = false
    @Published private(set) var lastLogFilePath: String?
    @Published private(set) var isTerminalReady = false

    let port: SerialPort
    let terminalState: TerminalViewState
    let terminalSession: InMemoryTerminalSession

    private let serialSession: SerialSession
    private let settingsStore = DeviceSettingsStore.shared
    private let logger = SessionLogger()
    private let terminalReadySignal = TerminalReadySignal()
    private var pendingRX = Data()
    private var shouldBeConnected = false
    private var readinessPollTask: Task<Void, Never>?
    private let maxPendingRXBytes = 256 * 1024
    private let mcpRXBuffer = MCPRXBuffer()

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

        let readySignal = terminalReadySignal
        terminalSession = InMemoryTerminalSession(
            write: { [serialSession] data in
                serialSession.write(data)
            },
            resize: { _ in
                readySignal.fire()
            }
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
            state: { [weak self] connected, error in
                Task { @MainActor in
                    self?.isConnected = connected
                    self?.connectionError = error
                }
            }
        )

        terminalReadySignal.handler = { [weak self] in
            Task { @MainActor in
                self?.markTerminalReady()
            }
        }
    }

    /// Prepares the terminal surface without opening the serial port.
    func prepare() {
        startReadinessPolling()
    }

    func start() {
        let latest = settingsStore.settings(for: port.id)
        baudRate = latest.baudRate
        serialSession.applySettings(latest)
        shouldBeConnected = true
        connectionError = nil
        startReadinessPolling()
        openIfDesired()
    }

    func stop() {
        shouldBeConnected = false
        serialSession.close()
        pendingRX.removeAll(keepingCapacity: false)
    }

    /// Clears the local screen and scrollback; nothing is sent to the device.
    func resetTerminal() {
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

    func mcpRead(maxBytes: Int? = nil) -> Data {
        mcpRXBuffer.read(maxBytes: maxBytes)
    }

    func mcpWaitFor(pattern: String, useRegex: Bool, timeoutMs: Int) async throws -> (matched: Bool, text: String) {
        guard !pattern.isEmpty else {
            throw BridgeHandlerError.invalidParams("pattern must not be empty.")
        }

        let timeout = max(1, timeoutMs)
        let deadline = ContinuousClock.now + .milliseconds(timeout)

        while ContinuousClock.now < deadline {
            let snapshot = mcpRXBuffer.snapshotFromReadCursor()
            if matches(snapshot, pattern: pattern, useRegex: useRegex) {
                let data = mcpRXBuffer.read(maxBytes: nil)
                let text = String(decoding: data, as: UTF8.self)
                return (true, text)
            }
            try await Task.sleep(for: .milliseconds(25))
        }

        let trailing = mcpRXBuffer.snapshotFromReadCursor()
        return (false, trailing)
    }

    private func matches(_ text: String, pattern: String, useRegex: Bool) -> Bool {
        if useRegex {
            return (try? NSRegularExpression(pattern: pattern))
                .map { $0.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil } ?? false
        }
        return text.contains(pattern)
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
        shouldBeConnected = false
        readinessPollTask?.cancel()
        readinessPollTask = nil
        serialSession.close()
        if isLogging {
            stopLoggingAndSave()
        } else {
            logger.discard()
        }
        pendingRX.removeAll(keepingCapacity: false)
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

    private func openIfDesired() {
        guard shouldBeConnected, !isConnected else { return }
        serialSession.open()
    }

    private func startReadinessPolling() {
        guard readinessPollTask == nil, !isTerminalReady else { return }
        readinessPollTask = Task { @MainActor [weak self] in
            // Ghostty attaches its surface asynchronously; poll until readable.
            for _ in 0 ..< 100 {
                guard let self, !Task.isCancelled else { return }
                if self.isTerminalReady { return }
                if self.terminalSession.readViewportText() != nil {
                    self.markTerminalReady()
                    return
                }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }
    }

    private func markTerminalReady() {
        guard !isTerminalReady else { return }
        isTerminalReady = true
        readinessPollTask?.cancel()
        readinessPollTask = nil
        flushPendingRX()
    }

    private func handleReceive(_ data: Data) {
        logger.logRX(data)
        mcpRXBuffer.append(data)

        guard isTerminalReady else {
            pendingRX.append(data)
            if pendingRX.count > maxPendingRXBytes {
                pendingRX = Data(pendingRX.suffix(maxPendingRXBytes))
            }
            return
        }

        terminalSession.receive(data)
    }

    private func flushPendingRX() {
        guard !pendingRX.isEmpty else { return }
        terminalSession.receive(pendingRX)
        pendingRX.removeAll(keepingCapacity: false)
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

/// Bridges Ghostty resize callbacks into ConnectionController without capturing
/// `self` during initialization.
private final class TerminalReadySignal: @unchecked Sendable {
    var handler: (() -> Void)?

    func fire() {
        handler?()
    }
}
