import AVFoundation
import Combine
import InkrailCore

/// One loop for the writing session. Neither the selection nor a change in
/// volume starts playback. Mechanical sounds have their own player pool.
@MainActor
final class AmbientPlayer: ObservableObject {
    @Published private(set) var playing: AmbientSound?
    @Published private(set) var error: String?
    private var player: AVAudioPlayer?

    /// Return false when the desk should show the volume or playback error.
    @discardableResult
    func toggle(_ sound: AmbientSound, volume: Double) -> Bool {
        if playing != nil {
            stop()
            return true
        }
        guard volume.isFinite, volume > 0 else { return false }
        guard let url = InkrailResources.bundle.url(forResource: sound.resource, withExtension: "wav"),
              let loop = try? AVAudioPlayer(contentsOf: url) else {
            error = "Couldn’t load \(sound.label). Try another sound."
            return false
        }
        loop.numberOfLoops = -1
        loop.volume = 0
        guard loop.play() else {
            error = "Couldn’t start playback. Check your audio output and try again."
            return false
        }
        player = loop
        loop.setVolume(Float(min(1, volume)), fadeDuration: 0.15)
        error = nil
        playing = sound
        return true
    }

    func setVolume(_ volume: Double) {
        player?.volume = volume.isFinite ? Float(min(1, max(0, volume))) : 0
    }

    func stop() {
        player?.stop()
        player = nil
        playing = nil
        error = nil
    }
}
