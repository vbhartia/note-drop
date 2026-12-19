import AVFoundation
import Accelerate

/// Listens to the microphone and, about 60 times a second, measures the pitch, how pure it is,
/// and how loud the last 20 ms were. The game page decides what counts as a note
/// (same rules as the web version), so detection behaves the same everywhere.
final class PitchEngine {
    var onFrames: (([[Float]]) -> Void)?

    private let engine = AVAudioEngine()
    private let windowSize = 2048
    private var ring = [Float](repeating: 0, count: 2048)
    private var linear = [Float](repeating: 0, count: 2048)
    private var writeIndex = 0
    private var sinceHop = 0
    private var wanted = false

    // Must match FMIN / FMAX in index.html.
    private let minHz: Float = 240
    private let maxHz: Float = 1100

    /// Turned on by the page while the backing band plays: cuts everything below the piano's
    /// range (two 240 Hz high-pass stages) so the band's low chords don't drown out the notes.
    var highPass = false
    private var hp: (b0: Float, b1: Float, b2: Float, a1: Float, a2: Float) = (1, 0, 0, 0, 0)
    private var hpState = [Float](repeating: 0, count: 8)

    private func setupHighPass(sampleRate: Float) {
        let w = 2 * Float.pi * 240 / sampleRate
        let alpha = sin(w) / (2 * 0.707)
        let c = cos(w)
        let a0 = 1 + alpha
        hp = ((1 + c) / 2 / a0, -(1 + c) / a0, (1 + c) / 2 / a0, -2 * c / a0, (1 - alpha) / a0)
        hpState = [Float](repeating: 0, count: 8)
    }

    private func filtered(_ x: Float) -> Float {
        var v = x
        for stage in 0..<2 {
            let o = stage * 4
            let y = hp.b0 * v + hp.b1 * hpState[o] + hp.b2 * hpState[o + 1] - hp.a1 * hpState[o + 2] - hp.a2 * hpState[o + 3]
            hpState[o + 1] = hpState[o]
            hpState[o] = v
            hpState[o + 3] = hpState[o + 2]
            hpState[o + 2] = y
            v = y
        }
        return v
    }

    func start(_ done: @escaping (String) -> Void) {
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async {
                guard granted else { done("denied"); return }
                do {
                    try self.begin()
                    self.wanted = true
                    done("on")
                } catch {
                    print("Mic start error: \(error)")
                    done("error")
                }
            }
        }
    }

    func stop() {
        wanted = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        AudioSessionSetup.configure(recording: false)
    }

    /// iOS stops the engine when the app goes to the background; pick up again on return.
    func resumeIfNeeded() {
        guard wanted, !engine.isRunning else { return }
        try? begin()
    }

    private func begin() throws {
        AudioSessionSetup.configure(recording: true)
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw NSError(domain: "NoteDrop", code: 1, userInfo: [NSLocalizedDescriptionKey: "No microphone input"])
        }
        let sampleRate = Float(format.sampleRate)
        let hop = max(256, Int(sampleRate / 60))
        setupHighPass(sampleRate: sampleRate)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self, let samples = buffer.floatChannelData?[0] else { return }
            var frames: [[Float]] = []
            for i in 0..<Int(buffer.frameLength) {
                self.ring[self.writeIndex] = self.highPass ? self.filtered(samples[i]) : samples[i]
                self.writeIndex = (self.writeIndex + 1) % self.windowSize
                self.sinceHop += 1
                if self.sinceHop >= hop {
                    self.sinceHop = 0
                    frames.append(self.analyze(sampleRate: sampleRate))
                }
            }
            if !frames.isEmpty { self.onFrames?(frames) }
        }
        engine.prepare()
        try engine.start()
    }

    /// Returns [pitch in Hz (-1 if none), clarity 0...1, loudness of the last 1024 samples].
    private func analyze(sampleRate: Float) -> [Float] {
        let n = windowSize
        // Unroll the ring buffer, oldest sample first.
        for i in 0..<n { linear[i] = ring[(writeIndex + i) % n] }

        var level: Float = 0
        linear.withUnsafeBufferPointer { p in
            vDSP_rmsqv(p.baseAddress! + (n - 1024), 1, &level, vDSP_Length(1024))
        }
        var full: Float = 0
        vDSP_rmsqv(linear, 1, &full, vDSP_Length(n))
        if full < 0.002 { return [-1, 0, level] }

        let lo = Int(sampleRate / maxHz)
        let hi = min(Int((sampleRate / minHz).rounded(.up)) + 2, n / 2)
        let m = n - hi
        var c = [Float](repeating: 0, count: hi + 1)
        linear.withUnsafeBufferPointer { p in
            let base = p.baseAddress!
            for lag in 0...hi {
                var s: Float = 0
                vDSP_dotpr(base, 1, base + lag, 1, &s, vDSP_Length(m))
                c[lag] = s
            }
        }
        // Skip the first dip, then take the strongest repeat in the piano's range.
        var d = 1
        while d < hi && c[d] > c[d + 1] { d += 1 }
        var best: Float = -1
        var p = -1
        var i = max(d, lo)
        while i < hi {
            if c[i] > best { best = c[i]; p = i }
            i += 1
        }
        if p < 1 || p >= hi || c[0] <= 0 { return [-1, 0, level] }
        let clarity = c[p] / c[0]
        let a = (c[p - 1] + c[p + 1] - 2 * c[p]) / 2
        let b = (c[p + 1] - c[p - 1]) / 2
        let period = a != 0 ? Float(p) - b / (2 * a) : Float(p)
        return [sampleRate / period, clarity, level]
    }
}
