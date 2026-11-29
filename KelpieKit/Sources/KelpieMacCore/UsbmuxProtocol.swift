import Foundation

/// A device as usbmuxd announces it in `Attached`.
public struct UsbmuxDevice: Sendable, Equatable {
    public var id: Int
    public var serialNumber: String
    /// `"USB"` or `"Network"`.
    public var connectionType: String

    public init(id: Int, serialNumber: String, connectionType: String) {
        self.id = id
        self.serialNumber = serialNumber
        self.connectionType = connectionType
    }

    public var isUSB: Bool { connectionType == "USB" }
}

public enum UsbmuxError: Error, Equatable, Sendable, LocalizedError {
    case socket(String)
    case malformed(String)
    /// `Number` of a `Result` other than 0: 2 bad device, 3 connection refused, 6 bad version.
    case refused(Int)

    public var errorDescription: String? {
        switch self {
        case let .socket(reason): "usbmuxd: \(reason)"
        case let .malformed(reason): "usbmuxd sent something unexpected: \(reason)"
        case .refused(3): "the iPad app is not listening"
        case .refused(2): "the iPad is gone"
        case let .refused(number): "usbmuxd answered with result \(number)"
        }
    }
}

/// What usbmuxd sends: the reply to a request, or an event on the `Listen` socket.
public enum UsbmuxReply: Sendable, Equatable {
    case result(Int)
    case attached(UsbmuxDevice)
    case detached(deviceID: Int)
    /// `Paired`, the `DeviceList` of `ListDevices`, or anything newer.
    case other
}

/// The wire format of usbmuxd, checked against libusbmuxd and against the service of
/// macOS (docs/findings.md, 3a and 3a-live).
public enum UsbmuxProtocol {
    public static let socketPath = "/var/run/usbmuxd"
    public static let headerLength = 16
    static let version: UInt32 = 1
    static let plistMessage: UInt32 = 8
    static let maxLength = 1 << 20

    public struct Header: Sendable, Equatable {
        /// Length of the whole message including the 16 header bytes.
        public var length: Int
        public var tag: UInt32
        public var bodyLength: Int { length - UsbmuxProtocol.headerLength }
    }

    /// The port as usbmuxd wants it: the two bytes swapped (27042 becomes 41577).
    public static func networkOrder(_ port: UInt16) -> Int {
        Int(port.byteSwapped)
    }

    public static func request(_ messageType: String, _ extra: [String: Any] = [:]) -> [String: Any] {
        var payload: [String: Any] = [
            "MessageType": messageType,
            "ClientVersionString": "kelpie",
            "ProgName": "Kelpie",
            "kLibUSBMuxVersion": 3,
        ]
        payload.merge(extra) { _, new in new }
        return payload
    }

    public static func listen() -> [String: Any] { request("Listen") }

    public static func connect(deviceID: Int, port: UInt16) -> [String: Any] {
        request("Connect", ["DeviceID": deviceID, "PortNumber": networkOrder(port)])
    }

    /// Header (four UInt32, little endian) followed by an XML plist.
    public static func encode(_ payload: [String: Any], tag: UInt32) throws -> Data {
        let body: Data
        do {
            body = try PropertyListSerialization.data(fromPropertyList: payload, format: .xml, options: 0)
        } catch {
            throw UsbmuxError.malformed("request cannot be encoded: \(error.localizedDescription)")
        }
        var data = Data(capacity: headerLength + body.count)
        for value in [UInt32(headerLength + body.count), version, plistMessage, tag] {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(body)
        return data
    }

    public static func decodeHeader(_ data: Data) throws -> Header {
        guard data.count == headerLength else { throw UsbmuxError.malformed("header of \(data.count) bytes") }
        let bytes = [UInt8](data)
        func word(_ index: Int) -> UInt32 {
            (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[index * 4 + $1]) << (8 * UInt32($1)) }
        }
        let length = Int(word(0))
        guard length >= headerLength, length <= maxLength else {
            throw UsbmuxError.malformed("message length \(length)")
        }
        guard word(2) == plistMessage else { throw UsbmuxError.malformed("message type \(word(2))") }
        return Header(length: length, tag: word(3))
    }

    public static func decodeBody(_ data: Data) throws -> UsbmuxReply {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw UsbmuxError.malformed("body is not a plist dictionary")
        }
        // Not every reply has a MessageType (ListDevices answers with only DeviceList).
        switch plist["MessageType"] as? String {
        case "Result":
            guard let number = plist["Number"] as? Int else { throw UsbmuxError.malformed("Result without Number") }
            return .result(number)
        case "Attached":
            guard let properties = plist["Properties"] as? [String: Any],
                  let id = properties["DeviceID"] as? Int
            else { throw UsbmuxError.malformed("Attached without Properties.DeviceID") }
            return .attached(UsbmuxDevice(
                id: id,
                serialNumber: properties["SerialNumber"] as? String ?? "",
                connectionType: properties["ConnectionType"] as? String ?? ""
            ))
        case "Detached":
            guard let id = plist["DeviceID"] as? Int else { throw UsbmuxError.malformed("Detached without DeviceID") }
            return .detached(deviceID: id)
        default:
            return .other
        }
    }
}
