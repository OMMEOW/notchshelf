import Foundation
import ScreenCaptureKit
import CoreMedia
import Accelerate

/// Taps system audio output (ScreenCaptureKit, needs Screen Recording permission) and reports 4 band levels 0...1.
final class AudioMeter: NSObject, SCStreamOutput {
    var onLevels: (([Double]) -> Void)?
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "audiometer")
    private let n = 1024, log2n = vDSP_Length(10)
    private let fft: FFTSetup
    private var window: [Float]
    private var buf: [Float] = []
    private var smooth = [Float](repeating: 0, count: 4)
    private var ref = [Float](repeating: 1e-6, count: 4)
    private var lastSend = Date.distantPast
    private var starting = false, asked = false
    var active: Bool { stream != nil }
    // bin = freq / 43 Hz at 44.1 kHz: bass, low-mid, high-mid, treble
    private let bands = [(1, 6), (6, 24), (24, 94), (94, 300)]

    override init() {
        fft = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = [Float](repeating: 0, count: n)
        vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_NORM))
        super.init()
    }

    func start() {
        guard stream == nil, !starting else { return }
        guard CGPreflightScreenCaptureAccess() else { // ask once; the model retries while music plays, so it starts as soon as you allow it
            if !asked { asked = true; CGRequestScreenCaptureAccess() }
            return
        }
        starting = true
        Task {
            defer { starting = false }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let display = content.displays.first else { return }
                let cfg = SCStreamConfiguration()
                cfg.capturesAudio = true; cfg.excludesCurrentProcessAudio = true
                cfg.sampleRate = 44100; cfg.channelCount = 1
                cfg.width = 2; cfg.height = 2; cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1) // video is unused
                let s = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: cfg, delegate: nil)
                try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
                try await s.startCapture()
                stream = s
            } catch { NSLog("AudioMeter: \(error.localizedDescription) (grant Screen Recording to the app that launched NotchShelf)") }
        }
    }

    func stop() {
        let s = stream; stream = nil
        Task { try? await s?.stopCapture() }
        buf.removeAll(); smooth = [0, 0, 0, 0]
        onLevels?([0, 0, 0, 0])
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sb.isValid else { return }
        var abl = AudioBufferList(); var block: CMBlockBuffer?
        let st = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sb, bufferListSizeNeededOut: nil, bufferListOut: &abl,
            bufferListSize: MemoryLayout<AudioBufferList>.size, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment, blockBufferOut: &block)
        guard st == noErr, let p = abl.mBuffers.mData else { return }
        let count = Int(abl.mBuffers.mDataByteSize) / MemoryLayout<Float>.size
        buf.append(contentsOf: UnsafeBufferPointer(start: p.assumingMemoryBound(to: Float.self), count: count))
        while buf.count >= n { analyze(Array(buf.prefix(n))); buf.removeFirst(n / 2) } // 50% overlap
        if buf.count > n * 4 { buf.removeFirst(buf.count - n) } // never let latency build up
    }

    private func analyze(_ x: [Float]) {
        var w = [Float](repeating: 0, count: n)
        vDSP_vmul(x, 1, window, 1, &w, 1, vDSP_Length(n))
        var re = [Float](repeating: 0, count: n / 2), im = re
        var mags = [Float](repeating: 0, count: n / 2)
        re.withUnsafeMutableBufferPointer { rp in
            im.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                w.withUnsafeBufferPointer {
                    $0.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2)) }
                }
                vDSP_fft_zrip(fft, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(n / 2))
            }
        }
        var out = [Double](repeating: 0, count: 4)
        for (i, b) in bands.enumerated() {
            let e = sqrt(mags[b.0..<b.1].reduce(0, +) / Float(b.1 - b.0))          // band amplitude
            ref[i] = max(ref[i] * 0.9985, e)                                        // slow auto-gain per band
            let target = e < 1e-4 ? 0 : min(pow(e / ref[i], 1.4), 1)               // quiet passages stay low
            smooth[i] += (target - smooth[i]) * (target > smooth[i] ? 0.7 : 0.25) // fast attack, softer release
            out[i] = Double(smooth[i])
        }
        guard Date().timeIntervalSince(lastSend) > 0.03 else { return }
        lastSend = Date()
        DispatchQueue.main.async { self.onLevels?(out) }
    }
}
