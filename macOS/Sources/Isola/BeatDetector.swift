import Foundation

/// Bass-onset detector, not a made-up BPM timer. State is confined to the audio callback queue.
struct BeatDetector {
    private var bass = 0.0
    private var sum = 0.0
    private var frames = 0
    private var average = 0.0
    private var previous = 0.0
    private var windows = 0
    private var elapsed = 0.0
    private var lastBeat = -10.0

    mutating func add(_ sample: Double, sampleRate: Double) -> Double? {
        guard sample.isFinite, sampleRate > 0 else { return nil }
        bass += (1 - exp(-2 * .pi * 180 / sampleRate)) * (sample - bass)
        sum += bass * bass
        frames += 1
        elapsed += 1 / sampleRate
        guard frames >= Int(sampleRate * 0.02) else { return nil }
        let energy = sqrt(sum / Double(frames))
        sum = 0
        frames = 0
        windows += 1
        let threshold = max(0.006, average * 1.55)
        let onset = windows > 12 && energy > threshold && energy > previous * 1.12
            && elapsed - lastBeat >= 0.24
        average = average * 0.96 + energy * 0.04
        previous = energy
        guard onset else { return nil }
        lastBeat = elapsed
        return min(1, max(0.15, energy / max(threshold, 0.006) / 3))
    }
}
