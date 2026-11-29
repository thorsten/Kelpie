import Foundation

/// The short tone the iPad plays when a space starts to need you (SPEC.md 6). It is
/// computed, so the app carries no sound file.
public enum Chime {
    public static let sampleRate = 44_100
    /// The two notes, one after the other: frequency in Hz and length in seconds.
    static let notes: [(frequency: Double, seconds: Double)] = [(880, 0.14), (1174.66, 0.30)]

    /// The samples, between -1 and 1. Each note starts without a click and fades out.
    static func samples() -> [Double] {
        notes.flatMap { note -> [Double] in
            let count = Int(note.seconds * Double(sampleRate))
            let attack = Double(sampleRate) * 0.005
            return (0..<count).map { index in
                let time = Double(index) / Double(sampleRate)
                let fadeIn = min(1, Double(index) / attack)
                let fadeOut = exp(-5 * Double(index) / Double(count))
                return sin(2 * .pi * note.frequency * time) * fadeIn * fadeOut * 0.6
            }
        }
    }

    /// The tone as a WAV file: 16-bit PCM, mono.
    public static func wav() -> Data {
        let pcm = samples().map { Int16(($0 * Double(Int16.max)).rounded()) }
        func bytes<T: FixedWidthInteger>(_ value: T) -> Data {
            withUnsafeBytes(of: value.littleEndian) { Data($0) }
        }
        let dataSize = UInt32(pcm.count * 2)
        var file = Data("RIFF".utf8) + bytes(36 + dataSize) + Data("WAVEfmt ".utf8)
        file += bytes(UInt32(16)) + bytes(UInt16(1)) + bytes(UInt16(1))
        file += bytes(UInt32(sampleRate)) + bytes(UInt32(sampleRate * 2))
        file += bytes(UInt16(2)) + bytes(UInt16(16))
        file += Data("data".utf8) + bytes(dataSize)
        for sample in pcm { file += bytes(sample) }
        return file
    }
}
