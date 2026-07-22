import Darwin
import Foundation
import MecoSerialBridgeProtocol

enum BridgeClientError: LocalizedError {
    case appNotRunning
    case io(String)
    case decode(String)

    var errorDescription: String? {
        switch self {
        case .appNotRunning:
            return "MecoSerial is not running. Launch MecoSerial.app, then retry."
        case let .io(message):
            return message
        case let .decode(message):
            return message
        }
    }
}

struct BridgeClient: Sendable {
    private let socketURL: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(socketURL: URL = BridgePaths.defaultSocketURL) {
        self.socketURL = socketURL
    }

    func call(_ method: BridgeMethod, params: BridgeParams? = nil) async throws -> BridgeResult {
        let requestID = UUID().uuidString
        let request = BridgeRequest(id: requestID, method: method, params: params)
        let response = try await send(request)

        if let error = response.error {
            throw BridgeClientError.io("\(error.message) (code \(error.code))")
        }
        guard let result = response.result else {
            throw BridgeClientError.decode("Bridge response missing result.")
        }
        return result
    }

    private func send(_ request: BridgeRequest) async throws -> BridgeResponse {
        guard FileManager.default.fileExists(atPath: socketURL.path) else {
            throw BridgeClientError.appNotRunning
        }

        let requestData = try encoder.encode(request)
        var requestLine = requestData
        requestLine.append(0x0A)

        let socketFD = socket(AF_UNIX, SOCK_STREAM, 0)
        guard socketFD >= 0 else {
            throw BridgeClientError.io("Failed to create Unix socket.")
        }
        defer { close(socketFD) }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        socketURL.path.withCString { cString in
            _ = withUnsafeMutablePointer(to: &address.sun_path.0) { destination in
                strncpy(destination, cString, 104)
            }
        }

        let connectResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                connect(socketFD, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connectResult == 0 else {
            throw BridgeClientError.appNotRunning
        }

        try writeAll(requestLine, to: socketFD)

        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(socketFD, &chunk, chunk.count)
            if count <= 0 { break }
            buffer.append(contentsOf: chunk.prefix(count))
            if buffer.contains(0x0A) { break }
        }

        guard let newlineIndex = buffer.firstIndex(of: 0x0A) else {
            throw BridgeClientError.decode("Bridge response was incomplete.")
        }

        let line = buffer[..<newlineIndex]
        do {
            return try decoder.decode(BridgeResponse.self, from: Data(line))
        } catch {
            throw BridgeClientError.decode("Failed to decode bridge response: \(error.localizedDescription)")
        }
    }

    private func writeAll(_ data: Data, to fd: Int32) throws {
        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            var offset = 0
            while offset < rawBuffer.count {
                let written = write(fd, base + offset, rawBuffer.count - offset)
                if written <= 0 {
                    throw BridgeClientError.io("Failed to write bridge request.")
                }
                offset += written
            }
        }
    }
}
