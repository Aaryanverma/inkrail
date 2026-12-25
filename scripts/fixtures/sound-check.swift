import AVFoundation
import Foundation

// Stand in for SwiftPM's generated accessor while exercising Resources.swift
// unchanged. In packaged mode this accessor must never be reached.
extension Bundle {
    static var module: Bundle {
        precondition(CommandLine.arguments[2] == "fallback", "Packaged lookup fell back to Bundle.module")
        return Bundle(url: URL(fileURLWithPath: CommandLine.arguments[1]))!
    }
}

@main
private struct SoundCheck {
    static func main() throws {
        try checkSoundPreferences()
        let expected = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
        let bundle = InkrailResources.bundle
        precondition(bundle.bundleURL.standardizedFileURL == expected, "Resolved the wrong resource bundle")
        let available = Set((bundle.urls(forResourcesWithExtension: "wav", subdirectory: nil) ?? [])
            .map { $0.lastPathComponent })
        let samples = ["key-1", "key-2", "key-3", "space", "return", "erase", "bell"]
        let expectedNames = Set(TypewriterSound.allCases.flatMap { style in
            samples.map { sample in
                "\(style == .classic ? sample : "\(style.rawValue)-\(sample)").wav"
            }
        })
        let ambientNames = Set(AmbientSound.allCases.map { $0.resource + ".wav" })
        precondition(ambientNames.count == 6 && available == expectedNames.union(ambientNames),
                     "Unexpected or missing bundled WAVs")
        var count = 0
        for style in TypewriterSound.allCases {
            for sample in samples {
                let name = style == .classic ? sample : "\(style.rawValue)-\(sample)"
                let durations: ClosedRange<TimeInterval>
                switch sample {
                case "return": durations = 0.22...1.20
                case "bell": durations = 0.30...1.20
                default: durations = 0.035...0.35
                }
                try checkAudio(name, in: bundle, channels: 1, rate: 44_100, duration: durations)
                count += 1
            }
        }
        precondition(count == expectedNames.count, "Expected all six complete sound profiles")
        for sound in AmbientSound.allCases {
            try checkAudio(sound.resource, in: bundle, channels: 2, rate: 22_050, duration: 23.99...24.01)
            try checkMix(sound, in: bundle)
        }
        print("PASS \(count) typewriter sounds and \(ambientNames.count) ambient banks using \(CommandLine.arguments[2]) bundle lookup, AVAudioPlayer load and AVAudioFile decode.")
        print("PASS 48 seconds per scene rendered offline with the production mixer. No audio device was used.")
    }

    static func checkMix(_ sound: AmbientSound, in bundle: Bundle) throws {
        let mixer = try AmbientMixer(sound.rawValue, bundle: bundle)
        let rate = 22_050, period = 24 * rate
        var channels = [[Float](), [Float]()]
        // Cross the old 24-second boundary inside a buffer, not on a chunk edge.
        while channels[0].count < 2 * period {
            let count = min(8192, 2 * period - channels[0].count)
            let buffer = mixer.render(frames: count)
            precondition(buffer.format.sampleRate == Double(rate) && buffer.format.channelCount == 2 &&
                         !buffer.format.isInterleaved && Int(buffer.frameLength) == count, sound.resource)
            for channel in channels.indices {
                channels[channel].append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![channel], count: count))
            }
        }
        for samples in channels {
            var first = 0.0, second = 0.0, product = 0.0
            for start in stride(from: 0, to: samples.count, by: rate) {
                var energy = 0.0
                for i in start..<(start + rate) {
                    let value = Double(samples[i])
                    precondition(abs(value) < 1, "Clipped or invalid sample in \(sound.resource)")
                    energy += value * value
                    if i < period { product += value * Double(samples[i + period]) }
                }
                let rms = sqrt(energy / Double(rate))
                precondition(rms > 0.001 && rms < 0.2, "Missing or unbalanced \(sound.resource) at second \(start / rate)")
                if start < period { first += energy } else { second += energy }
            }
            precondition(abs(product) < 0.8 * sqrt(first * second), "\(sound.resource) repeated after 24 seconds")
        }
    }

    static func checkAudio(_ name: String, in bundle: Bundle, channels: Int, rate: Double,
                           duration: ClosedRange<TimeInterval>) throws {
        guard let url = bundle.url(forResource: name, withExtension: "wav") else {
            fatalError("Missing bundled sound: \(name)")
        }
        let player = try AVAudioPlayer(contentsOf: url)
        precondition(player.numberOfChannels == channels && duration.contains(player.duration), name)
        let file = try AVAudioFile(forReading: url)
        precondition(file.processingFormat.sampleRate == rate, name)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                      frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        precondition(Int64(buffer.frameLength) == file.length && file.length > 0, name)
        for channel in 0..<channels {
            let values = buffer.floatChannelData![channel]
            var peak: Float = 0
            for frame in 0..<Int(buffer.frameLength) {
                precondition(values[frame].isFinite, name)
                peak = max(peak, abs(values[frame]))
            }
            precondition(peak > 0.08 && peak < 0.90, name)
        }
    }

    static func checkSoundPreferences() throws {
        let sounds: [(TypewriterSound, String)] = [
            (.classic, "classic"), (.soft, "soft"), (.royal, "royal"),
            (.vintage, "vintage"), (.portable, "portable"), (.electric, "electric")
        ]
        precondition(Set(TypewriterSound.allCases) == Set(sounds.map { $0.0 }), "Sound choices changed")
        for (sound, identifier) in sounds + [(.royal, "office"), (.vintage, "crisp")] {
            let literal = Data("\"\(identifier)\"".utf8)
            let decoded = try JSONDecoder().decode(TypewriterSound.self, from: literal)
            let encoded = try JSONEncoder().encode(decoded)
            precondition(decoded == sound && encoded == Data("\"\(sound.rawValue)\"".utf8),
                         "Sound identifier failed to resolve or save: \(identifier)")
            let record = """
            {"typewriterSound":"\(identifier)","soundEnabled":false,"soundVolume":0.17,
             "paper":"cream","paperMotion":"roll","paperStartPosition":"bottom",
             "paperTexture":"cotton","writingFont":"georgia","mechanismStyle":"walnut",
             "matchRailToStyle":false,"rail":"brass","nightMode":true,"lampWarmth":0.91}
            """
            let preferences = try JSONDecoder().decode(WritingPreferences.self, from: Data(record.utf8))
            var expected = WritingPreferences()
            expected.typewriterSound = sound
            expected.soundEnabled = false
            expected.soundVolume = 0.17
            expected.paper = .cream
            expected.paperMotion = .roll
            expected.paperStartPosition = .bottom
            expected.paperTexture = .cotton
            expected.writingFont = .georgia
            expected.mechanismStyle = .walnut
            expected.matchRailToStyle = false
            expected.rail = .brass
            expected.nightMode = true
            expected.lampWarmth = 0.91
            precondition(preferences == expected, "Sound migration reset preferences: \(identifier)")
            let saved = try JSONEncoder().encode(preferences)
            let reloaded = try JSONDecoder().decode(WritingPreferences.self, from: saved)
            precondition(reloaded == expected, "Sound preference failed to round-trip: \(identifier)")
        }
        for soundField in ["", "\"typewriterSound\":null,",
                           "\"typewriterSound\":\"recorded\",",
                           "\"typewriterSound\":\"future-sound\","] {
            let record = """
            {\(soundField)"soundEnabled":false,"soundVolume":0,
             "paper":"white","writingFont":"menlo","lampWarmth":0.12}
            """
            let preferences = try JSONDecoder().decode(WritingPreferences.self, from: Data(record.utf8))
            var expected = WritingPreferences()
            expected.soundEnabled = false
            expected.soundVolume = 0
            expected.paper = .white
            expected.writingFont = .menlo
            expected.lampWarmth = 0.12
            precondition(preferences == expected, "Sound fallback reset unrelated preferences")
        }
        print("PASS six machine IDs, Office and Crisp migration, preference round trips and fallback.")
    }
}
