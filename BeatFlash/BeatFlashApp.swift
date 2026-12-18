import AVFoundation
import Combine
import SwiftUI
import UniformTypeIdentifiers

@main
struct BeatFlashApp: App {
    var body: some Scene {
        WindowGroup { BeatFlashView() }
    }
}

@MainActor
struct BeatFlashView: View {
    @StateObject private var rhythm = BeatSession()
    @Environment(\.scenePhase) private var phase
    @State private var mode: InputMode = .microphone
    @State private var selected: URL?
    @State private var importing = false
    @State private var rearLight = false
    @State private var confirmLight = false
    @State private var sensitivity = 0.56

    private let accent = Color(red: 0.81, green: 1, blue: 0.38)
    private var busy: Bool { rhythm.running || rhythm.starting }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("A LIGHT THAT FOLLOWS THE BEAT", systemImage: "waveform")
                        .font(.caption2.weight(.semibold))
                        .tracking(1.6)
                        .foregroundStyle(accent)
                    Text("BeatFlash")
                        .font(.system(size: 51, weight: .bold, design: .rounded))
                        .accessibilityAddTraits(.isHeader)
                    Text("Listen to the room or play an audio file.")
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Label(statusLabel, systemImage: rhythm.lit ? "bolt.fill" : "waveform.path")
                            .font(.headline)
                            .foregroundStyle(rhythm.lit ? accent : .white)
                        Spacer()
                        Text(rhythm.pulses, format: .number)
                            .font(.system(.title2, design: .monospaced).bold())
                            .accessibilityLabel(Text("Beats detected"))
                    }
                    ProgressView(value: rhythm.meter)
                        .tint(accent)
                        .accessibilityLabel(Text("Audio level"))
                }
                .padding(18)
                .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 20))

                VStack(alignment: .leading, spacing: 13) {
                    Picker("Audio source", selection: $mode) {
                        ForEach(InputMode.allCases) { input in
                            Text(input.label).tag(input)
                        }
                    }
                    .pickerStyle(.segmented)
                    if mode == .file {
                        Button { importing = true } label: {
                            HStack {
                                Image(systemName: "folder")
                                if let selected {
                                    Text(verbatim: selected.lastPathComponent).lineLimit(1)
                                } else {
                                    Text("Choose an audio file")
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(accent)
                    }
                    Text(sourceHint).font(.footnote).foregroundStyle(.secondary)
                    Toggle("iPhone rear light", isOn: $rearLight)
                        .disabled(!rhythm.hasTorch)
                        .tint(accent)
                    if !rhythm.hasTorch {
                        Text("No rear light detected. The beat indicator still works.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Sensitivity").font(.subheadline)
                        Slider(value: $sensitivity, in: 0...1)
                            .accessibilityLabel(Text("Sensitivity"))
                            .tint(accent)
                    }
                }
                .disabled(busy)

                Button {
                    if busy { rhythm.stop() }
                    else if rearLight { confirmLight = true }
                    else { start(light: false) }
                } label: {
                    Label(busy ? LocalizedStringKey("Stop") : LocalizedStringKey("Start"), systemImage: busy ? "stop.fill" : "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .foregroundStyle(Color.black)
                        .background(accent, in: RoundedRectangle(cornerRadius: 15))
                }
                .buttonStyle(.plain)
                .disabled(!busy && mode == .file && selected == nil)
                .opacity(!busy && mode == .file && selected == nil ? 0.45 : 1)
                if let issue = rhythm.issue {
                    Text(issue).font(.footnote).foregroundStyle(.orange)
                }
                Label("Flashing light can affect people sensitive to it. Don’t aim it at anyone.", systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("Audio is processed on this device. Nothing is recorded or uploaded.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: 460)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(Color(red: 0.08, green: 0.09, blue: 0.10).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            if case .success(let url) = result { selected = url }
        }
        .alert("Enable flashing light?", isPresented: $confirmLight) {
            Button("Cancel", role: .cancel) {}
            Button("Start with rear light") { start(light: true) }
        } message: {
            Text("The rear light will flash. Do not use it near anyone sensitive to flashing light.")
        }
        .onChange(of: phase) { next in
            if next == .background || (next == .inactive && rhythm.running) { rhythm.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  raw == AVAudioSession.InterruptionType.began.rawValue,
                  rhythm.running else { return }
            rhythm.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
            guard mode == .microphone, rhythm.running,
                  let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            rhythm.stop()
        }
    }

    private var statusLabel: LocalizedStringKey {
        if rhythm.starting { return "Starting…" }
        if rhythm.running { return "Following the beat" }
        return "Ready"
    }

    private var sourceHint: LocalizedStringKey {
        switch mode {
        case .microphone: return "Play music on a nearby speaker. The microphone listens for beats."
        case .file: return "Play an unprotected MP3, M4A, or WAV from Files."
        case .demo: return "Try the built-in beat. No microphone permission needed."
        }
    }

    private func start(light: Bool) {
        rhythm.begin(mode: mode, url: selected, light: light, sensitivity: sensitivity)
    }
}
