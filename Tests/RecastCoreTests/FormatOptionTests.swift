import AudioToolbox
import AVFoundation
import XCTest
@testable import RecastCore

/// HE-AAC v2, µ-law and A-law, and Broadcast WAV.
final class FormatOptionTests: XCTestCase {
    override func setUp() { Fixtures.currentTest = self }

    private func source(_ folder: URL, name: String = "source.wav", rate: Double = 48000, seconds: Double = 2, channels: Int = 2,
                        bits: Int = 24) throws -> (URL, [[Float]]) {
        let samples = Fixtures.quantized(Fixtures.signal(frames: Int(rate * seconds), channels: channels, rate: rate), bits: bits)
        let url = folder.appendingPathComponent(name)
        try Fixtures.writePCM(samples, rate: rate, bits: bits, to: url)
        try ChunkTags.writeWAV(Fixtures.tags, includeArtwork: true, to: url)
        return (url, samples)
    }

    // MARK: HE-AAC v2

    func testHEAACv2() throws {
        let folder = try Fixtures.folder()
        let (stereo, samples) = try source(folder, rate: 44100, seconds: 3)
        let v2 = try Fixtures.convert(stereo, Fixtures.settings(.aac) { $0.aacProfile = .heV2; $0.aacBitrate = 32 }, name: "v2")
        let info = try AudioProbe.info(v2.output)
        XCTAssertEqual(info.formatName, "HE-AAC v2")
        // Constrained variable: up to the set rate, less for simple sound.
        XCTAssertLessThanOrEqual(info.bitRate ?? 0, 33000)
        XCTAssertTrue(v2.notes.isEmpty, "\(v2.notes)")
        let decoded = try Fixtures.read(v2.output).samples
        XCTAssertEqual(Double(decoded[0].count), Double(samples[0].count), accuracy: 2700)
        // Parametric stereo rebuilds the channels from a mix, so compare the mid signals.
        let mid = zip(samples[0], samples[1]).map { ($0 + $1) / 2 }, decodedMid = zip(decoded[0], decoded[1]).map { ($0 + $1) / 2 }
        let (lag, correlation) = Fixtures.alignment(mid, decodedMid)
        XCTAssertGreaterThan(correlation, 0.9, "lag \(lag)")
        XCTAssertLessThanOrEqual(abs(lag), 2)
        XCTAssertEqual(TagIO.read(v2.output).title, Fixtures.tags.title)
        // M4B too.
        XCTAssertEqual(try AudioProbe.info(Fixtures.convert(stereo, Fixtures.settings(.m4b) { $0.aacProfile = .heV2; $0.aacBitrate = 32 }, name: "v2book").output).formatName,
                       "HE-AAC v2")

        // Same as Source keeps the profile.
        var same = ConversionSettings()
        same.keepFormat = true
        let again = try Converter.convert(input: v2.output, to: folder.appendingPathComponent("v2 again.m4a"), settings: same)
        XCTAssertEqual(try AudioProbe.info(again.output).formatName, "HE-AAC v2")

        // HE-AAC v2 needs stereo at 32 kHz or more, HE-AAC 16 kHz or more: one step down each time, with a note.
        let mono = try Fixtures.convert(stereo, Fixtures.settings(.aac) { $0.aacProfile = .heV2; $0.aacBitrate = 32; $0.channels = .mono }, name: "mono")
        XCTAssertEqual(try AudioProbe.info(mono.output).formatName, "HE-AAC")
        XCTAssertTrue(mono.notes.contains("HE-AAC v2 needs stereo, so this file used HE-AAC."), "\(mono.notes)")
        let low = try Fixtures.convert(stereo, Fixtures.settings(.aac) { $0.aacProfile = .heV2; $0.aacBitrate = 32; $0.sampleRate = 22050 }, name: "low")
        XCTAssertEqual(try AudioProbe.info(low.output).formatName, "HE-AAC")
        XCTAssertTrue(low.notes.contains("HE-AAC v2 needs 32 kHz or more, so this file used HE-AAC."), "\(low.notes)")
        let lower = try Fixtures.convert(stereo, Fixtures.settings(.aac) { $0.aacProfile = .he; $0.aacBitrate = 32; $0.sampleRate = 11025 }, name: "lower")
        XCTAssertEqual(try AudioProbe.info(lower.output).formatName, "AAC")
        XCTAssertTrue(lower.notes.contains("HE-AAC needs 16 kHz or more, so this file used AAC-LC."), "\(lower.notes)")
    }

    // MARK: µ-law and A-law

    func testMuLawAndALaw() throws {
        let folder = try Fixtures.folder()
        let (wav, samples) = try source(folder, name: "phone.wav", rate: 8000, seconds: 2, channels: 1, bits: 16)
        let cases: [(OutputFormat, BitDepth, String, AudioFileTypeID)] = [
            (.wav, .ulaw, "µ-law", kAudioFileWAVEType), (.wav, .alaw, "A-law", kAudioFileWAVEType),
            (.aiff, .ulaw, "µ-law", kAudioFileAIFCType), (.caf, .alaw, "A-law", kAudioFileCAFType),
        ]
        for (format, depth, name, fileType) in cases {
            let outcome = try Fixtures.convert(wav, Fixtures.settings(format) { $0.pcmDepth = depth }, name: "\(format.rawValue)-\(depth.rawValue)")
            let info = try AudioProbe.info(outcome.output)
            XCTAssertEqual(info.formatName, name, "\(format) \(depth)")
            XCTAssertEqual(info.fileType, fileType, "\(format) \(depth)")
            XCTAssertEqual(info.frames, 16000, "\(format) \(depth)")
            XCTAssertEqual(info.bitRate, 64000, "\(format) \(depth)")
            XCTAssertFalse(outcome.notes.contains { $0.contains("Dithered") }, "\(format) \(depth): \(outcome.notes)")
            XCTAssertEqual(TagIO.read(outcome.output).title, Fixtures.tags.title, "\(format) \(depth)")
            // G.711 keeps about 38 dB of signal to noise at any level: the error stays under 2 % of the signal.
            let decoded = try Fixtures.read(outcome.output).samples[0]
            let error = Fixtures.rms(zip(decoded, samples[0]).map { $0 - $1 }) / Fixtures.rms(samples[0])
            XCTAssertLessThan(error, 0.02, "\(format) \(depth)")

            // Same as Source keeps the container and the companding, and encoding again changes nothing.
            var same = ConversionSettings()
            same.keepFormat = true
            let again = try Converter.convert(input: outcome.output, to: folder.appendingPathComponent("again-\(format.rawValue)-\(depth.rawValue).\(format.fileExtension)"),
                                              settings: same)
            XCTAssertEqual(try AudioProbe.info(again.output).formatName, name, "\(format) \(depth) again")
            XCTAssertEqual(try AudioProbe.info(again.output).fileType, fileType, "\(format) \(depth) again")
            XCTAssertEqual(try Fixtures.read(again.output).samples[0], decoded, "\(format) \(depth) again")
            XCTAssertTrue(again.notes.isEmpty, "\(again.notes)")
        }

        // The phone preset: 8 kHz mono µ-law WAV.
        let phone = Preset.builtIn.first { $0.name.hasPrefix("Phone System") }!
        let (music, _) = try source(folder, name: "music.wav", rate: 44100, seconds: 1)
        let prompt = try Fixtures.convert(music, phone.settings, name: "prompt")
        let info = try AudioProbe.info(prompt.output)
        XCTAssertEqual(info.formatName, "µ-law")
        XCTAssertEqual(info.sampleRate, 8000)
        XCTAssertEqual(info.channels, 1)
        // Broadcast WAV holds PCM only.
        var broadcastPhone = phone.settings
        broadcastPhone.broadcastWAV = true
        let noBroadcast = try Fixtures.convert(music, broadcastPhone, name: "prompt-bwf")
        XCTAssertNil(BroadcastInfo.read(noBroadcast.output))
        XCTAssertTrue(noBroadcast.notes.contains("Broadcast WAV holds PCM audio only, so this µ-law file has no bext chunk."), "\(noBroadcast.notes)")

        // µ-law in a file type Recast doesn't write (AU) becomes a µ-law WAV.
        var same = ConversionSettings()
        same.keepFormat = true
        var au = try AudioProbe.info(prompt.output)
        au.fileType = kAudioFileNextType
        XCTAssertEqual(same.outputFormat(for: au), .wav)
        let resolved = same.resolved(for: au)
        XCTAssertEqual(resolved.settings.pcmDepth, .ulaw)
        XCTAssertEqual(resolved.notes, ["Saved as WAV: Recast doesn't write µ-law in this kind of file."])
    }

    // MARK: Broadcast WAV

    func testBroadcastWAVIsAddedBeforeTheAudio() throws {
        let folder = try Fixtures.folder()
        // Over 3 s, so there is a short-term loudness to measure.
        let (wav, samples) = try source(folder, seconds: 4)
        let plain = try Fixtures.convert(wav, Fixtures.settings(.wav), name: "plain")
        XCTAssertNil(BroadcastInfo.read(plain.output))
        let broadcast = try Fixtures.convert(wav, Fixtures.settings(.wav) { $0.broadcastWAV = true }, name: "bwf")
        XCTAssertEqual(try Fixtures.read(broadcast.output).samples, samples)
        // It takes the filler Core Audio leaves before the audio: same size as without it, and before the data.
        XCTAssertEqual(broadcast.bytes, plain.bytes)
        let chunks = ChunkTags.chunks(try FileReader(url: broadcast.output), bigEndian: false).map(\.id)
        XCTAssertLessThan(chunks.firstIndex(of: "bext")!, chunks.firstIndex(of: "data")!, "\(chunks)")

        let info = try XCTUnwrap(BroadcastInfo.read(broadcast.output))
        // The title, in ASCII as the format asks ("Café Ünïcode Title").
        XCTAssertEqual(info.description, "Cafe Unicode Title")
        XCTAssertEqual(info.originator, "Recast")
        XCTAssertNotNil(info.originationDate.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression), info.originationDate)
        XCTAssertNotNil(info.originationTime.range(of: #"^\d{2}:\d{2}:\d{2}$"#, options: .regularExpression), info.originationTime)
        XCTAssertEqual(info.timeReference, 0)
        XCTAssertEqual(info.codingHistory, "A=PCM,F=48000,W=24,M=stereo,T=Recast\r\n")
        // Loudness fields, measured while encoding, match a measurement of the finished file.
        let level = try AudioAnalysis.measure(broadcast.output)
        XCTAssertEqual(try XCTUnwrap(info.loudness), level.loudness, accuracy: 0.02)
        XCTAssertEqual(try XCTUnwrap(info.maxTruePeak), level.truePeak, accuracy: 0.02)
        XCTAssertNotNil(info.loudnessRange)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(info.maxMomentary), level.loudness)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(info.maxShortTerm), level.loudness - 0.5)
        // … including a level change.
        let louder = try Fixtures.convert(wav, Fixtures.settings(.wav) { $0.broadcastWAV = true; $0.volume = .gain; $0.gainDB = -6 }, name: "quieter")
        XCTAssertEqual(try XCTUnwrap(BroadcastInfo.read(louder.output)?.loudness), level.loudness - 6, accuracy: 0.05)
        // Tags still read.
        XCTAssertEqual(TagIO.read(broadcast.output).title, Fixtures.tags.title)
        // Too short for a 3 s window: no short-term loudness or loudness range (0x7FFF in the file).
        let (short, _) = try source(folder, name: "short.wav", seconds: 1)
        let shortInfo = try XCTUnwrap(BroadcastInfo.read(try Fixtures.convert(short, Fixtures.settings(.wav) { $0.broadcastWAV = true }, name: "short-bwf").output))
        XCTAssertNil(shortInfo.maxShortTerm)
        XCTAssertNil(shortInfo.loudnessRange)
        XCTAssertNotNil(shortInfo.maxMomentary)
    }

    func testBroadcastWAVFromTheSourceIsKept() throws {
        let folder = try Fixtures.folder()
        let (wav, _) = try source(folder, seconds: 1)
        var original = BroadcastInfo()
        original.description = "Scene 4, take 2"
        original.originator = "Field recorder"
        original.originatorReference = "REF-123"
        original.originationDate = "2026-11-30"
        original.originationTime = "14:05:00"
        original.timeReference = 48000 * 3600
        original.umid = Data((0..<64).map { UInt8($0) })
        original.codingHistory = "A=PCM,F=48000,W=24,M=stereo,T=Recorder"
        XCTAssertTrue(try BroadcastInfo.write(original, to: wav))
        XCTAssertEqual(BroadcastInfo.read(wav)?.description, "Scene 4, take 2")

        // Kept without the setting; the time reference follows the new rate and the silence added at the start.
        let converted = try Fixtures.convert(wav, Fixtures.settings(.wav) { $0.sampleRate = 44100; $0.padStartMS = 100 }, name: "kept")
        let info = try XCTUnwrap(BroadcastInfo.read(converted.output))
        XCTAssertEqual(info.description, original.description)
        XCTAssertEqual(info.originator, original.originator)
        XCTAssertEqual(info.originatorReference, original.originatorReference)
        XCTAssertEqual(info.originationDate, original.originationDate)
        XCTAssertEqual(info.originationTime, original.originationTime)
        XCTAssertEqual(info.umid, original.umid)
        XCTAssertEqual(info.timeReference, 44100 * 3600 - 4410)
        XCTAssertEqual(info.codingHistory, "A=PCM,F=48000,W=24,M=stereo,T=Recorder\r\nA=PCM,F=44100,W=24,M=stereo,T=Recast\r\n")

        // Same as Source keeps it too; other formats and "don't copy tags" leave it out.
        var same = ConversionSettings()
        same.keepFormat = true
        let again = try Converter.convert(input: wav, to: folder.appendingPathComponent("again.wav"), settings: same)
        XCTAssertEqual(BroadcastInfo.read(again.output)?.timeReference, 48000 * 3600)
        XCTAssertNil(BroadcastInfo.read(try Fixtures.convert(wav, Fixtures.settings(.wav) { $0.copyTags = false }, name: "untagged").output))
        XCTAssertNil(BroadcastInfo.read(try Fixtures.convert(wav, Fixtures.settings(.flac), name: "flac").output))
    }

    func testBroadcastChunkWithoutFiller() throws {
        // A WAV file with no room before the audio gets the chunk at the end.
        let folder = try Fixtures.folder()
        let url = folder.appendingPathComponent("bare.wav")
        var writer = ByteWriter()
        let frames = 1000
        writer.ascii("RIFF"); writer.u32le(UInt32(4 + 24 + 8 + frames * 2)); writer.ascii("WAVE")
        writer.ascii("fmt "); writer.u32le(16); writer.u16le(1); writer.u16le(1); writer.u32le(8000); writer.u32le(16000)
        writer.u16le(2); writer.u16le(16)
        writer.ascii("data"); writer.u32le(UInt32(frames * 2))
        for index in 0..<frames { writer.u16le(UInt16(bitPattern: Int16(sin(Double(index) / 5) * 10000))) }
        try writer.data.write(to: url)
        var info = BroadcastInfo()
        info.description = "Café"
        info.loudness = -23.456
        XCTAssertTrue(try BroadcastInfo.write(info, to: url))
        let read = try XCTUnwrap(BroadcastInfo.read(url))
        XCTAssertEqual(read.description, "Cafe")
        XCTAssertEqual(try XCTUnwrap(read.loudness), -23.46, accuracy: 0.001)
        XCTAssertNil(read.loudnessRange)
        XCTAssertEqual(try AudioProbe.info(url).frames, Int64(frames))
        let size = try Data(contentsOf: url)
        XCTAssertEqual(Int(size.subdata(in: 4..<8).withUnsafeBytes { $0.load(as: UInt32.self) }), size.count - 8)
    }

    // MARK: Loudness range

    func testLoudnessRangeAndMaximums() throws {
        // EBU Tech 3342's first test: 20 s at -20 dBFS then 20 s at -30 dBFS (1 kHz, stereo) is 10 LU.
        let rate = 48000.0
        let loud = Fixtures.sine(frequency: 1000, frames: Int(rate * 20), rate: rate, amplitude: Float(pow(10, -20.0 / 20)))
        let quiet = Fixtures.sine(frequency: 1000, frames: Int(rate * 20), rate: rate, amplitude: Float(pow(10, -30.0 / 20)))
        let meter = LoudnessMeter(channels: 2, sampleRate: rate)
        for part in [loud, quiet] {
            let buffer = AVAudioPCMBuffer(pcmFormat: floatFormat(rate: rate, channels: 2), frameCapacity: AVAudioFrameCount(part[0].count))!
            buffer.frameLength = buffer.frameCapacity
            for channel in 0..<2 { buffer.floatChannelData![channel].update(from: part[channel], count: part[channel].count) }
            meter.process(buffer)
        }
        XCTAssertEqual(try XCTUnwrap(meter.loudnessRange), 10, accuracy: 1)
        // A 1 kHz sine at -20 dBFS on both channels reads about -20 LUFS (the K-weighting adds a little at 1 kHz).
        XCTAssertEqual(meter.maxMomentary, -20, accuracy: 0.8)
        XCTAssertEqual(meter.maxShortTerm, meter.maxMomentary, accuracy: 0.05)
    }
}
