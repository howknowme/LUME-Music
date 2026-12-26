import Accelerate
import AVFoundation
import Observation

/// Real FFT of the output signal. The tap exists only while a visualizer is on screen.
@MainActor @Observable
final class SpectrumAnalyzer {
    nonisolated static let bandCount = 32
    private(set) var bands = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
    @ObservationIgnored private weak var node: AVAudioNode?

    func start(on node: AVAudioNode) {
        guard self.node == nil else { return }
        self.node = node
        Self.install(on: node) { [weak self] values in
            Task { @MainActor in self?.apply(values) }
        }
    }

    func stop() {
        node?.removeTap(onBus: 0)
        node = nil
        bands = [Float](repeating: 0, count: Self.bandCount)
    }

    private func apply(_ values: [Float]) {
        guard node != nil else { return }
        // Fast attack, slow release.
        bands = zip(bands, values).map { old, new in new > old ? new : old * 0.82 + new * 0.18 }
    }

    /// Nonisolated so the tap block is not tied to the main actor.
    private nonisolated static func install(on node: AVAudioNode, deliver: @escaping @Sendable ([Float]) -> Void) {
        let size = 1024
        let log2n = vDSP_Length(10)
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else { return }
        let box = FFTSetupBox(setup: setup)
        node.installTap(onBus: 0, bufferSize: AVAudioFrameCount(size), format: nil) { buffer, _ in
            guard let samples = buffer.floatChannelData?[0], Int(buffer.frameLength) >= size else { return }
            var window = [Float](repeating: 0, count: size)
            vDSP_hann_window(&window, vDSP_Length(size), Int32(vDSP_HANN_NORM))
            var input = [Float](repeating: 0, count: size)
            vDSP_vmul(samples, 1, window, 1, &input, 1, vDSP_Length(size))
            var real = [Float](repeating: 0, count: size / 2)
            var imaginary = [Float](repeating: 0, count: size / 2)
            var magnitudes = [Float](repeating: 0, count: size / 2)
            real.withUnsafeMutableBufferPointer { r in
                imaginary.withUnsafeMutableBufferPointer { i in
                    var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                    input.withUnsafeBytes { raw in
                        vDSP_ctoz(raw.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(size / 2))
                    }
                    vDSP_fft_zrip(box.setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    vDSP_zvabs(&split, 1, &magnitudes, 1, vDSP_Length(size / 2))
                }
            }
            // Logarithmically spaced bands, converted to 0...1 over a 60 dB range.
            var values = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
            let top = Float(size / 2 - 1)
            for band in 0..<SpectrumAnalyzer.bandCount {
                let low = Int(pow(top, Float(band) / Float(SpectrumAnalyzer.bandCount)))
                let high = max(low + 1, Int(pow(top, Float(band + 1) / Float(SpectrumAnalyzer.bandCount))))
                let peak = magnitudes[low..<min(high, size / 2)].max() ?? 0
                let decibels = 20 * log10(max(peak / Float(size), 0.000001))
                values[band] = min(max((decibels + 60) / 60, 0), 1)
            }
            deliver(values)
        }
    }
}

private final class FFTSetupBox: @unchecked Sendable {
    let setup: FFTSetup
    init(setup: FFTSetup) { self.setup = setup }
    deinit { vDSP_destroy_fftsetup(setup) }
}
