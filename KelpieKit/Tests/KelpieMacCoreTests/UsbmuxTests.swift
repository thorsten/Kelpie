import Foundation
import KelpieKit
import Testing
@testable import KelpieMacCore

/// A stand-in for the usbmuxd service on a socket in the temp folder. It speaks the
/// same framing and plays the iPad behind `Connect`: it greets and echoes.
final class FakeUsbmuxd: @unchecked Sendable {
    let path: String
    private let listenFD: Int32
    private let lock = NSLock()
    private var listeners: [UnixSocket] = []
    private var _connects: [[String: Int]] = []
    private var _requests: [[String: String]] = []
    /// Result for `Connect` per device; devices not listed answer 2 (bad device).
    var connectResults: [Int: Int] = [:]
    var initialDevices: [(id: Int, type: String)] = []

    var connects: [[String: Int]] { lock.withLock { _connects } }
    var requests: [[String: String]] { lock.withLock { _requests } }

    init() throws {
        path = NSTemporaryDirectory() + "kmux-\(UUID().uuidString.prefix(8)).sock"
        listenFD = socket(AF_UNIX, SOCK_STREAM, 0)
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listenFD, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, listen(listenFD, 8) == 0 else { throw UsbmuxError.socket("fake usbmuxd cannot listen") }
    }

    func start() {
        Thread.detachNewThread { [self] in
            while true {
                let fd = accept(listenFD, nil, nil)
                guard fd >= 0 else { return }
                let client = UnixSocket(descriptor: fd)
                Thread.detachNewThread { self.serve(client) }
            }
        }
    }

    func stop() {
        Darwin.shutdown(listenFD, SHUT_RDWR)
        Darwin.close(listenFD)
        lock.withLock { listeners }.forEach { $0.shutdown() }
        unlink(path)
    }

    private func attached(_ id: Int, _ type: String) -> [String: Any] {
        ["MessageType": "Attached", "DeviceID": id,
         "Properties": ["DeviceID": id, "SerialNumber": "serial-\(id)", "ConnectionType": type, "ProductID": 4776]]
    }

    func attach(_ id: Int, type: String = "USB") {
        for listener in lock.withLock({ listeners }) { try? listener.send(attached(id, type), tag: 0) }
    }

    func detach(_ id: Int) {
        for listener in lock.withLock({ listeners }) {
            try? listener.send(["MessageType": "Detached", "DeviceID": id], tag: 0)
        }
    }

    private func serve(_ client: UnixSocket) {
        do {
            let header = try UsbmuxProtocol.decodeHeader(try client.readExactly(16))
            let body = try client.readExactly(header.bodyLength)
            let plist = try PropertyListSerialization.propertyList(from: body, format: nil) as? [String: Any] ?? [:]
            lock.withLock {
                _requests.append([
                    "MessageType": plist["MessageType"] as? String ?? "",
                    "ProgName": plist["ProgName"] as? String ?? "",
                    "ClientVersionString": plist["ClientVersionString"] as? String ?? "",
                    "kLibUSBMuxVersion": String(plist["kLibUSBMuxVersion"] as? Int ?? -1),
                ])
            }
            switch plist["MessageType"] as? String {
            case "Listen":
                try client.send(["MessageType": "Result", "Number": 0], tag: header.tag)
                lock.withLock { listeners.append(client) }
                for device in initialDevices { try client.send(attached(device.id, device.type), tag: 0) }
                while try client.readSome() != nil {}
            case "Connect":
                let device = plist["DeviceID"] as? Int ?? -1
                lock.withLock { _connects.append(["DeviceID": device, "PortNumber": plist["PortNumber"] as? Int ?? -1]) }
                let number = connectResults[device] ?? 2
                try client.send(["MessageType": "Result", "Number": number], tag: header.tag)
                guard number == 0 else { return }
                // From here on the socket is the raw stream to "the iPad".
                try client.write(Data("pad-ready\n".utf8))
                while let chunk = try client.readSome() { try client.write(chunk) }
            default:
                try client.send(["MessageType": "Result", "Number": 1], tag: header.tag)
            }
        } catch {
            return
        }
    }
}

func waitUntil(_ what: String, within seconds: Double = 3, _ condition: () -> Bool) async {
    let deadline = Date().addingTimeInterval(seconds)
    while !condition() && Date() < deadline { try? await Task.sleep(for: .milliseconds(10)) }
    #expect(condition(), "timed out waiting for: \(what)")
}

@Suite struct UsbmuxProtocolTests {
    @Test func portIsSentInNetworkByteOrder() {
        #expect(UsbmuxProtocol.networkOrder(27042) == 41577)
        #expect(UsbmuxProtocol.connect(deviceID: 7, port: 27042)["PortNumber"] as? Int == 41577)
    }

    @Test func headerIsFourLittleEndianWordsAndLengthIncludesIt() throws {
        let data = try UsbmuxProtocol.encode(UsbmuxProtocol.listen(), tag: 0x0102_0304)
        let bytes = [UInt8](data.prefix(16))
        #expect(Int(bytes[0]) | Int(bytes[1]) << 8 == data.count)
        #expect(Array(bytes[4..<8]) == [1, 0, 0, 0])
        #expect(Array(bytes[8..<12]) == [8, 0, 0, 0])
        #expect(Array(bytes[12..<16]) == [4, 3, 2, 1])
        #expect(String(decoding: data.dropFirst(16), as: UTF8.self).contains("<?xml"))
        let header = try UsbmuxProtocol.decodeHeader(data.prefix(16))
        #expect(header == UsbmuxProtocol.Header(length: data.count, tag: 0x0102_0304))
    }

    @Test func rejectsImpossibleHeaders() {
        #expect(throws: UsbmuxError.self) { try UsbmuxProtocol.decodeHeader(Data([15, 0, 0, 0, 1, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0])) }
        #expect(throws: UsbmuxError.self) { try UsbmuxProtocol.decodeHeader(Data([20, 0, 0, 0, 1, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0])) }
        #expect(throws: UsbmuxError.self) { try UsbmuxProtocol.decodeHeader(Data([1, 2, 3])) }
    }

    func body(_ plist: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    @Test func decodesRepliesAndEvents() throws {
        #expect(try UsbmuxProtocol.decodeBody(body(["MessageType": "Result", "Number": 3])) == .result(3))
        #expect(try UsbmuxProtocol.decodeBody(body([
            "MessageType": "Attached", "DeviceID": 4,
            "Properties": ["DeviceID": 4, "SerialNumber": "00008", "ConnectionType": "USB", "ProductID": 4776],
        ])) == .attached(UsbmuxDevice(id: 4, serialNumber: "00008", connectionType: "USB")))
        #expect(try UsbmuxProtocol.decodeBody(body(["MessageType": "Detached", "DeviceID": 4])) == .detached(deviceID: 4))
        #expect(try UsbmuxProtocol.decodeBody(body(["MessageType": "Paired", "DeviceID": 4])) == .other)
        // The reply to ListDevices on this Mac: no MessageType at all.
        #expect(try UsbmuxProtocol.decodeBody(body(["DeviceList": [String]()])) == .other)
        #expect(throws: UsbmuxError.self) { try UsbmuxProtocol.decodeBody(Data("nope".utf8)) }
        #expect(throws: UsbmuxError.self) { try UsbmuxProtocol.decodeBody(body(["MessageType": "Attached"])) }
    }
}

@Suite(.serialized) struct UsbmuxTransportTests {
    func rig(devices: [(id: Int, type: String)], results: [Int: Int]) throws -> (FakeUsbmuxd, UsbmuxTransport) {
        let daemon = try FakeUsbmuxd()
        daemon.initialDevices = devices
        daemon.connectResults = results
        daemon.start()
        return (daemon, UsbmuxTransport(socketPath: daemon.path, retrySeconds: 0.05))
    }

    @Test func connectsToTheUSBDeviceAndTheSocketBecomesTheStream() async throws {
        let (daemon, transport) = try rig(devices: [(5, "USB")], results: [5: 0])
        defer { transport.stop(); daemon.stop() }
        transport.startListening()
        await waitUntil("device seen") { transport.attachedDevices.map(\.id) == [5] }

        let connection = try await transport.connect()
        #expect(daemon.connects == [["DeviceID": 5, "PortNumber": 41577]])
        #expect(daemon.requests.first == [
            "MessageType": "Listen", "ProgName": "Kelpie", "ClientVersionString": "kelpie", "kLibUSBMuxVersion": "3",
        ])

        try await connection.send(Data("hello\n".utf8))
        var received = Data()
        for try await chunk in connection.incoming {
            received.append(chunk)
            if received == Data("pad-ready\nhello\n".utf8) { break }
        }
        #expect(received == Data("pad-ready\nhello\n".utf8))
        connection.close()
    }

    @Test func ignoresDevicesThatAreNotOnUSB() async throws {
        let (daemon, transport) = try rig(devices: [(6, "Network")], results: [6: 0])
        defer { transport.stop(); daemon.stop() }
        transport.startListening()
        await waitUntil("listening") { daemon.requests.count == 1 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(transport.attachedDevices.isEmpty)
        await #expect(throws: DeckTransportError.self) { _ = try await transport.connect() }
        #expect(daemon.connects.isEmpty)
    }

    @Test func refusedMeansTheAppIsNotListeningAndTheDeviceStays() async throws {
        let (daemon, transport) = try rig(devices: [(5, "USB")], results: [5: 3])
        defer { transport.stop(); daemon.stop() }
        transport.startListening()
        await waitUntil("device seen") { !transport.attachedDevices.isEmpty }
        await #expect(throws: UsbmuxError.refused(3)) { _ = try await transport.connect() }
        #expect(transport.attachedDevices.map(\.id) == [5])
    }

    @Test func badDeviceIsDropped() async throws {
        let (daemon, transport) = try rig(devices: [(5, "USB")], results: [:])
        defer { transport.stop(); daemon.stop() }
        transport.startListening()
        await waitUntil("device seen") { !transport.attachedDevices.isEmpty }
        await #expect(throws: UsbmuxError.refused(2)) { _ = try await transport.connect() }
        #expect(transport.attachedDevices.isEmpty)
    }

    @Test func followsAttachAndDetachAndTriesEveryDevice() async throws {
        let (daemon, transport) = try rig(devices: [], results: [8: 3, 9: 0])
        defer { transport.stop(); daemon.stop() }
        transport.startListening()
        await waitUntil("listening") { daemon.requests.count == 1 }
        try await Task.sleep(for: .milliseconds(50))
        daemon.attach(8)
        daemon.attach(9)
        await waitUntil("both attached") { transport.attachedDevices.map(\.id) == [8, 9] }

        let connection = try await transport.connect()
        #expect(daemon.connects.map { $0["DeviceID"] } == [8, 9])
        connection.close()

        daemon.detach(9)
        await waitUntil("detached") { transport.attachedDevices.map(\.id) == [8] }
    }

    @Test func connectsToEveryDeviceThatIsNotConnectedYet() async throws {
        // 7 has no app listening, 8 and 9 have.
        let (daemon, transport) = try rig(devices: [(7, "USB"), (8, "USB"), (9, "USB")], results: [7: 3, 8: 0, 9: 0])
        defer { transport.stop(); daemon.stop() }
        transport.startListening()
        await waitUntil("devices seen") { transport.attachedDevices.count == 3 }

        let first = await transport.connectAll(except: [])
        #expect(first.map(\.key) == ["USB:8", "USB:9"])
        #expect(daemon.connects.map { $0["DeviceID"] } == [7, 8, 9])

        // The connected ones are left alone; the one without an app is tried again.
        let second = await transport.connectAll(except: ["USB:8", "USB:9"])
        #expect(second.isEmpty)
        #expect(daemon.connects.map { $0["DeviceID"] } == [7, 8, 9, 7])

        // One connection ended: only that device is reached anew.
        let third = await transport.connectAll(except: ["USB:9"])
        #expect(third.map(\.key) == ["USB:8"])
        for endpoint in first + third { endpoint.connection.close() }
    }

    @Test func survivesARestartOfUsbmuxd() async throws {
        let transport = UsbmuxTransport(socketPath: NSTemporaryDirectory() + "kmux-missing.sock", retrySeconds: 0.05)
        defer { transport.stop() }
        await #expect(throws: DeckTransportError.self) { _ = try await transport.connect() }
        #expect(transport.attachedDevices.isEmpty)
    }
}
