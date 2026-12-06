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
    private let state = ToneState()
    private(set) var isArmed = false
    private(set) var isRinging = false
    private var volumeTimer: Timer?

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
        isRinging = true
        isArmed = true
        configureSession(ringing: true)
        state.setRinging(true)
        startEngine()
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
        state.setRinging(false)
        volumeTimer?.invalidate()
        volumeTimer = nil
        configureSession(ringing: false)
    }

    // MARK: private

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

/// Audio-thread state: a two-tone beeping pattern, or silence.
nonisolated final class ToneState: @unchecked Sendable {
    private let lock = NSLock()
    private var ringing = false
    private var phase: Double = 0
    private var t: Double = 0

    func setRinging(_ on: Bool) {
        lock.lock(); ringing = on; lock.unlock()
    }

    func render(frames: Int, sampleRate: Double, buffers: UnsafeMutableAudioBufferListPointer) {
        lock.lock(); let on = ringing; lock.unlock()
        for buffer in buffers {
            guard let ptr = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for i in 0..<frames {
                var sample: Float = 0
                if on {
                    // 4 beeps per second for 1s, then 0.5s pause
                    let cycle = t.truncatingRemainder(dividingBy: 1.5)
                    let beepOn = cycle < 1.0 && cycle.truncatingRemainder(dividingBy: 0.25) < 0.15
                    let freq = cycle.truncatingRemainder(dividingBy: 0.5) < 0.25 ? 1046.5 : 1318.5
                    phase += 2 * .pi * freq / sampleRate
                    if phase > 2 * .pi { phase -= 2 * .pi }
                    sample = beepOn ? Float(sin(phase)) * 0.9 : 0
                }
                ptr[i] = sample
                t += 1 / sampleRate
            }
        }
    }
}
