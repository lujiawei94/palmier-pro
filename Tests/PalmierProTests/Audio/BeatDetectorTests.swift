import AVFoundation
import Testing
@testable import PalmierPro

// Serialized: concurrent Core ML model loads segfault on virtualized CI runners.
@Suite(.serialized)
struct BeatDetectorTests {
    /// 120 BPM click track, accented downbeats every 4 beats — same signal the
    /// Python conversion was validated against.
    private static func writeClickTrack(duration: Double, bpm: Double = 120) throws -> URL {
        let sr = 22050.0
        let n = Int(duration * sr)
        var x = [Float](repeating: 0, count: n)
        let beat = 60.0 / bpm
        var t = 0.0
        var index = 0
        while t < duration {
            let start = Int(t * sr)
            let isDown = index % 4 == 0
            let freq = isDown ? 1500.0 : 1000.0
            let amp: Float = isDown ? 1.0 : 0.6
            for i in 0..<Int(0.05 * sr) where start + i < n {
                let env = Float(exp(-Double(i) / (0.01 * sr)))
                x[start + i] += amp * env * Float(sin(2 * .pi * freq * Double(i) / sr))
            }
            t += beat
            index += 1
        }
        let peak = x.map(abs).max() ?? 1
        x = x.map { $0 / peak * 0.9 }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("beat-test-\(UUID().uuidString).wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        buffer.frameLength = AVAudioFrameCount(n)
        x.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: n) }
        try file.write(from: buffer)
        return url
    }

    private static func writeGrooveTrack(duration: Double, bpm: Double = 110) throws -> URL {
        let sr = 22050.0
        let n = Int(duration * sr)
        var x = [Float](repeating: 0, count: n)
        let beat = 60.0 / bpm
        var noiseState: UInt64 = 42

        func noise() -> Float {
            noiseState = noiseState &* 6364136223846793005 &+ 1442695040888963407
            return Float(Double(noiseState >> 11) / Double(1 << 53) * 2 - 1)
        }

        func add(_ start: Double, count: Int, sample: (Int) -> Float) {
            let offset = Int(start * sr)
            guard offset < n else { return }
            for i in 0..<min(count, n - offset) {
                x[offset + i] += sample(i)
            }
        }

        var t = 0.0
        var index = 0
        while t < duration {
            add(t, count: Int(0.22 * sr)) { i in
                let seconds = Double(i) / sr
                let frequency = 70 - 35 * seconds / 0.22
                return Float(sin(2 * .pi * frequency * seconds) * exp(-seconds * 18) * 0.9)
            }
            if index % 4 == 1 || index % 4 == 3 {
                add(t, count: Int(0.16 * sr)) { i in
                    let seconds = Double(i) / sr
                    return noise() * Float(exp(-seconds * 25) * 0.32)
                }
            }
            for offset in [0.0, beat / 2] {
                add(t + offset, count: Int(0.045 * sr)) { i in
                    let seconds = Double(i) / sr
                    return noise() * Float(exp(-seconds * 70) * 0.10)
                }
            }
            let bassFrequency = [55.0, 65.4, 73.4, 65.4][index % 4]
            add(t, count: Int(beat * 0.9 * sr)) { i in
                let seconds = Double(i) / sr
                let attack = min(1, seconds * 30)
                return Float(sin(2 * .pi * bassFrequency * seconds) * attack * exp(-seconds * 2.2) * 0.16)
            }
            t += beat
            index += 1
        }

        let peak = x.map(abs).max() ?? 1
        x = x.map { $0 / peak * 0.9 }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("beat-groove-test-\(UUID().uuidString).wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        buffer.frameLength = AVAudioFrameCount(n)
        x.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: n) }
        try file.write(from: buffer)
        return url
    }

    @Test func clickTrackBeatsAndBPM() async throws {
        let url = try Self.writeClickTrack(duration: 8)
        defer { try? FileManager.default.removeItem(at: url) }

        let detector = try BeatDetector(computeUnits: .cpuOnly)
        let result = try await detector.detect(in: url)

        // 16 ground-truth beats at 0, 0.5, ... 7.5s; model may add/miss one at the edges.
        #expect(result.beats.count >= 14 && result.beats.count <= 18)
        #expect(abs(result.bpm - 120) < 1)

        // Every ground-truth beat within 40ms (2 frames) of a detection.
        let groundTruth = stride(from: 0.5, through: 7.0, by: 0.5)
        for gt in groundTruth {
            let nearest = result.beats.min(by: { abs($0 - gt) < abs($1 - gt) })!
            #expect(abs(nearest - gt) < 0.04, "beat at \(gt)s detected at \(nearest)s")
        }
    }

    @Test func longerThanOneChunkStitches() async throws {
        // 35s > one 30s chunk — exercises the border-overlap stitcher.
        let url = try Self.writeClickTrack(duration: 35)
        defer { try? FileManager.default.removeItem(at: url) }

        let detector = try BeatDetector(computeUnits: .cpuOnly)
        let result = try await detector.detect(in: url)

        #expect(abs(result.bpm - 120) < 1)
        // ~70 beats; no dropouts at the chunk seam (29-31s region must have beats).
        #expect(result.beats.count >= 66)
        let seam = result.beats.filter { $0 > 28.9 && $0 < 31.1 }
        #expect(seam.count >= 3, "beats missing around chunk seam: \(seam)")
    }

    @Test func representativeMusicUsesAccurateDefaultComputePath() async throws {
        let url = try Self.writeGrooveTrack(duration: 20)
        defer { try? FileManager.default.removeItem(at: url) }

        let detector = try BeatDetector()
        let result = try await detector.detect(in: url)

        #expect(result.beats.count >= 34 && result.beats.count <= 40)
        #expect(abs(result.bpm - 110) < 3)
    }

    @Test func cachedAnalysisIgnoresResultsFromPreviousComputePath() async throws {
        let sourceURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("beat-cache-source-\(UUID().uuidString).wav")
        try Data([0]).write(to: sourceURL)
        defer { try? FileManager.default.removeItem(at: sourceURL) }

        let mediaRef = "beat-cache-test-\(UUID().uuidString)"
        let fileTag = DiskCache.sizeMtimeTag(for: sourceURL)
        let legacyURL = BeatDetector.cache.directory
            .appendingPathComponent("\(mediaRef)_\(fileTag)_beats.json")
        let stale = BeatAnalysis(bpm: 33, beats: [1], downbeats: [])
        try JSONEncoder().encode(stale).write(to: legacyURL)
        defer { try? FileManager.default.removeItem(at: legacyURL) }

        let cached = await BeatDetector.cachedAnalysis(for: sourceURL, mediaRef: mediaRef)

        #expect(cached == nil)
    }

    @Test func closeBeatPeaksCollapseToTheStrongerCandidate() {
        var logits = [Float](repeating: -10, count: 30)
        logits[10] = 1
        logits[12] = 3
        logits[20] = 2

        let beats = BeatDetector.pickPeaks(logits)

        #expect(beats == [0.24, 0.4])
    }

    @Test func downbeatsReplaceNearbyBeatsAndRemainCutAnchors() {
        let analysis = BeatDetector.reconcile(
            beats: [0.98, 1.42, 2.0],
            downbeats: [1.02, 3.0]
        )

        #expect(analysis.beats == [1.02, 1.42, 2.0, 3.0])
        #expect(analysis.downbeats == [1.02, 3.0])
        #expect(analysis.downbeats.allSatisfy(analysis.beats.contains))
    }
}
