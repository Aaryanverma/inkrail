import AVFoundation
import Combine
import InkrailCore

/// One evolving scene for the writing session, shared by the desk and sound controls.
@MainActor
final class AmbientPlayer: ObservableObject {
    @Published private(set) var playing: AmbientSound?
    @Published private(set) var error: String?
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    // Each playback has a unique mixer, so callbacks can identify it without sharing the audio node.
    private var activeMixer: AmbientMixer?
    private var outputChange: NSObjectProtocol?
    private let mixing = DispatchQueue(label: "Inkrail.ambience", qos: .userInitiated)

    @discardableResult
    func toggle(_ sound: AmbientSound, volume: Double) -> Bool {
        if playing != nil {
            stop()
            return true
        }
        return play(sound, volume: volume)
    }

    @discardableResult
    func play(_ sound: AmbientSound, volume: Double) -> Bool {
        guard volume.isFinite, volume > 0 else {
            stop()
            return false
        }
        if playing == sound { return true }
        stop()
        guard let mixer = try? AmbientMixer(sound.rawValue, bundle: InkrailResources.bundle) else {
            error = "Couldn’t load \(sound.label). Try another sound."
            return false
        }
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: mixer.format)
        do {
            try engine.start()
        } catch {
            self.error = "Couldn’t start playback. Check your audio output and try again."
            return false
        }
        self.engine = engine
        player = node
        activeMixer = mixer
        playing = sound
        setVolume(volume)
        // An output device change can purge scheduled buffers and stop the graph.
        outputChange = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self, weak mixer] _ in
            Task { @MainActor in
                guard let self, let mixer, self.activeMixer === mixer, let node = self.player else { return }
                let volume = node.volume
                self.stop()
                self.play(sound, volume: Double(volume))
            }
        }
        // Keep a few seconds ahead of the hardware without timers or an ever-growing queue.
        for _ in 0..<3 { enqueue(mixer) }
        return true
    }

    private func enqueue(_ mixer: AmbientMixer) {
        mixing.async { [weak self, weak mixer] in
            guard let mixer else { return }
            let block = mixer.render(frames: AmbientMixer.frames(1))
            DispatchQueue.main.async { [weak self, weak mixer] in
                guard let self, let mixer, self.activeMixer === mixer, let node = self.player else { return }
                node.scheduleBuffer(block, completionCallbackType: .dataConsumed) { [weak self, weak mixer] _ in
                    DispatchQueue.main.async { [weak self, weak mixer] in
                        guard let self, let mixer, self.activeMixer === mixer else { return }
                        self.enqueue(mixer)
                    }
                }
                if !node.isPlaying && self.engine?.isRunning == true { node.play() }
            }
        }
    }

    func setVolume(_ volume: Double) {
        player?.volume = volume.isFinite ? Float(min(1, max(0, volume))) : 0
    }

    func stop() {
        if let observer = outputChange { NotificationCenter.default.removeObserver(observer) }
        outputChange = nil
        activeMixer = nil
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        playing = nil
        error = nil
    }
}
