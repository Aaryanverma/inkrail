import AVFoundation

/// A storage range in seconds, or the bounds for a randomly chosen parameter.
private struct Bounds: Decodable {
    let low, high: Double

    init(from decoder: Decoder) throws {
        let values = try [Double](from: decoder)
        guard values.count == 2, values[0] >= 0, values[0] <= values[1], values[1] <= 120 else {
            throw AmbientMixer.Error.invalidBank
        }
        low = values[0]
        high = values[1]
    }

    func pick() -> Double { Double.random(in: low...high) }
}

private struct Layer: Decodable {
    let regions: [Bounds]
    let gain: Bounds
    // Beds overlap random windows. Events play a whole phrase on their own clock.
    let duration: Bounds?
    let fade: Double?
    let interval: Bounds?
    let delay: Bounds?
    let rest: Bounds?

    func valid(seconds: Double) -> Bool {
        guard !regions.isEmpty, regions.allSatisfy({
            $0.high <= seconds && AmbientMixer.frames($0.low) < AmbientMixer.frames($0.high)
        }) else { return false }
        if let duration, let fade {
            return interval == nil && fade >= 0.01 && duration.low >= 2 * fade &&
                regions.allSatisfy {
                    AmbientMixer.frames($0.high) - AmbientMixer.frames($0.low) >= AmbientMixer.frames(duration.high)
                }
        }
        return duration == nil && fade == nil && (interval?.low ?? 0) >= 0.01
    }
}

/// Positions are absolute PCM frame numbers. A buffer boundary never restarts a fade or a phrase.
private struct Track {
    let layer: Layer
    var next: Int
    var unused: [Int] = []
    var lastRegion: Int?
    var lastOffset: Int?

    init(_ layer: Layer) {
        self.layer = layer
        next = AmbientMixer.frames(layer.delay?.pick() ?? 0)
    }

    mutating func take() -> Passage {
        if unused.isEmpty {
            unused = layer.regions.indices.shuffled()
            if unused.count > 1 && unused.last == lastRegion { unused.swapAt(0, unused.count - 1) }
        }
        let index = unused.removeLast()
        let region = layer.regions[index]
        let start = AmbientMixer.frames(region.low)
        let end = AmbientMixer.frames(region.high)
        let length = layer.duration.map { AmbientMixer.frames($0.pick()) } ?? end - start
        let fade = AmbientMixer.frames(layer.fade ?? 0)
        var offset = Int.random(in: start...end-length)
        // Avoid playing the same section twice in succession on a single long bed.
        if index == lastRegion, let lastOffset, end-start-length > 1 {
            let range = end-start-length
            if abs(offset-lastOffset) < range/6 { offset = start + (offset-start+range/2) % range }
        }
        lastRegion = index
        lastOffset = offset
        let phrase = Passage(start: next, offset: offset, count: length, fade: fade, level: Float(layer.gain.pick()))
        next += layer.interval.map { AmbientMixer.frames($0.pick()) } ?? length - fade
        // A cricket rests after a group of calls. Other layers keep their own time.
        if unused.isEmpty, let rest = layer.rest { next += AmbientMixer.frames(rest.pick()) }
        return phrase
    }
}

private struct Passage {
    let start, offset, count, fade: Int
    let level: Float

    func mix(source: AVAudioPCMBuffer, into output: AVAudioPCMBuffer, at frame: Int) {
        let input = source.floatChannelData!
        let result = output.floatChannelData!
        let first = max(0, start-frame)
        let last = min(Int(output.frameLength), start-frame+count)
        guard first < last else { return }
        for i in first..<last {
            let j = frame + i - start
            let edge = min(j, count-j)
            // Sine/cosine windows keep the combined power constant over the join.
            let gain = edge < fade ? level * sinf(.pi * 0.5 * Float(edge) / Float(fade)) : level
            result[0][i] += gain * input[0][offset+j]
            result[1][i] += gain * input[1][offset+j]
        }
    }
}

/// One decoded bank and a few active passages, independent of session length.
/// The source is immutable after decoding. Only render advances the locked
/// timeline, on a worker queue or in an offline test, never on the audio thread.
final class AmbientMixer: @unchecked Sendable {
    enum Error: Swift.Error { case invalidBank }
    static func frames(_ seconds: Double) -> Int { Int((seconds * 22_050).rounded()) }

    private let source: AVAudioPCMBuffer
    private let lock = NSLock()
    var format: AVAudioFormat { source.format }
    private var tracks: [Track]
    private var active: [Passage] = []
    private var frame = 0
    private var swell: Double = 1
    private var slope: Double = 0
    private var nextCrest = 0

    init(_ soundID: String, bundle: Bundle) throws {
        guard let manifest = bundle.url(forResource: "ambient-scenes", withExtension: "json"),
              let fileURL = bundle.url(forResource: "ambient-" + soundID, withExtension: "wav"),
              let layers = try JSONDecoder().decode([String: [Layer]].self, from: Data(contentsOf: manifest))[soundID],
              !layers.isEmpty else { throw Error.invalidBank }
        let file = try AVAudioFile(forReading: fileURL)
        guard file.processingFormat.sampleRate == 22_050, file.processingFormat.channelCount == 2,
              file.length > 0, file.length <= Self.frames(120),
              let pcm = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))
        else { throw Error.invalidBank }
        try file.read(into: pcm)
        guard pcm.floatChannelData != nil, !pcm.format.isInterleaved,
              layers.allSatisfy({ $0.valid(seconds: Double(pcm.frameLength) / pcm.format.sampleRate) })
        else { throw Error.invalidBank }
        source = pcm
        tracks = layers.map(Track.init)
    }

    func render(frames count: Int) -> AVAudioPCMBuffer {
        lock.lock()
        defer { lock.unlock() }
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
        buffer.frameLength = buffer.frameCapacity
        let samples = buffer.floatChannelData!
        for channel in 0..<2 { samples[channel].initialize(repeating: 0, count: count) }
        for i in tracks.indices {
            while tracks[i].next < frame+count { active.append(tracks[i].take()) }
        }
        for part in active { part.mix(source: source, into: buffer, at: frame) }
        // One slow, shallow swell across all layers, independent of the volume slider.
        for i in 0..<count {
            if frame == nextCrest {
                let span = Self.frames(Double.random(in: 30...90))
                nextCrest += span
                slope = (Double.random(in: 0.9...1.1) - swell) / Double(span)
            }
            let gain = Float(swell) * min(1, Float(frame) / Float(Self.frames(0.15)))
            samples[0][i] *= gain
            samples[1][i] *= gain
            swell += slope
            frame += 1
        }
        active.removeAll { $0.start + $0.count <= frame }
        return buffer
    }
}
