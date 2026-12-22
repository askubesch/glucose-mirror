import AVFoundation

/// Plays the bundled alert sounds. Only the two files Leila chose ship with
/// the app: High_alert.mp4 and Low_alert.mp4.
enum SoundPlayer {
    private static var player: AVAudioPlayer?

    static func fileName(for choice: String) -> String {
        choice == "Low Alert" ? "Low_alert" : "High_alert"
    }

    static func play(_ choice: String) {
        guard let url = Bundle.main.url(forResource: fileName(for: choice), withExtension: "mp4") else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, options: [.duckOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            player = try AVAudioPlayer(contentsOf: url)
            player?.prepareToPlay()
            player?.play()
        } catch { }
    }
}
