import AVFoundation
import SwiftUI
import UIKit

enum InputMode: String, CaseIterable, Identifiable, Hashable {
    case microphone, file, demo
    var id: Self { self }
    var label: LocalizedStringKey {
        switch self {
        case .microphone: return "Microphone"
        case .file: return "Audio file"
        case .demo: return "Demo"
        }
    }
}

private final class AudioProbe {
    private var channels: [BeatAnalyzer]
    private var windows = 0

    init(format: AVAudioFormat, sensitivity: Double) {
        channels = (0..<min(2, Int(format.channelCount))).map { _ in
            BeatAnalyzer(sampleRate: format.sampleRate, sensitivity: sensitivity)
        }
    }

    func read(_ buffer: AVAudioPCMBuffer) -> (beat: Bool, level: Double)? {
        guard let data = buffer.floatChannelData else { return nil }
        let count = min(channels.count, Int(buffer.format.channelCount))
        let stride = buffer.stride
        var beat = false
        var level: Double?
        for frame in 0..<Int(buffer.frameLength) {
            var meter: Double?
            for channel in 0..<count {
                let value = Double(data[channel][frame * stride])
                if let item = channels[channel].sample(value.isFinite ? value : 0) {
                    beat = beat || item.beat
                    meter = max(meter ?? 0, item.level)
                }
            }
            if let meter {
                windows += 1
                if windows % 5 == 0 { level = meter }
            }
        }
        guard beat || level != nil else { return nil }
        return (beat, level ?? -1)
    }
}

@MainActor
final class BeatSession: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var starting = false
    @Published private(set) var lit = false
    @Published private(set) var meter = 0.0
    @Published private(set) var pulses = 0
    @Published var issue: LocalizedStringKey?

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var file: AVAudioFile?
    private var tapped: AVAudioNode?
    private var scopedURL: URL?
    private var pulseOff: Task<Void, Never>?
    private var generation = UUID()
    private var gate = FlashGate()
    private var sessionActive = false
    private var torchEnabled = false
    private var torchLit = false
    private let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    var hasTorch: Bool { camera?.hasTorch == true }

    func begin(mode: InputMode, url: URL?, light: Bool, sensitivity: Double) {
        guard !running, !starting else { return }
        issue = nil
        starting = true
        let token = UUID()
        generation = token

        if mode == .microphone {
            AVAudioSession.sharedInstance().requestRecordPermission { [weak self] allowed in
                Task { @MainActor in
                    guard let self, self.generation == token else { return }
                    guard allowed else {
                        self.starting = false
                        self.issue = "Enable microphone access in Settings, or use Demo or Audio file."
                        return
                    }
                    self.configure(mode: mode, url: url, light: light, sensitivity: sensitivity, token: token)
                }
            }
        } else {
            configure(mode: mode, url: url, light: light, sensitivity: sensitivity, token: token)
        }
    }

    private func configure(mode: InputMode, url: URL?, light: Bool, sensitivity: Double, token: UUID) {
        guard UIApplication.shared.applicationState != .background else { stop(); return }
        if light && (!hasTorch || camera?.isTorchAvailable != true) {
            starting = false
            issue = "The rear light is unavailable. Turn it off to try the beat indicator."
            return
        }

        do {
            let audio = AVAudioSession.sharedInstance()
            if mode == .microphone {
                try audio.setCategory(.playAndRecord, mode: .measurement, options: [.mixWithOthers, .defaultToSpeaker])
                try? audio.setPreferredIOBufferDuration(0.012)
            } else {
                try audio.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            }
            try audio.setActive(true)
            sessionActive = true
            let next = AVAudioEngine()
            engine = next
            let node: AVAudioNode
            var selected: AVAudioFile?
            var localPlayer: AVAudioPlayerNode?
            if mode == .microphone {
                node = next.inputNode
            } else {
                guard let input = mode == .demo ? Bundle.main.url(forResource: "Demo", withExtension: "wav") : url else {
                    throw StartError.noAudio
                }
                if mode == .file && input.startAccessingSecurityScopedResource() { scopedURL = input }
                let clip = try AVAudioFile(forReading: input)
                guard clip.length > 0, clip.processingFormat.channelCount > 0 else { throw StartError.noAudio }
                let audioPlayer = AVAudioPlayerNode()
                next.attach(audioPlayer)
                let mixer = next.mainMixerNode
                next.connect(audioPlayer, to: mixer, format: clip.processingFormat)
                player = audioPlayer
                file = clip
                selected = clip
                localPlayer = audioPlayer
                node = mixer
            }

            let format = node.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0,
                  format.commonFormat == .pcmFormatFloat32 else { throw StartError.noAudio }
            let probe = AudioProbe(format: format, sensitivity: sensitivity)
            node.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
                guard let outcome = probe.read(buffer) else { return }
                let detectedAt = ProcessInfo.processInfo.systemUptime
                Task { @MainActor in
                    guard let self, self.generation == token, self.running else { return }
                    if outcome.level >= 0 { self.meter = outcome.level }
                    if outcome.beat, ProcessInfo.processInfo.systemUptime - detectedAt < 0.20 {
                        self.pulse()
                    }
                }
            }
            tapped = node
            next.prepare()
            try next.start()
            torchEnabled = light
            pulses = 0
            running = true
            starting = false
            if let localPlayer, let selected {
                localPlayer.scheduleFile(selected, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, self.generation == token else { return }
                        self.stop()
                    }
                }
                localPlayer.play()
            }
        } catch {
            stop()
            issue = mode == .microphone
                ? "Couldn’t start listening. Try again or try the demo."
                : "Couldn’t play this file. Try an unprotected MP3, M4A, or WAV."
        }
    }

    private enum StartError: Error { case noAudio }

    private func pulse() {
        guard UIApplication.shared.applicationState == .active,
              gate.accept(at: ProcessInfo.processInfo.systemUptime) else { return }
        if torchEnabled {
            do {
                guard let camera, camera.isTorchAvailable, camera.isTorchModeSupported(.on) else {
                    stop()
                    issue = "The rear light became unavailable. Let the phone cool down and try again."
                    return
                }
                try camera.lockForConfiguration()
                defer { camera.unlockForConfiguration() }
                try camera.setTorchModeOn(level: 0.12)
                torchLit = true
            } catch {
                stop()
                issue = "The rear light became unavailable. Let the phone cool down and try again."
                return
            }
        }
        pulses += 1
        lit = true
        pulseOff?.cancel()
        let token = generation
        pulseOff = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(FlashGate.duration * 1_000_000_000))
            guard !Task.isCancelled, let self, self.generation == token else { return }
            if !self.turnOffTorch() {
                self.stop()
                self.issue = "Couldn’t turn off the light. Use Control Center to turn it off."
            }
            self.lit = false
        }
    }

    @discardableResult
    private func turnOffTorch() -> Bool {
        guard torchLit, let camera else { return true }
        do {
            try camera.lockForConfiguration()
            defer { camera.unlockForConfiguration() }
            camera.torchMode = .off
            torchLit = false
            return true
        } catch {
            return false
        }
    }

    func stop() {
        generation = UUID()
        running = false
        starting = false
        pulseOff?.cancel()
        pulseOff = nil
        if !turnOffTorch() {
            issue = "Couldn’t turn off the light. Use Control Center to turn it off."
        }
        lit = false
        meter = 0
        if let tapped { tapped.removeTap(onBus: 0) }
        tapped = nil
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
        file = nil
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
        if sessionActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            sessionActive = false
        }
    }
}
