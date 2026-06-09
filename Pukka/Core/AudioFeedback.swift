import Foundation
import AVFoundation

// AudioFeedback synthesizes short musical tones on demand — no asset files,
// no bundled .wav/.caf, no loading delay. We use AVAudioEngine with a single
// AVAudioSourceNode that reads from a small ring of currently-active "voices"
// (each voice = frequency + envelope). When a verdict fires we schedule a
// quick chord and let the envelope take care of the fade.
//
// Why this instead of AudioServicesPlaySystemSound?
//   - Zero perceived latency. First call warms the engine; subsequent calls
//     start sound on the next audio buffer (~5ms).
//   - Precise control over pitch/duration so we can shape the feedback to
//     match the brand feel (major third for genuine = bright; minor third
//     for counterfeit = subtly wrong but not alarming).
//   - One file, no asset management.
final class AudioFeedback {

    static let shared = AudioFeedback()

    private let engine = AVAudioEngine()
    private let mixer = AVAudioMixerNode()
    private let sampleRate: Double = 44_100

    // Active tones. Each tick of the source node writes the sum of all active
    // voices into the output buffer. Voices age out when their envelope ends.
    private var voices: [Voice] = []
    private let voicesLock = NSLock()

    private lazy var sourceNode: AVAudioSourceNode = {
        AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let ablPointer = UnsafeMutableAudioBufferListPointer(audioBufferList)
            self.voicesLock.lock()
            defer { self.voicesLock.unlock() }

            for buffer in ablPointer {
                let ptr = buffer.mData?.assumingMemoryBound(to: Float.self)
                guard let ptr else { continue }
                for frame in 0..<Int(frameCount) {
                    var sample: Float = 0
                    for i in 0..<self.voices.count {
                        sample += self.voices[i].nextSample(sampleRate: self.sampleRate)
                    }
                    ptr[frame] = sample * 0.5 // headroom
                }
            }
            // Clean up finished voices
            self.voices.removeAll { $0.finished }
            return noErr
        }
    }()

    private init() {
        configureSession()
        setupEngine()
    }

    private func configureSession() {
        // Use .ambient so we never interrupt the user's music. Pukka's sounds
        // are feedback, not content — they should mix, not take over.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
    }

    private func setupEngine() {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        engine.attach(sourceNode)
        engine.attach(mixer)
        engine.connect(sourceNode, to: mixer, format: format)
        engine.connect(mixer, to: engine.mainMixerNode, format: format)
        do { try engine.start() } catch { /* audio is decorative */ }
    }

    // MARK: - Public

    /// Ascending major third (C5 → E5). Bright, confirming. Used on genuine verdict.
    func playGenuine() {
        schedule(frequency: 523.25, duration: 0.35, attack: 0.005, release: 0.25, delay: 0.00)
        schedule(frequency: 659.25, duration: 0.45, attack: 0.005, release: 0.35, delay: 0.12)
        schedule(frequency: 783.99, duration: 0.55, attack: 0.005, release: 0.45, delay: 0.24) // G5 for fifth
    }

    /// Descending minor third (E4 → C4). Warm but unambiguously wrong. Used on counterfeit.
    func playCounterfeit() {
        schedule(frequency: 329.63, duration: 0.35, attack: 0.01, release: 0.25, delay: 0.00)
        schedule(frequency: 261.63, duration: 0.55, attack: 0.01, release: 0.45, delay: 0.18)
    }

    /// Soft, muted tone for inconclusive.
    func playInconclusive() {
        schedule(frequency: 440.00, duration: 0.30, attack: 0.02, release: 0.25, delay: 0.00)
    }

    /// Quick shutter-style click. Used when the Pi confirms a frame was captured.
    func playCapture() {
        schedule(frequency: 1200, duration: 0.06, attack: 0.001, release: 0.05, delay: 0.00)
    }

    /// Neutral ping for minor state changes. Used when entering the authenticating phase.
    func playTransition() {
        schedule(frequency: 880, duration: 0.15, attack: 0.005, release: 0.12, delay: 0.00)
    }

    // MARK: - Voice scheduling

    private func schedule(frequency: Double, duration: Double, attack: Double, release: Double, delay: Double) {
        // Dispatch to avoid holding the lock on the caller's thread
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            let voice = Voice(
                frequency: frequency,
                duration: duration,
                attack: attack,
                release: release
            )
            self.voicesLock.lock()
            self.voices.append(voice)
            self.voicesLock.unlock()
        }
    }
}

// A single synthesized voice: sine wave at a frequency with an AR envelope
// (attack and release; sustain is whatever time is left). `nextSample` is
// called once per output frame from the audio thread, so it must be fast and
// non-blocking — just math on stored doubles.
private final class Voice {
    let frequency: Double
    let duration: Double
    let attack: Double
    let release: Double

    private var phase: Double = 0
    private var elapsed: Double = 0
    private(set) var finished = false

    init(frequency: Double, duration: Double, attack: Double, release: Double) {
        self.frequency = frequency
        self.duration = duration
        self.attack = attack
        self.release = release
    }

    func nextSample(sampleRate: Double) -> Float {
        if finished { return 0 }

        let step = 2.0 * .pi * frequency / sampleRate
        let sample = sin(phase)
        phase += step
        if phase > 2.0 * .pi { phase -= 2.0 * .pi }

        // Envelope
        let envelope: Double
        if elapsed < attack {
            envelope = elapsed / attack
        } else if elapsed > duration - release {
            let r = max(0, duration - elapsed) / release
            envelope = r
        } else {
            envelope = 1.0
        }

        elapsed += 1.0 / sampleRate
        if elapsed >= duration {
            finished = true
        }
        return Float(sample * envelope * 0.35)
    }
}
