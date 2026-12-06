import Foundation
import AVFoundation
import UIKit

/// Layer 1 of the alarm: the in-app alarm that rings while Lumro is open.
/// It doesn't keep the app alive or change the volume; the AlarmKit system
/// alarm and notifications cover the times Lumro isn't open.
@MainActor
final class AlarmSound {
    static let shared = AlarmSound()

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private let player = AVAudioPlayerNode()
    private var playerAttached = false
    private let state = ToneState()
    private(set) var isRinging = false
    private var previewTask: Task<Void, Never>?

    private init() {
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            MainActor.assumeIsolated { self?.restartIfNeeded() }
        }
    }

    func ring() {
        guard !isRinging else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-silent") { isRinging = true; return }
        #endif
        previewTask?.cancel()
        isRinging = true
        configureSession(ringing: true)
        startEngine()
        startTone(AlarmTones.shared.selected)
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }

    func stopRinging() {
        guard isRinging else { return }
        isRinging = false
        stopTone()
        endSession()
    }

    /// Plays a tone for a few seconds at the current volume.
    func preview(_ tone: AlarmTone, seconds: Double = 4) {
        guard !isRinging else { return }
        previewTask?.cancel()
        configureSession(ringing: true)
        startEngine()
        startTone(tone)
        previewTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self.endPreview()
        }
    }

    func endPreview() {
        previewTask?.cancel()
        previewTask = nil
        guard !isRinging else { return }
        stopTone()
        endSession()
    }

    // MARK: private

    private func startTone(_ tone: AlarmTone) {
        stopTone()
        if tone == .custom, let buffer = loadCustom() {
            attachPlayer(format: buffer.format)
            player.scheduleBuffer(buffer, at: nil, options: .loops)
            player.play()
        } else {
            state.start(tone == .custom ? .beep : tone)
        }
    }

    private func stopTone() {
        state.stop()
        if playerAttached { player.stop() }
    }

    private func loadCustom() -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: AlarmTones.customFullURL),
              let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buf)) != nil else { return nil }
        return buf
    }

    private func attachPlayer(format: AVAudioFormat) {
        if !playerAttached {
            engine.attach(player)
            playerAttached = true
        }
        engine.disconnectNodeOutput(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        if !engine.isRunning { try? engine.start() }
    }

    private func configureSession(ringing: Bool) {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: ringing ? [] : [.mixWithOthers])
        try? s.setActive(true)
    }

    /// Stops audio and lets other apps' sound resume.
    private func endSession() {
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startEngine() {
        if source == nil {
            let format = engine.outputNode.inputFormat(forBus: 0)
            let sr = format.sampleRate > 0 ? format.sampleRate : 44_100
            let mono = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
            let st = state
            let node = AVAudioSourceNode(format: mono) { _, _, frameCount, abl in
                st.render(frames: Int(frameCount), sampleRate: sr, buffers: UnsafeMutableAudioBufferListPointer(abl))
                return noErr
            }
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: mono)
            source = node
        }
        if !engine.isRunning { try? engine.start() }
    }

    private func restartIfNeeded() {
        guard isRinging else { return }
        configureSession(ringing: isRinging)
        if !engine.isRunning { try? engine.start() }
        if isRinging && AlarmTones.shared.selected == .custom && playerAttached { player.play() }
    }
}

/// Audio-thread state: the chosen built-in tone, or silence.
nonisolated final class ToneState: @unchecked Sendable {
    private let lock = NSLock()
    private var tone: AlarmTone?
    private let synth = ToneSynth()

    func start(_ t: AlarmTone) {
        lock.lock(); synth.reset(); tone = t; lock.unlock()
    }

    func stop() {
        lock.lock(); tone = nil; lock.unlock()
    }

    func render(frames: Int, sampleRate: Double, buffers: UnsafeMutableAudioBufferListPointer) {
        lock.lock(); defer { lock.unlock() }
        for buffer in buffers {
            guard let ptr = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            if let tone {
                synth.render(tone: tone, frames: frames, sampleRate: sampleRate, into: ptr)
            } else {
                ptr.update(repeating: 0, count: frames)
            }
        }
    }
}
