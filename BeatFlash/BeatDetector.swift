import Foundation

struct FlashGate {
    static let spacing: TimeInterval = 0.40
    static let duration: TimeInterval = 0.072
    private var last = -Double.infinity

    mutating func accept(at time: TimeInterval) -> Bool {
        guard time.isFinite, time - last >= Self.spacing else { return false }
        last = time
        return true
    }
}

struct BeatDetector {
    let sensitivity: Double
    private var baseline = 0.0
    private var previous = 0.0
    private var elapsed = 0.0
    private var lastBeat = -10.0

    init(sensitivity: Double) { self.sensitivity = sensitivity }

    mutating func push(bass: Double, full: Double, seconds: Double) -> Bool {
        elapsed += seconds
        let strength = bass * 0.86 + full * 0.14
        let ratio = 2.65 - 1.10 * sensitivity
        let floor = 0.019 - 0.012 * sensitivity
        let beat = elapsed >= 0.24 &&
            elapsed - lastBeat >= 0.30 &&
            strength >= max(floor, baseline * ratio) &&
            strength - previous >= max(floor * 0.18, previous * 0.11)
        if beat { lastBeat = elapsed }
        let blend = 1 - exp(-seconds / 0.52)
        baseline += (strength - baseline) * blend
        previous = strength
        return beat
    }
}

struct BeatAnalyzer {
    private let alpha: Double
    private let sampleRate: Double
    private let window: Int
    private var pending = 0
    private var lowA = 0.0
    private var lowB = 0.0
    private var fullEnergy = 0.0
    private var bassEnergy = 0.0
    private var detector: BeatDetector

    init(sampleRate: Double, sensitivity: Double) {
        self.sampleRate = sampleRate
        alpha = 1 - exp(-2 * Double.pi * 175 / sampleRate)
        window = max(1, Int(sampleRate * 0.02))
        detector = BeatDetector(sensitivity: min(1, max(0, sensitivity)))
    }

    mutating func sample(_ value: Double) -> (beat: Bool, level: Double)? {
        lowA += alpha * (value - lowA)
        lowB += alpha * (lowA - lowB)
        fullEnergy += value * value
        bassEnergy += lowB * lowB
        pending += 1
        guard pending == window else { return nil }
        let full = sqrt(fullEnergy / Double(window))
        let bass = sqrt(bassEnergy / Double(window))
        pending = 0
        fullEnergy = 0
        bassEnergy = 0
        return (detector.push(bass: bass, full: full, seconds: Double(window) / sampleRate),
                min(1, full * 3.4))
    }
}
