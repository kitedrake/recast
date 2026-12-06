import Foundation

/// The formats Recast writes.
public enum OutputFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case wav, aiff, flac, alac, caf, mp3, aac, m4b, vorbis, opus, ima4

    public var id: String { rawValue }

    public static let lossless: [OutputFormat] = [.wav, .aiff, .flac, .alac, .caf]
    public static let compressed: [OutputFormat] = [.mp3, .aac, .m4b, .vorbis, .opus, .ima4]

    public var title: String {
        switch self {
        case .wav: return "WAV"
        case .aiff: return "AIFF"
        case .flac: return "FLAC"
        case .alac: return "Apple Lossless"
        case .caf: return "CAF"
        case .mp3: return "MP3"
        case .aac: return "AAC"
        case .m4b: return "M4B Audiobook"
        case .vorbis: return "Ogg Vorbis"
        case .opus: return "Opus"
        case .ima4: return "IMA ADPCM"
        }
    }

    /// One line for menus.
    public var summary: String {
        switch self {
        case .wav: return "Uncompressed. Plays everywhere."
        case .aiff: return "Uncompressed. The classic Mac format."
        case .flac: return "Lossless, about half the size of WAV."
        case .alac: return "Lossless, for Apple Music and iPhone."
        case .caf: return "Uncompressed Core Audio file, no size limit."
        case .mp3: return "Compressed. Plays everywhere."
        case .aac: return "Compressed. Better than MP3 at the same size."
        case .vorbis: return "Open compressed format, used by games."
        case .opus: return "The best quality at low bit rates."
        case .m4b: return "AAC for audiobooks. Players remember where you stopped."
        case .ima4: return "4:1 compressed, quick to decode. For game sounds in Apple apps."
        }
    }

    public var symbol: String {
        isLossless ? "waveform" : "waveform.badge.minus"
    }

    public var fileExtension: String {
        switch self {
        case .wav: return "wav"
        case .aiff: return "aiff"
        case .flac: return "flac"
        case .alac: return "m4a"
        case .caf: return "caf"
        case .mp3: return "mp3"
        case .aac: return "m4a"
        case .m4b: return "m4b"
        case .vorbis: return "ogg"
        case .opus: return "opus"
        case .ima4: return "caf"
        }
    }

    public var isLossless: Bool { OutputFormat.lossless.contains(self) }

    /// Uncompressed PCM containers, which offer float and 32-bit sample formats.
    public var isPCM: Bool { self == .wav || self == .aiff || self == .caf }

    /// AAC in an .m4a or an .m4b file; both use the AAC settings.
    public var isAAC: Bool { self == .aac || self == .m4b }

    /// Written as a CAF file, whose info chunk holds tags but no cover art.
    public var isCAFFile: Bool { self == .caf || self == .ima4 }

    public var maxChannels: Int {
        switch self {
        case .mp3, .opus, .aac, .m4b, .ima4: return 2
        case .vorbis, .flac, .alac: return 8
        case .wav, .aiff, .caf: return 32
        }
    }

    /// Sample rates the encoder accepts; nil when any common rate works.
    public var sampleRates: [Double]? {
        switch self {
        case .mp3, .aac, .m4b: return [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000]
        case .vorbis: return [8000, 11025, 16000, 22050, 32000, 44100, 48000]
        case .opus: return [48000]
        case .wav, .aiff, .caf, .flac, .alac, .ima4: return nil
        }
    }

    /// The bit depths offered for this format (`.match` keeps the source's).
    public var bitDepths: [BitDepth] {
        switch self {
        case .wav, .aiff, .caf: return [.match, .int16, .int24, .int32, .float32, .ulaw, .alaw]
        case .flac: return [.match, .int16, .int24]
        case .alac: return [.match, .int16, .int24, .int32]
        case .mp3, .aac, .m4b, .vorbis, .opus, .ima4: return []
        }
    }

    /// The rate this format will use for a wanted rate: the rate itself when allowed, otherwise the closest allowed
    /// rate of the same family (44.1 kHz or 48 kHz multiples), never above the highest allowed.
    public func supportedRate(for wanted: Double) -> Double {
        guard let rates = sampleRates, !rates.isEmpty else { return min(max(wanted, 8000), 384_000) }
        if rates.contains(wanted) { return wanted }
        let family: Double? = wanted.truncatingRemainder(dividingBy: 11025) == 0 ? 11025
            : wanted.truncatingRemainder(dividingBy: 8000) == 0 ? 8000 : nil
        let candidates = family.map { base in rates.filter { $0.truncatingRemainder(dividingBy: base) == 0 } } ?? rates
        let pool = candidates.isEmpty ? rates : candidates
        let below = pool.filter { $0 <= wanted }
        return below.max() ?? pool.min()!
    }
}

public enum BitDepth: String, Codable, CaseIterable, Identifiable, Sendable {
    case match, int16, int24, int32, float32
    /// 8-bit companded telephone audio (G.711) in WAV, AIFF-C or CAF.
    case ulaw, alaw
    public var id: String { rawValue }

    public var isCompanded: Bool { self == .ulaw || self == .alaw }

    public var title: String {
        switch self {
        case .match: return "Same as source"
        case .int16: return "16-bit"
        case .int24: return "24-bit"
        case .int32: return "32-bit"
        case .float32: return "32-bit float"
        case .ulaw: return "8-bit µ-law"
        case .alaw: return "8-bit A-law"
        }
    }

    public var bits: Int? {
        switch self {
        case .match: return nil
        case .int16: return 16
        case .int24: return 24
        case .int32: return 32
        case .float32: return 32
        case .ulaw, .alaw: return 8
        }
    }
}

public enum ChannelMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case keep, mono, stereo
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .keep: return "Same as source"
        case .mono: return "Mono"
        case .stereo: return "Stereo"
        }
    }
}

public enum VolumeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, loudness, peak, gain
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .none: return "Leave as is"
        case .loudness: return "Match loudness"
        case .peak: return "Normalize peaks"
        case .gain: return "Change by"
        }
    }
}

/// Which ends of a file lose their silence.
public enum TrimMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case off, both, start, end
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .off: return "Off"
        case .both: return "Start and end"
        case .start: return "Start only"
        case .end: return "End only"
        }
    }

    public var trimsStart: Bool { self == .both || self == .start }
    public var trimsEnd: Bool { self == .both || self == .end }
}

public enum Destination: String, Codable, Sendable {
    case nextToOriginal, folder
}

public enum CollisionPolicy: String, Codable, CaseIterable, Identifiable, Sendable {
    case keepBoth, replace, skip
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .keepBoth: return "Keep both"
        case .replace: return "Replace"
        case .skip: return "Skip"
        }
    }
}

public enum MP3Mode: String, Codable, CaseIterable, Identifiable, Sendable {
    case cbr, vbr, abr
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .cbr: return "Constant bit rate"
        case .vbr: return "Variable bit rate"
        case .abr: return "Average bit rate"
        }
    }
}

public enum AACMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case constrainedVBR, vbr, abr, cbr
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .constrainedVBR: return "Constrained variable"
        case .vbr: return "Variable (quality)"
        case .abr: return "Average bit rate"
        case .cbr: return "Constant bit rate"
        }
    }
}

public enum AACProfile: String, Codable, CaseIterable, Identifiable, Sendable {
    case lc, he, heV2
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .lc: return "AAC-LC"
        case .he: return "HE-AAC"
        case .heV2: return "HE-AAC v2"
        }
    }

    /// The bit rates offered (kbps); the encoder uses the nearest it allows for the file's rate and channels.
    public var bitRates: [Int] {
        switch self {
        case .lc: return [64, 80, 96, 112, 128, 160, 192, 224, 256, 288, 320]
        case .he: return [24, 32, 40, 48, 56, 64, 80]
        case .heV2: return [20, 24, 28, 32, 40, 48]
        }
    }

    /// The profile Apple's encoder can use for this audio: HE-AAC v2 needs stereo at 32 kHz or more, HE-AAC 16 kHz or
    /// more. Falls back one step at a time.
    public func usable(sampleRate: Double, channels: Int) -> AACProfile {
        switch self {
        case .heV2 where channels == 2 && sampleRate >= 32000: return .heV2
        case .heV2, .he: return sampleRate >= 16000 ? .he : .lc
        case .lc: return .lc
        }
    }
}

public enum VorbisMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case quality, bitrate
    public var id: String { rawValue }
    public var title: String { self == .quality ? "Quality" : "Average bit rate" }
}

/// Every choice that shapes one conversion. Stored as JSON; unknown or missing keys fall back to the defaults.
public struct ConversionSettings: Codable, Equatable, Sendable {
    public var format: OutputFormat = .mp3
    /// Each file keeps its own format (and about its bit rate); `format` is what the menus fall back to.
    public var keepFormat = false

    // Lossless and PCM
    public var pcmDepth: BitDepth = .match
    /// WAV files get a Broadcast WAV (bext) chunk; files that have one keep it either way.
    public var broadcastWAV = false
    public var flacDepth: BitDepth = .match
    public var flacFast = false
    public var alacDepth: BitDepth = .match

    // MP3 (LAME)
    public var mp3Mode: MP3Mode = .cbr
    public var mp3Bitrate = 320
    public var mp3VBRQuality = 0
    public var mp3JointStereo = true

    // AAC (Core Audio)
    public var aacMode: AACMode = .constrainedVBR
    public var aacBitrate = 256
    /// 0 (smallest) to 127 (best); used by the variable (quality) mode.
    public var aacVBRQuality = 109
    public var aacProfile: AACProfile = .lc

    // Ogg Vorbis
    public var vorbisMode: VorbisMode = .quality
    public var vorbisQuality: Double = 6
    public var vorbisBitrate = 192

    // Opus
    public var opusBitrate = 160

    // Audio
    /// nil keeps the source's rate (or the nearest the format allows).
    public var sampleRate: Double? = nil
    public var channels: ChannelMode = .keep
    /// Dither when reducing to 16 or 24 bits (only when the samples actually change).
    public var dither = true
    public var noiseShaping = false

    // Volume
    public var volume: VolumeMode = .none
    public var loudnessTarget = -14.0
    public var truePeakCeiling = -1.0
    public var peakTarget = -1.0
    public var gainDB = 0.0
    /// A true-peak limiter after the level change, at `truePeakCeiling`. With it, Match loudness reaches its target.
    public var limiter = false

    // Processing, applied after channel mixing and before the level change, in this order
    public var swapChannels = false
    public var invertPolarity = false
    public var removeDC = false
    public var highPass = false
    public var highPassFrequency = 80.0
    public var lowPass = false
    public var lowPassFrequency = 16000.0
    public var trim: TrimMode = .off
    /// Samples below this level (dBFS) count as silence when trimming.
    public var trimThreshold = -60.0
    public var fadeInMS = 0.0
    public var fadeOutMS = 0.0
    public var padStartMS = 0.0
    public var padEndMS = 0.0
    /// For one-shots that get layered: removes DC offset, trims the start to the zero crossing just before the hit,
    /// and flips files whose first strong swing goes down (up when `invertPolarity` is on too).
    public var alignForLayering = false
    /// Audio Unit effects, run after the filters and before trimming.
    public var plugins: [PluginEffect] = []
    /// Let plugins play out their tails (reverb, echoes) at the end instead of stopping at the file's length.
    public var keepPluginTails = false

    // Metadata
    public var copyTags = true
    public var copyArtwork = true
    public var keepFileDates = false

    // Output
    public var destination: Destination = .nextToOriginal
    public var folderPath: String? = nil
    public var keepFolderStructure = true
    public var collision: CollisionPolicy = .keepBoth
    public var namePattern = "{name}"

    public init() {}

    /// Decodes stored settings, keeping defaults for anything missing or unreadable.
    public static func decode(_ data: Data) -> ConversionSettings {
        let defaults = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(ConversionSettings()))) as? [String: Any] ?? [:]
        let stored = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        func decoded(_ object: [String: Any]) -> ConversionSettings? {
            guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
            return try? JSONDecoder().decode(ConversionSettings.self, from: data)
        }
        // Keep each stored value that decodes on its own; a single bad value doesn't lose the rest.
        var good = defaults
        // Optional settings that are nil by default don't appear in the encoded defaults, so check property names.
        let known = Set(Mirror(reflecting: ConversionSettings()).children.compactMap(\.label))
        for (key, value) in stored where known.contains(key) {
            var attempt = good
            attempt[key] = value
            if decoded(attempt) != nil { good = attempt }
        }
        return decoded(good) ?? ConversionSettings()
    }

    /// The fields a preset stores: everything about the sound and tags, nothing about where files go.
    public func presetValue() -> ConversionSettings {
        var value = self
        let defaults = ConversionSettings()
        value.destination = defaults.destination
        value.folderPath = defaults.folderPath
        value.keepFolderStructure = defaults.keepFolderStructure
        value.collision = defaults.collision
        value.namePattern = defaults.namePattern
        return value
    }

    /// Applies a preset, keeping this settings' output location.
    public func applying(preset: ConversionSettings) -> ConversionSettings {
        var value = preset
        value.destination = destination
        value.folderPath = folderPath
        value.keepFolderStructure = keepFolderStructure
        value.collision = collision
        value.namePattern = namePattern
        return value
    }

    /// The trimming that happens: aligning for layering always trims the start.
    public var appliedTrim: TrimMode {
        guard alignForLayering else { return trim }
        return trim.trimsEnd ? .both : .start
    }

    /// Whether the output keeps every sample exactly (before any processing): lossless formats, except µ-law and A-law.
    public var writesLossless: Bool { format.isLossless && !(format.isPCM && pcmDepth.isCompanded) }

    /// Whether DC offset is removed: aligning for layering always removes it.
    public var removesDCOffset: Bool { removeDC || alignForLayering }

    public var selectedDepth: BitDepth {
        switch format {
        case .wav, .aiff, .caf: return pcmDepth
        case .flac: return flacDepth
        case .alac: return alacDepth
        default: return .match
        }
    }

    public mutating func setDepth(_ depth: BitDepth) {
        switch format {
        case .wav, .aiff, .caf: pcmDepth = depth
        case .flac: flacDepth = depth
        case .alac: alacDepth = depth
        default: break
        }
    }
}

/// A named set of settings.
public struct Preset: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var settings: ConversionSettings
    public var isBuiltIn: Bool

    public init(id: UUID = UUID(), name: String, settings: ConversionSettings, isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.settings = settings.presetValue()
        self.isBuiltIn = isBuiltIn
    }

    /// Reads saved presets, settings by settings: a preset saved before a setting existed keeps the default for it
    /// (plain `Codable` decoding would drop every preset as soon as a key is missing).
    public static func decodeList(_ data: Data) -> [Preset] {
        guard let entries = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard let name = entry["name"] as? String, let id = (entry["id"] as? String).flatMap(UUID.init(uuidString:)) else { return nil }
            let stored = (entry["settings"] as? [String: Any]).flatMap { try? JSONSerialization.data(withJSONObject: $0) }
            let settings = stored.map(ConversionSettings.decode) ?? ConversionSettings()
            return Preset(id: id, name: name, settings: settings, isBuiltIn: entry["isBuiltIn"] as? Bool ?? false)
        }
    }

    public static let builtIn: [Preset] = {
        func make(_ id: String, _ name: String, _ edit: (inout ConversionSettings) -> Void) -> Preset {
            var settings = ConversionSettings()
            edit(&settings)
            return Preset(id: UUID(uuidString: id)!, name: name, settings: settings, isBuiltIn: true)
        }
        return [
            make("6A1C1F00-0000-4000-8000-000000000001", "CD Quality (WAV, 16-bit, 44.1 kHz)") {
                $0.format = .wav; $0.pcmDepth = .int16; $0.sampleRate = 44100
            },
            make("6A1C1F00-0000-4000-8000-000000000002", "Studio (WAV, 24-bit, 48 kHz)") {
                $0.format = .wav; $0.pcmDepth = .int24; $0.sampleRate = 48000
            },
            make("6A1C1F00-0000-4000-8000-000000000003", "Archive (FLAC, original quality)") {
                $0.format = .flac; $0.flacDepth = .match
            },
            make("6A1C1F00-0000-4000-8000-000000000004", "Apple Music (AAC, 256 kbps)") {
                $0.format = .aac; $0.aacMode = .constrainedVBR; $0.aacBitrate = 256
            },
            make("6A1C1F00-0000-4000-8000-000000000005", "MP3, 320 kbps") {
                $0.format = .mp3; $0.mp3Mode = .cbr; $0.mp3Bitrate = 320
            },
            make("6A1C1F00-0000-4000-8000-000000000006", "Podcast (MP3, mono, −16 LUFS)") {
                $0.format = .mp3; $0.mp3Mode = .cbr; $0.mp3Bitrate = 96; $0.channels = .mono
                $0.volume = .loudness; $0.loudnessTarget = -16; $0.truePeakCeiling = -1
            },
            make("6A1C1F00-0000-4000-8000-000000000007", "Streaming (AAC, −14 LUFS)") {
                $0.format = .aac; $0.aacMode = .constrainedVBR; $0.aacBitrate = 256
                $0.volume = .loudness; $0.loudnessTarget = -14; $0.truePeakCeiling = -1
            },
            make("6A1C1F00-0000-4000-8000-000000000008", "Opus, 128 kbps") {
                $0.format = .opus; $0.opusBitrate = 128
            },
            make("6A1C1F00-0000-4000-8000-000000000009", "Loudness Fix (same format, −14 LUFS, limiter)") {
                $0.keepFormat = true; $0.format = .flac
                $0.volume = .loudness; $0.loudnessTarget = -14; $0.truePeakCeiling = -1; $0.limiter = true
            },
            make("6A1C1F00-0000-4000-8000-00000000000A", "Voice Clean-up (MP3, mono, −16 LUFS, limiter)") {
                $0.format = .mp3; $0.mp3Mode = .cbr; $0.mp3Bitrate = 96; $0.channels = .mono
                $0.removeDC = true; $0.highPass = true; $0.highPassFrequency = 80
                $0.trim = .both; $0.trimThreshold = -50; $0.fadeInMS = 10; $0.fadeOutMS = 50
                $0.volume = .loudness; $0.loudnessTarget = -16; $0.truePeakCeiling = -1; $0.limiter = true
            },
            make("6A1C1F00-0000-4000-8000-00000000000B", "Game Sounds (WAV, 16-bit, aligned, peaks −1 dB)") {
                $0.format = .wav; $0.pcmDepth = .int16; $0.sampleRate = 48000
                $0.removeDC = true; $0.trim = .both; $0.trimThreshold = -60; $0.alignForLayering = true; $0.fadeOutMS = 10
                $0.volume = .peak; $0.peakTarget = -1
            },
            make("6A1C1F00-0000-4000-8000-00000000000C", "Phone System (WAV, µ-law, 8 kHz, mono)") {
                $0.format = .wav; $0.pcmDepth = .ulaw; $0.sampleRate = 8000; $0.channels = .mono
            },
        ]
    }()
}
