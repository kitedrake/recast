import Foundation

/// A ready-made quality setting for one format, as offered in the quick menu.
public struct QualityChoice: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let detail: String
    let apply: @Sendable (inout ConversionSettings) -> Void
    let matches: @Sendable (ConversionSettings) -> Bool

    public func applied(to settings: ConversionSettings) -> ConversionSettings {
        var copy = settings
        apply(&copy)
        return copy
    }

    public func isSelected(in settings: ConversionSettings) -> Bool { matches(settings) }
}

extension OutputFormat {
    public var qualityChoices: [QualityChoice] {
        switch self {
        case .wav, .aiff, .caf:
            return [BitDepth.match, .int16, .int24, .float32].map { depth in
                QualityChoice(id: depth.rawValue, title: depth.title,
                              detail: depth == .match ? "Keeps each file's bit depth (24-bit for compressed sources)" : "",
                              apply: { $0.pcmDepth = depth }, matches: { $0.pcmDepth == depth })
            }
        case .flac:
            return [BitDepth.match, .int16, .int24].map { depth in
                QualityChoice(id: depth.rawValue, title: depth.title,
                              detail: depth == .match ? "Keeps each file's bit depth (24-bit for compressed sources)" : "",
                              apply: { $0.flacDepth = depth }, matches: { $0.flacDepth == depth })
            }
        case .alac:
            return [BitDepth.match, .int16, .int24].map { depth in
                QualityChoice(id: depth.rawValue, title: depth.title,
                              detail: depth == .match ? "Keeps each file's bit depth (24-bit for compressed sources)" : "",
                              apply: { $0.alacDepth = depth }, matches: { $0.alacDepth == depth })
            }
        case .mp3:
            let cbr = [320, 256, 192, 128].map { rate in
                QualityChoice(id: "cbr\(rate)", title: "\(rate) kbps", detail: rate == 320 ? "Highest quality" : "",
                              apply: { $0.mp3Mode = .cbr; $0.mp3Bitrate = rate },
                              matches: { $0.mp3Mode == .cbr && $0.mp3Bitrate == rate })
            }
            let vbr = [(0, "about 245 kbps"), (2, "about 190 kbps")].map { level, size in
                QualityChoice(id: "v\(level)", title: "Variable, V\(level)", detail: size,
                              apply: { $0.mp3Mode = .vbr; $0.mp3VBRQuality = level },
                              matches: { $0.mp3Mode == .vbr && $0.mp3VBRQuality == level })
            }
            return [cbr[0]] + vbr + cbr.dropFirst()
        case .aac:
            let rates = [(320, ""), (256, "Apple Music quality"), (192, ""), (128, "")]
            let lc = rates.map { rate, detail in
                QualityChoice(id: "aac\(rate)", title: "\(rate) kbps", detail: detail,
                              apply: { $0.aacProfile = .lc; $0.aacMode = .constrainedVBR; $0.aacBitrate = rate },
                              matches: { $0.aacProfile == .lc && $0.aacMode == .constrainedVBR && $0.aacBitrate == rate })
            }
            let he = [(AACProfile.he, 64, "For speech and small files"), (.heV2, 32, "Stereo at the smallest size")].map { profile, rate, detail in
                QualityChoice(id: "\(profile.rawValue)\(rate)", title: "\(rate) kbps \(profile.title)", detail: detail,
                              apply: { $0.aacProfile = profile; $0.aacMode = .constrainedVBR; $0.aacBitrate = rate },
                              matches: { $0.aacProfile == profile && $0.aacMode == .constrainedVBR && $0.aacBitrate == rate })
            }
            return lc + he
        case .m4b:
            // Audiobooks are mostly speech: smaller rates than for music.
            let lc = [(128, "Music and full-cast productions"), (96, ""), (64, "Speech")].map { rate, detail in
                QualityChoice(id: "m4b\(rate)", title: "\(rate) kbps", detail: detail,
                              apply: { $0.aacProfile = .lc; $0.aacMode = .constrainedVBR; $0.aacBitrate = rate },
                              matches: { $0.aacProfile == .lc && $0.aacMode == .constrainedVBR && $0.aacBitrate == rate })
            }
            let he = [(48, "Speech, smaller files"), (32, "Smallest, best in mono")].map { rate, detail in
                QualityChoice(id: "m4bhe\(rate)", title: "\(rate) kbps HE-AAC", detail: detail,
                              apply: { $0.aacProfile = .he; $0.aacMode = .constrainedVBR; $0.aacBitrate = rate },
                              matches: { $0.aacProfile == .he && $0.aacMode == .constrainedVBR && $0.aacBitrate == rate })
            }
            return lc + he
        case .ima4:
            return [QualityChoice(id: "ima4", title: "4:1", detail: "IMA ADPCM has one quality: a quarter of the size of 16-bit audio",
                                  apply: { _ in }, matches: { _ in true })]
        case .vorbis:
            return [(10.0, "about 500 kbps"), (8.0, "about 256 kbps"), (6.0, "about 192 kbps"), (5.0, "about 160 kbps"), (3.0, "about 112 kbps")].map { quality, size in
                QualityChoice(id: "q\(Int(quality))", title: "Quality \(Int(quality))", detail: size,
                              apply: { $0.vorbisMode = .quality; $0.vorbisQuality = quality },
                              matches: { $0.vorbisMode == .quality && $0.vorbisQuality == quality })
            }
        case .opus:
            return [(256, ""), (192, ""), (160, "Transparent for most music"), (128, ""), (96, ""), (64, "Speech")].map { rate, detail in
                QualityChoice(id: "opus\(rate)", title: "\(rate) kbps", detail: detail,
                              apply: { $0.opusBitrate = rate }, matches: { $0.opusBitrate == rate })
            }
        }
    }
}

extension ConversionSettings {
    /// A short description of the format's quality settings, e.g. "320 kbps" or "24-bit".
    public var qualitySummary: String {
        if keepFormat { return "Same quality" }
        switch format {
        case .wav, .aiff, .caf, .flac, .alac:
            return selectedDepth == .match ? "Same bit depth" : selectedDepth.title
        case .mp3:
            switch mp3Mode {
            case .cbr: return "\(mp3Bitrate) kbps"
            case .abr: return "Average \(mp3Bitrate) kbps"
            case .vbr: return "Variable, V\(mp3VBRQuality)"
            }
        case .aac, .m4b:
            let profile = aacProfile == .lc ? "" : " " + aacProfile.title
            switch aacMode {
            case .vbr: return "Variable, \(Self.aacQualityName(aacVBRQuality))\(profile)"
            case .cbr: return "\(aacBitrate) kbps constant\(profile)"
            case .abr: return "Average \(aacBitrate) kbps\(profile)"
            case .constrainedVBR: return "\(aacBitrate) kbps\(profile)"
            }
        case .vorbis:
            return vorbisMode == .quality ? "Quality \(Self.trimmed(vorbisQuality))" : "Average \(vorbisBitrate) kbps"
        case .opus:
            return "\(opusBitrate) kbps"
        case .ima4:
            return "4:1"
        }
    }

    /// Everything beyond the format's own quality that changes the sound, for the summary line.
    public var processingSummary: [String] {
        var parts: [String] = []
        if let rate = sampleRate { parts.append(Self.rateText(rate)) }
        if channels != .keep { parts.append(channels.title) }
        switch volume {
        case .none: break
        case .loudness: parts.append("\(Self.trimmed(loudnessTarget)) LUFS")
        case .peak: parts.append("Peaks \(Self.trimmed(peakTarget)) dB")
        case .gain: parts.append(String(format: "%+.1f dB", gainDB))
        }
        if limiter { parts.append("Limiter") }
        if alignForLayering { parts.append("Aligned") } else if trim != .off { parts.append("Trim") }
        let plugins = plugins.filter { !$0.bypassed }
        if plugins.count == 1 { parts.append(plugins[0].name) } else if plugins.count > 1 { parts.append("\(plugins.count) Audio Units") }
        if highPass { parts.append("High-pass \(Processing.frequencyText(highPassFrequency))") }
        if lowPass { parts.append("Low-pass \(Processing.frequencyText(lowPassFrequency))") }
        if removeDC, !alignForLayering { parts.append("DC removed") }
        if fadeInMS > 0 || fadeOutMS > 0 { parts.append("Fades") }
        if padStartMS > 0 || padEndMS > 0 { parts.append("Padded") }
        if swapChannels { parts.append("Swapped") }
        if invertPolarity { parts.append("Inverted") }
        return parts
    }

    /// Whether anything is set that processes the sound beyond format, rate, channels and level.
    public var hasEffects: Bool {
        limiter || trim != .off || alignForLayering || highPass || lowPass || removeDC || fadeInMS > 0 || fadeOutMS > 0 || padStartMS > 0
            || padEndMS > 0 || swapChannels || invertPolarity || plugins.contains { !$0.bypassed }
    }

    /// Apple's 0–127 VBR quality in words.
    public static func aacQualityName(_ quality: Int) -> String {
        switch quality {
        case 118...: return "highest quality"
        case 91..<118: return "high quality"
        case 64..<91: return "medium quality"
        default: return "low quality"
        }
    }

    public static func rateText(_ rate: Double) -> String {
        let khz = rate / 1000
        return khz == khz.rounded() ? "\(Int(khz)) kHz" : String(format: "%.1f kHz", khz)
    }

    static func trimmed(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }
}
