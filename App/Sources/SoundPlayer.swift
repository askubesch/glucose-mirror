import AVFoundation

/// Plays the bundled alert sounds. Only the two files Leila chose ship with
/// the app: High_alert.mp4 and Low_alert.mp4.
///
/// This is only the preview in an alert's settings. Real alerts sound through
/// their notification. Silent means silent: the audio category here obeys the
/// iPhone's silent switch. Never use .playback, it ignores the switch.
final class SoundPlayer: NSObject, AVAudioPlayerDelegate {
    static let shared = SoundPlayer()

    private var player: AVAudioPlayer?
    private var remaining = 0
    private let gap: TimeInterval = 2.0   // pause between plays
    private var url: URL?

    static func fileName(for choice: String) -> String {
        choice == "Low Alert" ? "Low_alert" : "High_alert"
    }

    /// The same sound, five times over, as a file iOS can use in a notification.
    static func notificationFile(for choice: String) -> String { fileName(for: choice) + "_x5.wav" }

    /// Fire-and-forget single play (used for the in-settings preview).
    static func play(_ choice: String) {
        shared.start(choice, times: 1)
    }

    /// Play the chosen sound `times` times with a pause between each.
    func start(_ choice: String, times: Int = 5) {
        guard let u = Bundle.main.url(forResource: Self.fileName(for: choice), withExtension: "mp4") else { return }
        url = u
        remaining = max(1, times)
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // Without the silent-respecting category, make no sound at all.
            stop()
            return
        }
        playOnce()
    }

    func stop() {
        remaining = 0
        player?.stop()
        player = nil
    }

    private func playOnce() {
        guard remaining > 0, let u = url else { return }
        remaining -= 1
        do {
            player = try AVAudioPlayer(contentsOf: u)
            player?.delegate = self
            player?.prepareToPlay()
            player?.play()
        } catch { stop() }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard remaining > 0 else { self.player = nil; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + gap) { [weak self] in
            self?.playOnce()
        }
    }
}
