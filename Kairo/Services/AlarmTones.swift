import Foundation
import AVFoundation
import ActivityKit
import UserNotifications

enum AlarmTone: String, CaseIterable, Identifiable {
    case beep, chime, digital, rise, custom

    var id: String { rawValue }
    static var builtIn: [AlarmTone] { [.beep, .chime, .digital, .rise] }

    var name: String {
        switch self {
        case .beep: "Beep"
        case .chime: "Chime"
        case .digital: "Digital"
        case .rise: "Gentle rise"
        case .custom: "Your sound"
        }
    }

    var detail: String {
        switch self {
        case .beep: "Classic two-tone alarm"
        case .chime: "Bell tones, calmer"
        case .digital: "Fast watch-style chirps"
        case .rise: "Starts soft, gets louder over 30 seconds"
        case .custom: ""
        }
    }

    /// Sound file in Library/Sounds, used by AlarmKit and notifications.
    var fileName: String { "kairo_\(rawValue).caf" }
}

/// Picks the alarm sound and makes the files iOS needs for system alarms.
@MainActor
@Observable
final class AlarmTones {
    static let shared = AlarmTones()

    var selected: AlarmTone {
        didSet { UserDefaults.standard.set(selected.rawValue, forKey: "alarmTone") }
    }
    private(set) var customName: String? {
        didSet { UserDefaults.standard.set(customName, forKey: "customToneName") }
    }

    private init() {
        selected = UserDefaults.standard.string(forKey: "alarmTone").flatMap(AlarmTone.init) ?? .beep
        customName = UserDefaults.standard.string(forKey: "customToneName")
        if selected == .custom && !FileManager.default.fileExists(atPath: Self.customFullURL.path) {
            selected = .beep
        }
    }

    // MARK: files

    static var soundsDir: URL {
        let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        return lib.appendingPathComponent("Sounds", isDirectory: true)
    }

    /// The whole custom file, looped by the in-app alarm.
    static var customFullURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("custom_alarm.caf")
    }

    var hasCustom: Bool { customName != nil && FileManager.default.fileExists(atPath: Self.customFullURL.path) }

    /// Writes the built-in tones to Library/Sounds once.
    func prepareBuiltIns() {
        try? FileManager.default.createDirectory(at: Self.soundsDir, withIntermediateDirectories: true)
        for tone in AlarmTone.builtIn {
            let url = Self.soundsDir.appendingPathComponent(tone.fileName)
            guard !FileManager.default.fileExists(atPath: url.path) else { continue }
            try? Self.renderTone(tone, seconds: 20, to: url)
        }
    }

    // MARK: for the 3 alarm layers

    var systemFileName: String? {
        let tone = selected == .custom && !hasCustom ? .beep : selected
        let url = Self.soundsDir.appendingPathComponent(tone.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? tone.fileName : nil
    }

    var alertSound: AlertConfiguration.AlertSound {
        systemFileName.map { .named($0) } ?? .default
    }

    var notificationSound: UNNotificationSound {
        systemFileName.map { UNNotificationSound(named: UNNotificationSoundName($0)) } ?? .default
    }

    // MARK: custom import

    enum ImportError: LocalizedError {
        case unreadable, tooShort
        var errorDescription: String? {
            switch self {
            case .unreadable: "That file couldn't be read as audio. Try an MP3, M4A, WAV, or AIFF."
            case .tooShort: "That sound is too short. Pick something at least 1 second long."
            }
        }
    }

    /// Copies an audio file in as the custom alarm.
    func importCustom(from source: URL) async throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        let full = Self.customFullURL
        let short = Self.soundsDir.appendingPathComponent(AlarmTone.custom.fileName)
        try FileManager.default.createDirectory(at: full.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: Self.soundsDir, withIntermediateDirectories: true)

        try await Task.detached(priority: .userInitiated) {
            // in-app: up to 2 minutes (kept in memory while ringing); system alarms: 29s (iOS max is 30)
            try Self.convert(source, to: full, maxSeconds: 120)
            try Self.convert(source, to: short, maxSeconds: 29)
        }.value

        customName = source.deletingPathExtension().lastPathComponent
        selected = .custom
    }

    func removeCustom() {
        try? FileManager.default.removeItem(at: Self.customFullURL)
        try? FileManager.default.removeItem(at: Self.soundsDir.appendingPathComponent(AlarmTone.custom.fileName))
        customName = nil
        if selected == .custom { selected = .beep }
    }

    // MARK: audio helpers

    /// Converts any readable audio file to 16-bit PCM .caf.
    nonisolated private static func convert(_ src: URL, to dst: URL, maxSeconds: Double) throws {
        guard let input = try? AVAudioFile(forReading: src) else { throw ImportError.unreadable }
        let format = input.processingFormat
        let maxFrames = AVAudioFramePosition(maxSeconds * format.sampleRate)
        let total = min(input.length, maxFrames)
        guard total > AVAudioFramePosition(format.sampleRate) else { throw ImportError.tooShort }

        try? FileManager.default.removeItem(at: dst)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let output = try AVAudioFile(forWriting: dst, settings: settings,
                                     commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        let chunk: AVAudioFrameCount = 8192
        var done: AVAudioFramePosition = 0
        while done < total {
            let n = AVAudioFrameCount(min(AVAudioFramePosition(chunk), total - done))
            guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n) else { throw ImportError.unreadable }
            try input.read(into: buf, frameCount: n)
            if buf.frameLength == 0 { break }
            try output.write(from: buf)
            done += AVAudioFramePosition(buf.frameLength)
        }
    }

    /// Renders a built-in tone to a .caf file.
    nonisolated private static func renderTone(_ tone: AlarmTone, seconds: Double, to url: URL) throws {
        let sr = 44_100.0
        let format = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
        let frames = AVAudioFrameCount(seconds * sr)
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        buf.frameLength = frames
        let synth = ToneSynth()
        synth.render(tone: tone, frames: Int(frames), sampleRate: sr, into: buf.floatChannelData![0])
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sr, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buf)
    }
}

/// Generates the built-in tones, sample by sample.
nonisolated final class ToneSynth {
    private var t: Double = 0
    private var phase: Double = 0
    private var phase2: Double = 0

    func reset() { t = 0; phase = 0; phase2 = 0 }

    func render(tone: AlarmTone, frames: Int, sampleRate sr: Double, into ptr: UnsafeMutablePointer<Float>) {
        for i in 0..<frames {
            ptr[i] = sample(tone, sr)
            t += 1 / sr
        }
    }

    private func osc(_ f: Double, _ sr: Double) -> Double {
        phase += 2 * .pi * f / sr
        if phase > 2 * .pi { phase -= 2 * .pi }
        return sin(phase)
    }

    private func sample(_ tone: AlarmTone, _ sr: Double) -> Float {
        switch tone {
        case .beep, .custom:
            // 4 beeps in 1s, then a 0.5s pause, alternating two notes
            let c = t.truncatingRemainder(dividingBy: 1.5)
            let on = c < 1.0 && c.truncatingRemainder(dividingBy: 0.25) < 0.15
            let f = c.truncatingRemainder(dividingBy: 0.5) < 0.25 ? 1046.5 : 1318.5
            let s = osc(f, sr)
            return on ? Float(s * 0.9) : 0

        case .chime:
            // bell strikes every 1.2s with a soft decay
            let c = t.truncatingRemainder(dividingBy: 1.2)
            let env = exp(-3.2 * c)
            let s = osc(880, sr)
            phase2 += 2 * .pi * 1320 / sr
            if phase2 > 2 * .pi { phase2 -= 2 * .pi }
            return Float((0.65 * s + 0.35 * sin(phase2)) * env * 0.9)

        case .digital:
            // 4 fast chirps, then a pause
            let c = t.truncatingRemainder(dividingBy: 1.0)
            let on = c < 0.48 && c.truncatingRemainder(dividingBy: 0.12) < 0.07
            let s = osc(2048, sr) > 0 ? 1.0 : -1.0
            return on ? Float(s * 0.45) : 0

        case .rise:
            // soft pulses that get louder over 30s
            let level = min(1.0, 0.12 + t / 30.0 * 0.88)
            let c = t.truncatingRemainder(dividingBy: 0.8)
            let env = c < 0.5 ? sin(.pi * c / 0.5) : 0
            let s = osc(659.3, sr)
            return Float(s * env * level * 0.9)
        }
    }
}
