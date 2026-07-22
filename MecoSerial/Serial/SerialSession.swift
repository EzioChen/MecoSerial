import Darwin
import Foundation

private let IOSSIOSPEED = UInt(0x8004_5402)

enum SerialSessionError: LocalizedError {
    case openFailed(String)
    case configureFailed(String)
    case notOpen
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case let .openFailed(message):
            return "Failed to open serial port: \(message)"
        case let .configureFailed(message):
            return "Failed to configure serial port: \(message)"
        case .notOpen:
            return "Serial port is not open"
        case let .writeFailed(message):
            return "Failed to write to serial port: \(message)"
        }
    }
}

final class SerialSession: @unchecked Sendable {
    typealias ReceiveHandler = @Sendable (Data) -> Void
    typealias StateHandler = @Sendable (Bool, String?) -> Void

    let path: String

    private let queue = DispatchQueue(label: "com.meco.MecoSerial.serial-session", qos: .userInitiated)
    private var fileDescriptor: Int32 = -1
    private var readSource: DispatchSourceRead?
    private var settings: DeviceSettings
    private var receiveHandler: ReceiveHandler?
    private var stateHandler: StateHandler?
    private var isOpen = false

    init(path: String, settings: DeviceSettings = .default) {
        self.path = path
        self.settings = settings
    }

    convenience init(path: String, baudRate: Int) {
        var settings = DeviceSettings.default
        settings.baudRate = BaudRate.clamp(baudRate)
        self.init(path: path, settings: settings)
    }

    func setHandlers(
        receive: @escaping ReceiveHandler,
        state: StateHandler? = nil
    ) {
        queue.async {
            self.receiveHandler = receive
            self.stateHandler = state
        }
    }

    func open() {
        queue.async {
            self.openLocked()
        }
    }

    func close() {
        queue.async {
            self.closeLocked(report: true)
        }
    }

    func setBaudRate(_ rate: Int) {
        applySettings(DeviceSettings(
            baudRate: rate,
            dataBits: currentSettings.dataBits,
            parity: currentSettings.parity,
            stopBits: currentSettings.stopBits,
            flowControl: currentSettings.flowControl
        ))
    }

    func applySettings(_ settings: DeviceSettings) {
        var normalized = settings
        normalized.baudRate = BaudRate.clamp(normalized.baudRate)
        queue.async {
            self.settings = normalized
            guard self.isOpen else { return }
            do {
                try self.applyLineSettingsLocked()
            } catch {
                self.reportState(isConnected: self.isOpen, error: error.localizedDescription)
            }
        }
    }

    func write(_ data: Data) {
        guard !data.isEmpty else { return }
        queue.async {
            guard self.isOpen, self.fileDescriptor >= 0 else { return }
            data.withUnsafeBytes { buffer in
                guard let baseAddress = buffer.baseAddress else { return }
                var offset = 0
                while offset < buffer.count {
                    let written = Darwin.write(
                        self.fileDescriptor,
                        baseAddress.advanced(by: offset),
                        buffer.count - offset
                    )
                    if written < 0 {
                        self.reportState(isConnected: false, error: String(cString: strerror(errno)))
                        self.closeLocked(report: false)
                        return
                    }
                    offset += written
                }
            }
        }
    }

    var currentBaudRate: Int {
        queue.sync { settings.baudRate }
    }

    var currentSettings: DeviceSettings {
        queue.sync { settings }
    }

    var connected: Bool {
        queue.sync { isOpen }
    }

    private func openLocked() {
        closeLocked(report: false)

        let fd = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else {
            reportState(isConnected: false, error: String(cString: strerror(errno)))
            return
        }

        fileDescriptor = fd

        do {
            try applyLineSettingsLocked()
        } catch {
            closeLocked(report: false)
            reportState(isConnected: false, error: error.localizedDescription)
            return
        }

        // Drop any stale bytes from a previous session before we start reading.
        _ = tcflush(fd, TCIOFLUSH)

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.readAvailableBytes()
        }
        // Close the fd in closeLocked only. Closing again from the cancel
        // handler races with reopen on this serial queue and can close the
        // newly opened descriptor when the fd number is reused.
        source.setCancelHandler {}
        source.resume()
        readSource = source
        isOpen = true
        reportState(isConnected: true, error: nil)
    }

    private func closeLocked(report: Bool) {
        let source = readSource
        readSource = nil

        let fd = fileDescriptor
        fileDescriptor = -1
        let wasOpen = isOpen
        isOpen = false

        source?.cancel()

        if fd >= 0 {
            Darwin.close(fd)
        }

        if report, wasOpen {
            reportState(isConnected: false, error: nil)
        }
    }

    private func readAvailableBytes() {
        guard fileDescriptor >= 0 else { return }

        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = Darwin.read(fileDescriptor, &buffer, buffer.count)
            if count > 0 {
                let data = Data(buffer.prefix(count))
                receiveHandler?(data)
            } else if count == 0 {
                break
            } else {
                if errno == EAGAIN || errno == EINTR {
                    break
                }
                reportState(isConnected: false, error: String(cString: strerror(errno)))
                closeLocked(report: false)
                break
            }
        }
    }

    private func applyLineSettingsLocked() throws {
        guard fileDescriptor >= 0 else {
            throw SerialSessionError.notOpen
        }

        var attributes = termios()
        guard tcgetattr(fileDescriptor, &attributes) == 0 else {
            throw SerialSessionError.configureFailed(String(cString: strerror(errno)))
        }

        cfmakeraw(&attributes)
        attributes.c_cflag |= UInt(CLOCAL | CREAD)

        attributes.c_cflag &= ~UInt(CSIZE)
        switch settings.dataBits {
        case .five: attributes.c_cflag |= UInt(CS5)
        case .six: attributes.c_cflag |= UInt(CS6)
        case .seven: attributes.c_cflag |= UInt(CS7)
        case .eight: attributes.c_cflag |= UInt(CS8)
        }

        switch settings.parity {
        case .none:
            attributes.c_cflag &= ~UInt(PARENB)
            attributes.c_cflag &= ~UInt(PARODD)
        case .even:
            attributes.c_cflag |= UInt(PARENB)
            attributes.c_cflag &= ~UInt(PARODD)
        case .odd:
            attributes.c_cflag |= UInt(PARENB)
            attributes.c_cflag |= UInt(PARODD)
        }

        switch settings.stopBits {
        case .one:
            attributes.c_cflag &= ~UInt(CSTOPB)
        case .two:
            attributes.c_cflag |= UInt(CSTOPB)
        }

        attributes.c_cflag &= ~UInt(CRTSCTS)
        attributes.c_iflag &= ~UInt(IXON | IXOFF | IXANY)
        switch settings.flowControl {
        case .none:
            break
        case .hardware:
            attributes.c_cflag |= UInt(CRTSCTS)
        case .software:
            attributes.c_iflag |= UInt(IXON | IXOFF)
        }

        attributes.c_cc.16 = 0
        attributes.c_cc.17 = 1

        guard cfsetspeed(&attributes, speed_t(B9600)) == 0 else {
            throw SerialSessionError.configureFailed(String(cString: strerror(errno)))
        }

        guard tcsetattr(fileDescriptor, TCSANOW, &attributes) == 0 else {
            throw SerialSessionError.configureFailed(String(cString: strerror(errno)))
        }

        var speed = speed_t(settings.baudRate)
        guard ioctl(fileDescriptor, IOSSIOSPEED, &speed) == 0 else {
            throw SerialSessionError.configureFailed(
                "Could not set baud rate \(settings.baudRate). The adapter driver may not support this rate."
            )
        }
    }

    private func reportState(isConnected: Bool, error: String?) {
        stateHandler?(isConnected, error)
    }
}
