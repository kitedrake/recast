import AVFoundation
import XCTest
@testable import RecastCore

/// Audio Unit hosting, with the effects every Mac has (Apple's).
final class PluginTests: XCTestCase {
    override func setUp() { Fixtures.currentTest = self }

    private static func code(_ text: String) -> UInt32 { text.utf8.reduce(0) { $0 << 8 | UInt32($1) } }

    /// One of Apple's effects with some parameters set, saved the way the app saves them.
    private func apple(_ subtype: String, _ parameters: [AUParameterAddress: AUValue] = [:]) throws -> PluginEffect {
        var effect = try XCTUnwrap(PluginHost.installedEffects().first { $0.manufacturerCode == Self.code("appl") && $0.subtype == Self.code(subtype) })
        let unit = try PluginHost.load(effect)
        for (address, value) in parameters { unit.parameterTree?.parameter(withAddress: address)?.value = value }
        effect.state = PluginHost.state(of: unit)
        return effect
    }

    private func source(_ samples: [[Float]], in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent("source.wav")
        try Fixtures.writePCM(samples, rate: 44100, bits: 32, float: true, to: url)
        return url
    }

    private func floatWAV(_ edit: (inout ConversionSettings) -> Void) -> ConversionSettings {
        Fixtures.settings(.wav) { $0.pcmDepth = .float32; edit(&$0) }
    }

    func testAppleEffectsAreListed() {
        let effects = PluginHost.installedEffects()
        XCTAssertTrue(effects.contains { $0.name == "AUDelay" && $0.manufacturer == "Apple" && $0.codes == "aufx dely appl" }, "\(effects.map(\.title))")
    }

    func testSettingsReachThePlugin() throws {
        let folder = try Fixtures.folder()
        let samples = Fixtures.signal(frames: 44100, channels: 2, rate: 44100)
        let url = try source(samples, in: folder)
        // AUSampleDelay set to 100 samples: a pure delay, so the result can be checked exactly.
        let delay = try apple("sdly", [0: 100])
        let outcome = try Fixtures.convert(url, floatWAV { $0.plugins = [delay] })
        let result = try Fixtures.read(outcome.output).samples
        XCTAssertEqual(result[0].count, samples[0].count)
        for channel in 0..<2 {
            XCTAssertTrue(result[channel].prefix(100).allSatisfy { $0 == 0 })
            XCTAssertEqual(Array(result[channel].dropFirst(100)), Array(samples[channel].dropLast(100)))
        }
    }

    func testLatencyIsTakenOut() throws {
        let folder = try Fixtures.folder()
        // A sweep, not a steady tone, so there's only one way to line it up.
        let samples = Fixtures.signal(frames: 44100, channels: 2, rate: 44100, level: 0.1)
        let url = try source(samples, in: folder)
        // AUPeakLimiter looks 2 ms ahead and says so; far below its threshold it only delays the sound.
        let limiter = try apple("lmtr")
        let outcome = try Fixtures.convert(url, floatWAV { $0.plugins = [limiter] })
        let result = try Fixtures.read(outcome.output).samples
        XCTAssertEqual(result[0].count, samples[0].count)
        let (lag, correlation) = Fixtures.alignment(samples[0], result[0])
        XCTAssertEqual(lag, 0)
        XCTAssertGreaterThan(correlation, 0.9999)
    }

    func testPluginsRunBeforeTrimming() throws {
        let folder = try Fixtures.folder()
        var samples = Fixtures.signal(frames: 44100, channels: 2, rate: 44100)
        samples[0][0] = 0.3
        let url = try source(samples, in: folder)
        // The delay's 1000 silent samples at the start are trimmed away; the end stops at the file's length.
        let delay = try apple("sdly", [0: 1000])
        let outcome = try Fixtures.convert(url, floatWAV { $0.plugins = [delay]; $0.trim = .start })
        let result = try Fixtures.read(outcome.output).samples
        XCTAssertEqual(result[0], Array(samples[0].prefix(44100 - 1000)))
    }

    func testTailsAreCutOrKept() throws {
        let folder = try Fixtures.folder()
        let samples = Fixtures.sine(frequency: 440, frames: 44100, rate: 44100, amplitude: 0.3)
        let url = try source(samples, in: folder)
        // AUDelay: a single echo a quarter second later.
        let echo = try apple("dely", [0: 50, 1: 0.25, 2: 0])
        let cut = try Fixtures.convert(url, floatWAV { $0.plugins = [echo] }, name: "cut")
        XCTAssertEqual(try Fixtures.read(cut.output).samples[0].count, 44100)

        let kept = try Fixtures.convert(url, floatWAV { $0.plugins = [echo]; $0.keepPluginTails = true }, name: "kept")
        let keptLength = try Fixtures.read(kept.output).samples[0].count
        // AUDelay reports exactly its echo time as its tail when there's no feedback.
        XCTAssertGreaterThanOrEqual(keptLength, 44100 + 11025, "the echo plays out")
        XCTAssertTrue(kept.notes.contains { $0.hasPrefix("Kept ") && $0.hasSuffix(" s of effect tails.") }, "\(kept.notes)")

        // With trimming, only the audible part of the tail stays: the echo ends a quarter second after the sound.
        let trimmed = try Fixtures.convert(url, floatWAV { $0.plugins = [echo]; $0.keepPluginTails = true; $0.trim = .end }, name: "trimmed")
        XCTAssertEqual(Double(try Fixtures.read(trimmed.output).samples[0].count), 44100 + 11025, accuracy: 300)
    }

    func testBypassedPluginsAreLeftOut() throws {
        let folder = try Fixtures.folder()
        let samples = Fixtures.signal(frames: 4410, channels: 2, rate: 44100)
        let url = try source(samples, in: folder)
        var delay = try apple("sdly", [0: 100])
        delay.bypassed = true
        var missing = PluginEffect(name: "Nothing", manufacturer: "Nobody",
                                   description: AudioComponentDescription(componentType: Self.code("aufx"), componentSubType: Self.code("zzzz"),
                                                                          componentManufacturer: Self.code("zzzz"), componentFlags: 0, componentFlagsMask: 0))
        missing.bypassed = true
        let outcome = try Fixtures.convert(url, floatWAV { $0.plugins = [delay, missing] })
        XCTAssertEqual(try Fixtures.read(outcome.output).samples, samples)
    }

    func testMissingPluginStopsTheFile() throws {
        let folder = try Fixtures.folder()
        let url = try source(Fixtures.signal(frames: 4410, channels: 2, rate: 44100), in: folder)
        let missing = PluginEffect(name: "Nothing", manufacturer: "Nobody",
                                   description: AudioComponentDescription(componentType: Self.code("aufx"), componentSubType: Self.code("zzzz"),
                                                                          componentManufacturer: Self.code("zzzz"), componentFlags: 0, componentFlagsMask: 0))
        XCTAssertThrowsError(try Fixtures.convert(url, floatWAV { $0.plugins = [missing] })) { error in
            XCTAssertEqual(error as? ConversionError, .plugin("“Nothing” by Nobody isn't installed on this Mac."))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("source-out.wav").path))
    }

    func testThePluginLogSaysWhatEachFileLoaded() throws {
        let folder = try Fixtures.folder()
        let url = try source(Fixtures.signal(frames: 4410, channels: 2, rate: 44100), in: folder)
        let log = PluginLog(systemLog: false)
        var delay = try apple("sdly", [0: 100])
        let limiter = try apple("lmtr")
        var off = try apple("dely")
        off.bypassed = true
        _ = try Fixtures.convert(url, floatWAV { $0.plugins = [delay, off, limiter] }, pluginLog: log)
        let lines = log.entries.map(\.message)
        XCTAssertEqual(lines.count, 2, "one line per plugin that ran, none for the bypassed one: \(lines)")
        for (line, name) in zip(lines, ["AUSampleDelay", "AUPeakLimiter"]) {
            XCTAssertTrue(line.hasPrefix("source.wav: “\(name)” by Apple loaded "), line)
            XCTAssertTrue(line.contains("stereo at 44.1 kHz"), line)
        }
        XCTAssertTrue(lines[1].contains(", delay 88 samples, ") || lines[1].contains(", delay 89 samples, "),
                      "the limiter's look-ahead: \(lines[1])")

        // A missing plugin is logged as the reason the file stopped, with its codes for auval.
        delay.subtype = Self.code("zzzz")
        delay.name = "Nothing"
        XCTAssertThrowsError(try Fixtures.convert(url, floatWAV { $0.plugins = [delay] }, name: "missing", pluginLog: log))
        XCTAssertEqual(log.entries.last?.kind, .error)
        XCTAssertEqual(log.entries.last?.message,
                       "source.wav: “Nothing” by Apple isn't installed on this Mac. (aufx zzzz appl)")
    }

    func testLogLinesSayWhereAPluginRuns() throws {
        let effect = PluginEffect(name: "Space Echo", manufacturer: "Example Audio",
                                  description: AudioComponentDescription(componentType: Self.code("aufx"), componentSubType: Self.code("echo"),
                                                                         componentManufacturer: Self.code("Exmp"), componentFlags: 0, componentFlagsMask: 0))
        let unit = try PluginHost.load(try apple("dely"))
        let own = PluginHost.Loaded(unit: unit, isOutOfProcess: true, inProcessReason: nil, seconds: 0.214)
        XCTAssertEqual(PluginStage.loadedMessage(effect, loaded: own, sampleRate: 48000, channels: 2, latency: 0, tail: 72000),
                       "“Space Echo” by Example Audio loaded in its own process in 0.21 s; stereo at 48 kHz, delay 0 samples, tail 1.5 s")
        let inside = PluginHost.Loaded(unit: unit, isOutOfProcess: false, inProcessReason: "The operation couldn’t be completed.",
                                       seconds: 0.05)
        XCTAssertEqual(PluginStage.loadedMessage(effect, loaded: inside, sampleRate: 44100, channels: 1, latency: 64, tail: 0),
                       "“Space Echo” by Example Audio loaded inside Recast in 0.05 s, as macOS couldn't run it in a process of its "
                       + "own (The operation couldn’t be completed.): if it crashes, so does Recast; mono at 44.1 kHz, delay 64 samples, no tail")

        let effects = [effect, try apple("dely"), try apple("lmtr")]
        XCTAssertEqual(PluginHost.listedMessage(effects, seconds: 0.031), "Read macOS's list of effect Audio Units: 3 from 2 makers in 0.03 s")
    }

    func testPluginSettingsAreStored() throws {
        let delay = try apple("dely", [1: 0.5])
        var settings = Fixtures.settings(.flac) { $0.plugins = [delay]; $0.keepPluginTails = true }
        XCTAssertEqual(ConversionSettings.decode(try JSONEncoder().encode(settings)), settings)
        // The stored state brings the parameter back.
        let unit = try PluginHost.load(delay)
        XCTAssertEqual(try XCTUnwrap(unit.parameterTree?.parameter(withAddress: 1)).value, 0.5, accuracy: 0.0001)
        // A plugin entry with only its identity still loads.
        let minimal = #"{"plugins": [{"name": "AUDelay", "type": 1635083896, "subtype": 1684368505, "manufacturerCode": 1634758764}]}"#
        settings = ConversionSettings.decode(Data(minimal.utf8))
        XCTAssertEqual(settings.plugins.first?.codes, "aufx dely appl")
        XCTAssertEqual(settings.plugins.first?.bypassed, false)
    }

    // MARK: Playing through a plugin's window

    /// A preview that renders by hand in 48 kHz stereo instead of playing out loud.
    @MainActor private func preview(_ effect: PluginEffect) throws -> PluginPreview {
        var loaded: Result<AVAudioUnit, Error>?
        AVAudioUnit.instantiate(with: effect.componentDescription, options: .loadOutOfProcess) { unit, error in
            DispatchQueue.main.async { loaded = unit.map { .success($0) } ?? .failure(error ?? ConversionError.plugin("It didn't load.")) }
        }
        let deadline = Date(timeIntervalSinceNow: 30)
        while loaded == nil, Date() < deadline { RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01)) }
        let unit = try XCTUnwrap(loaded).get()
        if let state = effect.state {
            unit.auAudioUnit.fullStateForDocument = try PropertyListSerialization.propertyList(from: state, format: nil) as? [String: Any]
        }
        let preview = PluginPreview(unit: unit, offline: floatFormat(rate: 48000, channels: 2))
        addTeardownBlock { @MainActor in preview.close() }
        return preview
    }

    @MainActor private func render(_ preview: PluginPreview, frames: Int) throws -> [[Float]] {
        var result: [[Float]] = [[], []]
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: preview.engine.manualRenderingFormat, frameCapacity: 4096))
        while result[0].count < frames {
            let status = try preview.engine.renderOffline(AVAudioFrameCount(min(4096, frames - result[0].count)), to: buffer)
            XCTAssertEqual(status, .success)
            for channel in 0..<2 {
                result[channel] += UnsafeBufferPointer(start: buffer.floatChannelData![channel], count: Int(buffer.frameLength))
            }
            // Rendering runs ahead of real time: let the player hand back what it used and the feeder catch up.
            Thread.sleep(forTimeInterval: 0.004)
            preview.settle()
        }
        return result
    }

    @MainActor func testPreviewPlaysTheFileThroughThePluginAndRepeats() throws {
        let folder = try Fixtures.folder()
        let samples = Fixtures.signal(frames: 24000, channels: 2, rate: 48000)
        let url = folder.appendingPathComponent("source.wav")
        try Fixtures.writePCM(samples, rate: 48000, bits: 32, float: true, to: url)
        let preview = try preview(try apple("sdly", [0: 100]))
        XCTAssertNil(preview.problem)

        // Silence until something plays, but the plugin is already being fed.
        XCTAssertTrue(preview.engine.isRunning)
        XCTAssertEqual(Fixtures.peak(try render(preview, frames: 4800)), 0)

        preview.play(url)
        XCTAssertTrue(preview.isPlaying)
        XCTAssertEqual(preview.duration, 0.5, accuracy: 0.001)
        // Half a second of sound 100 samples late, a second's pause, then the sound again.
        let result = try render(preview, frames: 100 + 24000 + 48000 + 24000)
        for channel in 0..<2 {
            for (start, name) in [(100, "first"), (100 + 72000, "second")] {
                let heard = Array(result[channel][start..<start + 24000])
                let difference = zip(heard, samples[channel]).map { abs($0 - $1) }.max() ?? 1
                XCTAssertLessThan(difference, 0.0001, "channel \(channel), \(name) time")
            }
            XCTAssertEqual(result[channel][24100..<72100].map(abs).max(), 0, "the pause")
        }
        // 100 frames into the pause after the second time round the position stays at the end.
        XCTAssertEqual(preview.position, 0.5, accuracy: 0.001)

        preview.pausePlaying()
        XCTAssertFalse(preview.isPlaying)
        _ = try render(preview, frames: 4800)
        XCTAssertEqual(Fixtures.peak(try render(preview, frames: 4800)), 0)
    }

    @MainActor func testPreviewSeeksAndMixesToStereo() throws {
        let folder = try Fixtures.folder()
        // Mono at 44.1 kHz: silent for a second, then a tone. Played from 1.25 s, the tone is heard at once, on both sides.
        let tone = Fixtures.sine(frequency: 441, frames: 44100, rate: 44100, amplitude: 0.5, channels: 1)[0]
        let url = folder.appendingPathComponent("mono.wav")
        try Fixtures.writePCM([Array(repeating: 0, count: 44100) + tone], rate: 44100, bits: 32, float: true, to: url)
        let preview = try preview(try apple("sdly", [0: 0]))
        preview.choose(url)
        XCTAssertFalse(preview.isPlaying)
        XCTAssertEqual(preview.duration, 2, accuracy: 0.001)
        preview.seek(to: 1.25)
        XCTAssertEqual(preview.position, 1.25)
        preview.play(url, from: preview.position)
        let result = try render(preview, frames: 24000)
        // Past the first hundredth of a second: starting inside a tone makes the sample rate converter ripple.
        XCTAssertEqual(Fixtures.peak([Array(result[0][480..<4800])]), 0.5, accuracy: 0.01)
        XCTAssertEqual(result[0], result[1])
        XCTAssertEqual(preview.position, 1.75, accuracy: 0.05)
        // Moving while it plays goes on playing from there; the end is as far as it goes.
        preview.seek(to: 0.5)
        XCTAssertTrue(preview.isPlaying)
        XCTAssertEqual(Fixtures.peak(try render(preview, frames: 12000)), 0, "the silent first second")
        XCTAssertEqual(preview.position, 0.75, accuracy: 0.05)
        preview.pausePlaying()
        preview.seek(to: 10)
        XCTAssertEqual(preview.position, 2, accuracy: 0.001)
    }

    @MainActor func testPreviewSaysWhenAFileCantBePlayed() throws {
        let folder = try Fixtures.folder()
        let url = folder.appendingPathComponent("gone.wav")
        let preview = try preview(try apple("sdly"))
        preview.play(url)
        XCTAssertFalse(preview.isPlaying)
        XCTAssertEqual(preview.problem, "“gone.wav” isn't an audio file macOS can read.")
    }

    @MainActor func testPreviewGivesThePluginASteadyTempo() throws {
        let folder = try Fixtures.folder()
        let url = folder.appendingPathComponent("source.wav")
        try Fixtures.writePCM(Fixtures.signal(frames: 96000, channels: 2, rate: 48000), rate: 48000, bits: 32, float: true, to: url)
        let preview = try preview(try apple("sdly"))
        let unit = preview.unit.auAudioUnit
        func beat() throws -> Double {
            var beat = -1.0, tempo = 0.0
            XCTAssertTrue(try XCTUnwrap(unit.musicalContextBlock)(&tempo, nil, nil, &beat, nil, nil))
            XCTAssertEqual(tempo, 120)
            return beat
        }
        _ = try render(preview, frames: 4096)
        XCTAssertEqual(try beat(), 0, "stands still until something plays")
        preview.play(url)
        _ = try render(preview, frames: 48000)
        XCTAssertEqual(try beat(), 2, accuracy: 0.01, "a second at 120 BPM")
    }
}
