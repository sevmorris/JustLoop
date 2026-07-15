import SwiftUI
@preconcurrency import AVFoundation
import UniformTypeIdentifiers
internal import Combine
import os.log

// MARK: - Constants

private enum AudioConstants {
    static let defaultGainPercent: Double = 100
    static let minGainPercent: Double = 0
    static let maxGainPercent: Double = 200
    static let minGainDb: Float = -24.0
    static let maxGainDb: Float = 12.0
    static let minGainForLog: Double = 1.0
}

// MARK: - Logging

private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "JustLoop", category: "Audio")

// MARK: - Loop Engine

@MainActor
final class LoopEngine: ObservableObject {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: 0)
    private var buffer: AVAudioPCMBuffer?
    private var currentFormat: AVAudioFormat?

    @Published var isPlaying = false
    @Published var loadedName = "Drop an audio file…"
    @Published var sampleRate: Double? = nil
    @Published var gainPercent: Double = AudioConstants.defaultGainPercent {
        didSet { applyGain() }
    }

    init() {
        engine.attach(player)
        engine.attach(eq)
        engine.connect(player, to: eq, format: nil)
        engine.connect(eq, to: engine.mainMixerNode, format: nil)
        startEngine()
        AppDelegate.sharedLooper = self
        applyGain()
    }

    // nonisolated: with SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor the implicit
    // deinit would be MainActor-isolated, and macOS 15's isolated-deinit runtime
    // (swift_task_deinitOnExecutor, reached via the back-deploy shim) malloc-aborts
    // tearing down its task-local scope when the last release happens outside a
    // task — e.g. this @StateObject being discarded at app teardown.
    // Nothing in teardown needs the actor, so opt out.
    nonisolated deinit {}

    private func reconnectPlayer(with format: AVAudioFormat) {
        // Skip reconnect if format hasn't changed
        if let current = currentFormat,
           abs(current.sampleRate - format.sampleRate) < 0.1,
           current.channelCount == format.channelCount {
            return
        }

        player.stop()
        let wasRunning = engine.isRunning
        if wasRunning { engine.stop() }

        let outputFormat = engine.mainMixerNode.outputFormat(forBus: 0)
        logger.debug("Reconnecting: file format \(Int(format.sampleRate))Hz, engine output \(Int(outputFormat.sampleRate))Hz")

        engine.disconnectNodeInput(eq)
        engine.disconnectNodeInput(engine.mainMixerNode)
        engine.connect(player, to: eq, format: format)
        engine.connect(eq, to: engine.mainMixerNode, format: nil)

        if wasRunning {
            do {
                try engine.start()
            } catch {
                logger.error("Engine restart failed: \(error.localizedDescription)")
                engine.stop()
                engine.disconnectNodeInput(engine.mainMixerNode)
                engine.connect(eq, to: engine.mainMixerNode, format: outputFormat)
                try? engine.start()
            }
        }

        currentFormat = format
    }

    private func startEngine() {
        guard !engine.isRunning else { return }
        do { try engine.start() }
        catch { logger.error("AVAudioEngine start error: \(error.localizedDescription)") }
    }

    private func applyGain() {
        if gainPercent < 1.0 {
            // True mute at 0%
            eq.globalGain = AudioConstants.minGainDb
            player.volume = gainPercent < 0.5 ? 0.0 : 1.0
            return
        }
        player.volume = 1.0
        let p = gainPercent / 100.0
        let db = 20.0 * log10(p)
        eq.globalGain = Float(max(Double(AudioConstants.minGainDb), min(Double(AudioConstants.maxGainDb), db)))
    }

    func loadFile(_ url: URL) {
        do {
            let file = try AVAudioFile(forReading: url)
            let inputFormat = file.processingFormat
            let fileSampleRate = inputFormat.sampleRate

            logger.info("Loading: \(url.lastPathComponent), \(Int(fileSampleRate))Hz")

            startEngine()
            let outputFormat = engine.mainMixerNode.outputFormat(forBus: 0)

            guard let inputBuffer = AVAudioPCMBuffer(
                pcmFormat: inputFormat,
                frameCapacity: AVAudioFrameCount(file.length)
            ) else {
                loadedName = "Failed to load: \(url.lastPathComponent)"
                return
            }
            try file.read(into: inputBuffer)

            if abs(inputFormat.sampleRate - outputFormat.sampleRate) < 0.1 &&
               inputFormat.channelCount == outputFormat.channelCount {
                buffer = inputBuffer
                reconnectPlayer(with: inputFormat)
            } else {
                guard let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
                    loadedName = "Unsupported format"
                    return
                }

                let ratio = outputFormat.sampleRate / inputFormat.sampleRate
                let outputFrameCapacity = AVAudioFrameCount(Double(inputBuffer.frameLength) * ratio + 1024)

                guard let outputBuffer = AVAudioPCMBuffer(
                    pcmFormat: outputFormat,
                    frameCapacity: outputFrameCapacity
                ) else {
                    loadedName = "Failed to load: \(url.lastPathComponent)"
                    return
                }

                var error: NSError?
                var inputConsumed = false
                let sourceBuffer = inputBuffer

                let status = converter.convert(to: outputBuffer, error: &error) { _, outStatus in
                    if !inputConsumed {
                        inputConsumed = true
                        outStatus.pointee = .haveData
                        return sourceBuffer
                    } else {
                        outStatus.pointee = .noDataNow
                        return nil
                    }
                }

                if status == .error {
                    logger.error("Conversion error: \(error?.localizedDescription ?? "unknown")")
                    loadedName = "Couldn't convert audio format"
                    return
                }

                let expectedOutputFrames = AVAudioFrameCount(Double(inputBuffer.frameLength) * ratio)
                if outputBuffer.frameLength == 0 || abs(Int(outputBuffer.frameLength) - Int(expectedOutputFrames)) > 100 {
                    outputBuffer.frameLength = expectedOutputFrames
                }

                logger.info("Converted \(Int(fileSampleRate))Hz -> \(Int(outputFormat.sampleRate))Hz")
                buffer = outputBuffer
                reconnectPlayer(with: outputFormat)
            }

            self.sampleRate = fileSampleRate
            loadedName = url.lastPathComponent
        } catch {
            buffer = nil
            sampleRate = nil
            loadedName = "Couldn't read file"
            logger.error("Load error: \(error.localizedDescription)")
        }
    }

    func playLoop() {
        guard let buf = buffer else { return }
        startEngine()
        player.stop()
        player.scheduleBuffer(buf, at: nil, options: .loops, completionHandler: nil)
        player.play()
        isPlaying = true
    }

    func stop() {
        player.stop()
        isPlaying = false
    }

    func toggle() {
        isPlaying ? stop() : playLoop()
    }

    func openFileAndPlay() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            loadFile(url)
            playLoop()
        }
    }
}

// MARK: - Main Window UI

struct DropView: View {
    @EnvironmentObject var looper: LoopEngine
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 16) {
            // File name
            Text(looper.loadedName)
                .font(.title3).bold()
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal)

            // Sample rate
            if let sampleRate = looper.sampleRate {
                Text("\(Int(sampleRate)) Hz")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            // Play/Stop + Open
            HStack(spacing: 12) {
                Button(looper.isPlaying ? "Stop" : "Play") { looper.toggle() }
                    .keyboardShortcut(.space, modifiers: [])
                Button("Open…") { looper.openFileAndPlay() }
                    .keyboardShortcut("o", modifiers: [.command])
            }

            // Gain slider — compact
            HStack(spacing: 8) {
                Text("Gain").font(.caption).foregroundStyle(.secondary)
                Slider(value: $looper.gainPercent,
                       in: AudioConstants.minGainPercent...AudioConstants.maxGainPercent,
                       step: 1)
                    .frame(width: 160)
                Text("\(Int(looper.gainPercent))%")
                    .font(.caption).monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
            }
            .onTapGesture(count: 2) {
                looper.gainPercent = AudioConstants.defaultGainPercent
            }
        }
        .padding(24)
        .frame(width: 380, height: 180)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isTargeted ? Color.accentColor.opacity(0.1) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isTargeted ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: 2)
                .padding(8)
        )
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            guard let p = providers.first else { return false }
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    looper.loadFile(url)
                    looper.playLoop()
                }
            }
            return true
        }
    }
}

// MARK: - Menu-Bar Mini Player

struct MenuBarMiniPlayer: View {
    @EnvironmentObject var looper: LoopEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("JustLoop")
                .font(.headline)

            Text(looper.loadedName)
                .font(.caption)
                .lineLimit(2)

            if let sampleRate = looper.sampleRate {
                Text("\(Int(sampleRate)) Hz")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            HStack {
                Button(looper.isPlaying ? "Stop" : "Play") { looper.toggle() }
                Spacer()
                Button("Open…") { looper.openFileAndPlay() }
            }

            HStack(spacing: 8) {
                Text("Gain").font(.caption2).foregroundStyle(.secondary)
                Slider(value: $looper.gainPercent,
                       in: AudioConstants.minGainPercent...AudioConstants.maxGainPercent,
                       step: 1)
                Text("\(Int(looper.gainPercent))%")
                    .font(.caption2).monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
            }
        }
        .padding(12)
        .frame(width: 280)
    }
}

// MARK: - App / Delegate

@main
struct JustLoopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var looper = LoopEngine()

    var body: some Scene {
        WindowGroup {
            DropView().environmentObject(looper)
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .appInfo) { }
        }

        MenuBarExtra("JustLoop", systemImage: "waveform") {
            MenuBarMiniPlayer().environmentObject(looper)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var sharedLooper: LoopEngine?

    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        guard let looper = Self.sharedLooper else { return false }
        let url = URL(fileURLWithPath: filename)
        Task { @MainActor in
            looper.loadFile(url)
            looper.playLoop()
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let looper = Self.sharedLooper, let url = urls.first else { return }
        Task { @MainActor in
            looper.loadFile(url)
            looper.playLoop()
        }
    }
}
