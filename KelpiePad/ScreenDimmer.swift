import UIKit

/// Turns the screen's brightness down while nothing happens, and back to what it was.
@MainActor
final class ScreenDimmer {
    static let shared = ScreenDimmer()
    /// As dark as the dimmed screen gets; a darker setting of the user's is kept.
    static let dimmedBrightness: CGFloat = 0.05
    /// The brightness before dimming; nil while not dimmed.
    private var brightnessBefore: CGFloat?

    private var screen: UIScreen? {
        UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.screen }.first
    }

    func set(dimmed: Bool) {
        guard let screen else { return }
        if dimmed {
            guard brightnessBefore == nil else { return }
            brightnessBefore = screen.brightness
            screen.brightness = min(screen.brightness, Self.dimmedBrightness)
        } else if let before = brightnessBefore {
            screen.brightness = before
            brightnessBefore = nil
        }
    }
}
