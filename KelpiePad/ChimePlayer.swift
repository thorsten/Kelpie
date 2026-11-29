import AVFoundation
import KelpiePadCore

/// Plays the tone for a space that starts to need you.
@MainActor
final class ChimePlayer {
    static let shared = ChimePlayer()
    private var player: AVAudioPlayer?

    func play() {
        if player == nil {
            // Ambient: follows the silent mode and leaves other apps' audio playing.
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
            player = try? AVAudioPlayer(data: Chime.wav(), fileTypeHint: AVFileType.wav.rawValue)
            player?.prepareToPlay()
        }
        player?.currentTime = 0
        player?.play()
    }
}
