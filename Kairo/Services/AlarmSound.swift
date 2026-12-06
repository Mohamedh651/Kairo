import Foundation
import AVFoundation
import MediaPlayer
import UIKit

/// Layer 1 of the alarm: a loud in-app alarm. While armed it plays silence so
/// iOS keeps Kairo running in the background (the same approach Alarmy uses).
@MainActor
final class AlarmSound {
    static let shared = AlarmSound()

    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode?
    private let player = AVAudioPlayerNode()
    private var playerAttached = false
    private let state = ToneState()
    private(set) var isArmed = false
    private(set) var isRinging = false
    private var volumeTimer: Timer?
    private var previewTask: Task<Void, Never>?

    private init() {
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            MainActor.assumeIsolated { self?.restartIfNeeded() }
        }
    }

    /// Keep the app alive quietly until a block starts.
    func arm() {
        guard !isArmed else { return }
        isArmed = true
        configureSession(ringing: false)
        startEngine()
    }

    func disarm() {
        guard isArmed, !isRinging else { return }
        isArmed = false
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func ring() {
        guard !isRinging else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-silent") { isRinging = true; return }
        #endif
        previewTask?.cancel()
        isRinging = true
        isArmed = true
        configureSession(ringing: true)
        startEngine()
        startTone(AlarmTones.shared.selected)
        maxVolume()
        volumeTimer?.invalidate()
        volumeTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { AlarmSound.shared.maxVolume() }
        }
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }

    func stopRinging() {
        guard isRinging else { return }
        isRinging = false
        stopTone()
        volumeTimer?.invalidate()
        volumeTimer = nil
        configureSession(ringing: false)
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
        if isArmed { configureSession(ringing: false) } else { engine.stop() }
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
        guard isArmed else { return }
        configureSession(ringing: isRinging)
        if !engine.isRunning { try? engine.start() }
        if isRinging && AlarmTones.shared.selected == .custom && playerAttached { player.play() }
    }

    fileprivate func maxVolume() {
        let view = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 1, height: 1))
        if let window = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first {
            window.addSubview(view)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                if let slider = view.subviews.compactMap({ $0 as? UISlider }).first {
                    slider.setValue(1, animated: false)
                    slider.sendActions(for: .valueChanged)
                }
                view.removeFromSuperview()
            }
        }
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
