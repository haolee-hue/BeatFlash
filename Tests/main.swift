import Foundation

func analyze(_ samples: [Double], rate: Double) -> [Double] {
    var analyzer = BeatAnalyzer(sampleRate: rate, sensitivity: 0.56)
    var results = [Double]()
    for (index, sample) in samples.enumerated() {
        if let value = analyzer.sample(sample), value.beat {
            results.append(Double(index + 1) / rate)
        }
    }
    return results
}

let rate = 44_100.0
let file = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
precondition(String(decoding: file[0..<4], as: UTF8.self) == "RIFF")
precondition(String(decoding: file[36..<40], as: UTF8.self) == "data")
var samples = [Double]()
for i in stride(from: 44, to: file.count, by: 2) {
    let raw = UInt16(file[i]) | UInt16(file[i + 1]) << 8
    samples.append(Double(Int16(bitPattern: raw)) / 32768)
}
let beats = analyze(samples, rate: rate)
precondition(beats.count == 12, "\(beats)")
for (index, time) in beats.enumerated() {
    let target = 0.65 + Double(index) * 60 / 110
    precondition((target...(target + 0.055)).contains(time), "\(beats)")
}
let silence = Array(repeating: 0.0, count: 44_100)
precondition(analyze(silence, rate: rate).isEmpty)
let tone = (0..<132_300).map { 0.2 * sin(2 * .pi * 82 * Double($0) / rate) }
precondition(analyze(tone, rate: rate).isEmpty)
var gate = FlashGate()
var accepted = [Double]()
for tick in 0..<10_000 where gate.accept(at: Double(tick) * 0.001) {
    accepted.append(Double(tick) * 0.001)
}
precondition((ifFourInOneSecond(accepted)) == false)
print("Demo: \(beats.count)/12; silence and sustained tone: 0; flash gate: at most 3 pulses in a second.")

func ifFourInOneSecond(_ times: [Double]) -> Bool {
    guard times.count >= 4 else { return false }
    return (3..<times.count).contains { times[$0] - times[$0 - 3] <= 1 }
}
