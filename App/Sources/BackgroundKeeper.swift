import AVFoundation
import UIKit

/// Keeps Gluco running after you leave it, for sources that have to go and
/// fetch readings (Nightscout, Dexcom Share, LibreLinkUp, the G4 receiver).
/// iOS pauses an app within seconds of leaving it unless it is playing audio,
/// so this loops a silent track that mixes with whatever else is playing.
/// Direct G6, G7 and Libre 3 are woken by Bluetooth and don't need it.
final class BackgroundKeeper {
    static let shared = BackgroundKeeper()

    private var wanted = false
    private var player: AVAudioPlayer?

    private init() {
        let c = NotificationCenter.default
        // A phone call or alarm stops the track. Pick it back up afterward.
        c.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if raw == AVAudioSession.InterruptionType.ended.rawValue { self?.resume() }
        }
        c.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            self?.player = nil
            self?.resume()
        }
        for name in [UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification] {
            c.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.resume() }
        }
    }

    func setActive(_ on: Bool) {
        wanted = on
        if on { resume() } else { player?.stop(); player = nil }
    }

    /// Start or restart the silent track, and put the audio session back to
    /// mixing after an alert sound has used it.
    func resume() {
        guard wanted else { return }
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, options: [.mixWithOthers])
            try s.setActive(true)
            if player == nil {
                player = try AVAudioPlayer(data: Self.silence)
                player?.numberOfLoops = -1
                player?.volume = 0.01
            }
            if player?.isPlaying != true { player?.play() }
        } catch {
            player = nil
        }
    }

    /// Two seconds of silence as a WAV file, built in memory.
    private static let silence: Data = {
        let rate: UInt32 = 8000
        let bytes: UInt32 = rate * 2 * 2
        func le32(_ v: UInt32) -> [UInt8] { [UInt8(v & 255), UInt8((v >> 8) & 255), UInt8((v >> 16) & 255), UInt8(v >> 24)] }
        func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 255), UInt8(v >> 8)] }
        var d = Data("RIFF".utf8)
        d.append(contentsOf: le32(36 + bytes))
        d.append(Data("WAVEfmt ".utf8))
        d.append(contentsOf: le32(16))
        d.append(contentsOf: le16(1)); d.append(contentsOf: le16(1))
        d.append(contentsOf: le32(rate)); d.append(contentsOf: le32(rate * 2))
        d.append(contentsOf: le16(2)); d.append(contentsOf: le16(16))
        d.append(Data("data".utf8))
        d.append(contentsOf: le32(bytes))
        d.append(Data(count: Int(bytes)))
        return d
    }()
}
