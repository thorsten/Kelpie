import Foundation

/// A blocking Unix domain socket. Used from background queues only.
final class UnixSocket: @unchecked Sendable {
    private let fd: Int32
    private let lock = NSLock()
    private var isClosed = false

    init(path: String) throws {
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw UsbmuxError.socket(String(cString: strerror(errno))) }
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard pathBytes.count < capacity else {
            Darwin.close(fd)
            throw UsbmuxError.socket("socket path too long")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: pathBytes)
        }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            let reason = String(cString: strerror(errno))
            Darwin.close(fd)
            throw UsbmuxError.socket("cannot connect to \(path): \(reason)")
        }
    }

    /// Takes over a connected descriptor (the accepting side, in tests).
    init(descriptor: Int32) {
        fd = descriptor
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
    }

    deinit {
        close()
    }

    /// Seconds a read may block; 0 means forever.
    func setReadTimeout(_ seconds: Int) {
        var timeout = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    }

    func write(_ data: Data) throws {
        try data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            var offset = 0
            while offset < buffer.count {
                let written = Darwin.write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw UsbmuxError.socket("write failed: \(String(cString: strerror(errno)))")
                }
                offset += written
            }
        }
    }

    /// Up to `max` bytes; nil when the other side closed.
    func readSome(max: Int = 64 * 1024) throws -> Data? {
        var buffer = [UInt8](repeating: 0, count: max)
        while true {
            let count = Darwin.read(fd, &buffer, max)
            if count < 0 {
                if errno == EINTR { continue }
                throw UsbmuxError.socket("read failed: \(String(cString: strerror(errno)))")
            }
            return count == 0 ? nil : Data(buffer[0..<count])
        }
    }

    func readExactly(_ count: Int) throws -> Data {
        var data = Data()
        while data.count < count {
            guard let chunk = try readSome(max: count - data.count) else {
                throw UsbmuxError.socket("usbmuxd closed the connection")
            }
            data.append(chunk)
        }
        return data
    }

    /// Wakes a blocked read; the descriptor itself is released by `close()`.
    func shutdown() {
        lock.withLock {
            if !isClosed { _ = Darwin.shutdown(fd, SHUT_RDWR) }
        }
    }

    func close() {
        lock.withLock {
            guard !isClosed else { return }
            isClosed = true
            Darwin.close(fd)
        }
    }

    // usbmux conversation helpers.

    func send(_ payload: [String: Any], tag: UInt32) throws {
        try write(UsbmuxProtocol.encode(payload, tag: tag))
    }

    func receive() throws -> (header: UsbmuxProtocol.Header, reply: UsbmuxReply) {
        let header = try UsbmuxProtocol.decodeHeader(try readExactly(UsbmuxProtocol.headerLength))
        return (header, try UsbmuxProtocol.decodeBody(try readExactly(header.bodyLength)))
    }
}
