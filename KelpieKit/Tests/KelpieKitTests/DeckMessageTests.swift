import Foundation
import Testing
@testable import KelpieKit

@Suite struct DeckCodecTests {
    static let samples: [DeckMessage] = [
        .hello(version: 1, host: "Mac mini"),
        .status(spaces: [SpaceStatus(
            space: "phpMyFAQ", state: .idle, terminals: 3,
            agents: [AgentStatus(address: "t1", agent: "claude-code", status: "idle")]
        )]),
        .result(id: "A-1", ok: true, message: "started 'sandbox run claude' in t9"),
        .toggle(id: "A-2", space: "Sandbox Watcher", force: true),
    ]

    @Test(arguments: samples) func roundTrip(message: DeckMessage) throws {
        let line = DeckCodec.encode(message)
        #expect(line.last == 0x0A)
        #expect(line.dropLast().contains(0x0A) == false)
        #expect(try DeckCodec.decode(line.dropLast()) == message)
    }

    @Test func decodesTheExamplesFromTheSpec() throws {
        let status = #"{"type":"status","spaces":[{"space":"phpMyFAQ","state":"idle","terminals":3,"agents":[{"address":"t1","agent":"claude-code","status":"idle"}]}]}"#
        #expect(try DeckCodec.decode(Data(status.utf8)) == Self.samples[1])
        let toggle = #"{"type":"toggle","id":"x","space":"phpMyFAQ","force":false}"#
        #expect(try DeckCodec.decode(Data(toggle.utf8)) == .toggle(id: "x", space: "phpMyFAQ", force: false))
    }

    @Test func unknownTypeIsIgnored() throws {
        #expect(try DeckCodec.decode(Data(#"{"type":"future","x":1}"#.utf8)) == nil)
    }

    @Test func unknownFieldsAreIgnoredAndForceDefaultsToFalse() throws {
        let line = #"{"type":"toggle","id":"x","space":"A","later":{"a":[1]}}"#
        #expect(try DeckCodec.decode(Data(line.utf8)) == .toggle(id: "x", space: "A", force: false))
    }

    @Test(arguments: [
        "not json", "[]", "42", #"{"no":"type"}"#, #"{"type":7}"#,
        #"{"type":"toggle","id":"x"}"#, #"{"type":"status","spaces":[{"space":"A","state":"purple","terminals":1,"agents":[]}]}"#,
    ])
    func invalidLinesThrow(line: String) {
        #expect(throws: DeckCodecError.self) { try DeckCodec.decode(Data(line.utf8)) }
    }
}

@Suite struct LineFramerTests {
    let hello = DeckMessage.hello(version: 1, host: "Mac mini")
    let toggle = DeckMessage.toggle(id: "1", space: "A", force: false)

    @Test func splitLineIsJoined() throws {
        var framer = LineFramer()
        let line = DeckCodec.encode(hello)
        var messages: [DeckMessage] = []
        for byte in line { messages += try framer.messages(from: Data([byte])) }
        #expect(messages == [hello])
    }

    @Test func concatenatedLinesAreSeparated() throws {
        var framer = LineFramer()
        let data = DeckCodec.encode(hello) + DeckCodec.encode(toggle) + DeckCodec.encode(hello).prefix(5)
        #expect(try framer.messages(from: data) == [hello, toggle])
        #expect(try framer.messages(from: DeckCodec.encode(hello).dropFirst(5)) == [hello])
    }

    @Test func emptyLinesAreSkipped() throws {
        var framer = LineFramer()
        #expect(try framer.messages(from: Data("\n\n".utf8) + DeckCodec.encode(toggle)) == [toggle])
    }

    @Test func lineAtTheLimitPassesAndOneByteMoreThrows() throws {
        var framer = LineFramer(maxLineBytes: 8)
        #expect(try framer.append(Data("12345678\n".utf8)) == [Data("12345678".utf8)])
        #expect(throws: DeckCodecError.oversized) { try framer.append(Data("123456789\n".utf8)) }
    }

    @Test func oversizedMessageWithoutNewlineThrows() {
        var framer = LineFramer()
        #expect(throws: DeckCodecError.oversized) {
            try framer.append(Data(repeating: 0x61, count: DeckProtocol.maxLineBytes + 1))
        }
    }

    @Test func invalidJSONThrows() {
        var framer = LineFramer()
        #expect(throws: DeckCodecError.self) { try framer.messages(from: Data("{oops\n".utf8)) }
    }
}
