import Darwin
import Foundation
import MecoSerialBridgeProtocol

final class MCPBridgeServer: @unchecked Sendable {
    static let shared = MCPBridgeServer()

    private let queue = DispatchQueue(label: "com.meco.MecoSerial.mcp-bridge", qos: .userInitiated)
    private var listenFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private init() {}

    func start() {
        queue.async {
            self.startLocked()
        }
    }

    func stop() {
        queue.async {
            self.stopLocked()
        }
    }

    private func startLocked() {
        stopLocked()

        let socketURL = BridgePaths.defaultSocketURL
        let directory = socketURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        if FileManager.default.fileExists(atPath: socketURL.path) {
            unlink(socketURL.path)
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        socketURL.path.withCString { cString in
            _ = withUnsafeMutablePointer(to: &address.sun_path.0) { destination in
                strncpy(destination, cString, 104)
            }
        }

        let addressLength = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                bind(fd, sockaddrPointer, addressLength)
            }
        }
        guard bindResult == 0 else {
            close(fd)
            return
        }

        guard listen(fd, 8) == 0 else {
            close(fd)
            return
        }

        listenFD = fd
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.acceptConnections()
        }
        source.setCancelHandler { [fd] in
            close(fd)
        }
        source.resume()
        acceptSource = source
    }

    private func stopLocked() {
        acceptSource?.cancel()
        acceptSource = nil
        if listenFD >= 0 {
            close(listenFD)
            listenFD = -1
        }
        unlink(BridgePaths.defaultSocketURL.path)
    }

    private func acceptConnections() {
        guard listenFD >= 0 else { return }

        while true {
            let clientFD = accept(listenFD, nil, nil)
            guard clientFD >= 0 else { break }
            handleClient(fd: clientFD)
        }
    }

    private func handleClient(fd: Int32) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else {
                close(fd)
                return
            }
            defer { close(fd) }

            var buffer = Data()
            var chunk = [UInt8](repeating: 0, count: 4096)

            while true {
                let count = read(fd, &chunk, chunk.count)
                if count <= 0 { break }

                buffer.append(contentsOf: chunk.prefix(count))
                while let newlineIndex = buffer.firstIndex(of: 0x0A) {
                    let lineData = buffer[..<newlineIndex]
                    buffer.removeSubrange(...newlineIndex)
                    if let responseData = self.processLine(Data(lineData)) {
                        self.writeAll(responseData + Data([0x0A]), to: fd)
                    }
                }
            }
        }
    }

    private func processLine(_ lineData: Data) -> Data? {
        guard !lineData.isEmpty else { return nil }

        let request: BridgeRequest
        do {
            request = try decoder.decode(BridgeRequest.self, from: lineData)
        } catch {
            let fallback = BridgeResponse.failure(
                id: "unknown",
                code: 400,
                message: "Invalid bridge request: \(error.localizedDescription)"
            )
            return try? encoder.encode(fallback)
        }

        var bridgeResponse = BridgeResponse.failure(id: request.id, code: 500, message: "Bridge handler failed.")
        let semaphore = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            Task { @MainActor in
                bridgeResponse = await MCPBridgeHandler.handle(request)
                semaphore.signal()
            }
        }
        semaphore.wait()

        return try? encoder.encode(bridgeResponse)
    }

    private func writeAll(_ data: Data, to fd: Int32) {
        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            var offset = 0
            while offset < rawBuffer.count {
                let written = write(fd, base + offset, rawBuffer.count - offset)
                if written <= 0 { break }
                offset += written
            }
        }
    }
}
