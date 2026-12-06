import Foundation

/// The Broadcast Wave Format's bext chunk (EBU Tech 3285, version 2).
public struct BroadcastInfo: Equatable, Sendable {
    public var description = ""
    public var originator = ""
    public var originatorReference = ""
    /// yyyy-mm-dd
    public var originationDate = ""
    /// hh:mm:ss
    public var originationTime = ""
    /// Where the file starts, in samples since midnight.
    public var timeReference: UInt64 = 0
    /// SMPTE UMID: 64 bytes, zeros when there is none.
    public var umid = Data(count: 64)
    /// Integrated loudness (LUFS), loudness range (LU), maximum true peak (dBTP), maximum momentary and short-term
    /// loudness (LUFS); nil when not measured.
    public var loudness: Double?
    public var loudnessRange: Double?
    public var maxTruePeak: Double?
    public var maxMomentary: Double?
    public var maxShortTerm: Double?
    /// One line per stage the audio went through (EBU R98), each ending in CR LF.
    public var codingHistory = ""

    public init() {}

    /// The fields before the coding history, the same size in every version.
    static let fixedSize = 602
    static let fillers: Set<String> = ["FLLR", "JUNK", "junk", "PAD ", "free"]

    /// A new chunk for a file Recast makes: the title as its description, made now.
    static func made(for tags: AudioTags, at date: Date = Date()) -> BroadcastInfo {
        var info = BroadcastInfo()
        info.description = tags.title ?? ""
        info.originator = "Recast"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        info.originationDate = formatter.string(from: date)
        formatter.dateFormat = "HH:mm:ss"
        info.originationTime = formatter.string(from: date)
        return info
    }

    /// A coding history line (EBU R98) for audio Recast wrote, e.g. "A=PCM,F=48000,W=24,M=stereo,T=Recast 0.3.0".
    static func historyLine(sampleRate: Double, bits: Int, channels: Int) -> String {
        var parts = ["A=PCM", "F=\(Int(sampleRate.rounded()))", "W=\(bits)"]
        if channels == 1 { parts.append("M=mono") } else if channels == 2 { parts.append("M=stereo") }
        parts.append("T=\(software)")
        return parts.joined(separator: ",") + "\r\n"
    }

    private static var software: String {
        guard Bundle.main.bundleIdentifier == "com.kitedrake.recast",
              let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return "Recast" }
        return "Recast \(version)"
    }

    // MARK: Reading

    /// The bext chunk of a WAV, RF64 or BW64 file, if it has one.
    public static func read(_ url: URL) -> BroadcastInfo? {
        guard let file = try? FileReader(url: url) else { return nil }
        let head = file.read(at: 0, count: 12)
        guard head.hasPrefix("RIFF") || head.hasPrefix("RF64") || head.hasPrefix("BW64"), head.hasPrefix("WAVE", at: 8),
              let chunk = ChunkTags.chunks(file, bigEndian: false).first(where: { $0.id == "bext" }),
              chunk.size >= 348, chunk.size < 1 << 20 else { return nil }
        return parse(file.read(at: chunk.offset + 8, count: Int(chunk.size)))
    }

    static func parse(_ payload: Data) -> BroadcastInfo {
        var padded = payload
        if padded.count < fixedSize { padded.append(Data(count: fixedSize - padded.count)) }
        var reader = ByteReader(padded)
        var info = BroadcastInfo()
        info.description = text(reader.bytes(256))
        info.originator = text(reader.bytes(32))
        info.originatorReference = text(reader.bytes(32))
        info.originationDate = text(reader.bytes(10))
        info.originationTime = text(reader.bytes(8))
        let low = UInt64(reader.u32le()), high = UInt64(reader.u32le())
        info.timeReference = high << 32 | low
        let version = reader.u16le()
        let umid = reader.bytes(64)
        if version >= 1 { info.umid = umid }
        if version >= 2 {
            func value() -> Double? {
                let raw = reader.u16le()
                return raw == 0x7FFF ? nil : Double(Int16(bitPattern: raw)) / 100
            }
            info.loudness = value()
            info.loudnessRange = value()
            info.maxTruePeak = value()
            info.maxMomentary = value()
            info.maxShortTerm = value()
        }
        if payload.count > fixedSize { info.codingHistory = text(payload.dropFirstData(fixedSize)) }
        return info
    }

    private static func text(_ data: Data) -> String {
        let trimmed = Data(data.prefix { $0 != 0 })
        let value = String(data: trimmed, encoding: .utf8) ?? String(data: trimmed, encoding: .isoLatin1) ?? ""
        return value.trimmingCharacters(in: .whitespaces)
    }

    // MARK: Writing

    /// The chunk's payload. The format asks for ASCII: accents are dropped, other characters left out.
    func payload() -> Data {
        var writer = ByteWriter()
        func field(_ value: String, _ length: Int) {
            let bytes = Data(Self.ascii(value).utf8.prefix(length))
            writer.append(bytes + Data(count: length - bytes.count))
        }
        field(description, 256)
        field(originator, 32)
        field(originatorReference, 32)
        field(originationDate, 10)
        field(originationTime, 8)
        writer.u32le(UInt32(timeReference & 0xFFFF_FFFF))
        writer.u32le(UInt32(timeReference >> 32))
        writer.u16le(2)
        writer.append(umid.prefix(64) + Data(count: max(0, 64 - umid.count)))
        // Loudness values in hundredths; 0x7FFF where there's no value.
        for value in [loudness, loudnessRange, maxTruePeak, maxMomentary, maxShortTerm] {
            let hundredths = value.flatMap { $0.isFinite ? Int16(clamping: Int(($0 * 100).rounded())) : nil }
            writer.u16le(hundredths.map { UInt16(bitPattern: $0) } ?? 0x7FFF)
        }
        writer.append(Data(count: 180))
        writer.ascii(Self.ascii(codingHistory))
        // RIFF chunks are padded to even sizes; a trailing zero ends the coding history.
        if writer.data.count & 1 == 1 { writer.u8(0) }
        return writer.data
    }

    static func ascii(_ text: String) -> String {
        let folded = text.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        return String(String.UnicodeScalarView(folded.unicodeScalars.filter { $0.isASCII && ($0.value >= 0x20 || $0 == "\r" || $0 == "\n") }))
    }

    /// Puts the chunk into a WAV, RF64 or BW64 file. It goes into the filler Core Audio leaves before the audio when it
    /// fits there, so the file keeps its size and the chunk comes before the data, where every reader looks; otherwise
    /// it's added at the end of a RIFF file. Returns false when there's no room: an RF64 file without enough filler.
    static func write(_ info: BroadcastInfo, to url: URL) throws -> Bool {
        let file = try FileReader(url: url)
        let head = file.read(at: 0, count: 12)
        guard head.hasPrefix("WAVE", at: 8) else { return false }
        let chunks = ChunkTags.chunks(file, bigEndian: false)
        let payload = info.payload()
        let needed = UInt64(8 + payload.count)
        // The room a chunk takes, with its pad byte: always even, like the payload.
        func space(_ chunk: ChunkTags.Chunk) -> UInt64 { 8 + chunk.size + (chunk.size & 1) }
        let filler = chunks.prefix { $0.id != "data" }.first { Self.fillers.contains($0.id) && space($0) >= needed }

        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        if let filler {
            let space = space(filler)
            var bytes = ByteWriter()
            var body = payload
            // Too little left over for another chunk header: the bext chunk takes it as trailing zeros.
            if space > needed, space < needed + 8 { body.append(Data(count: Int(space - needed))) }
            bytes.ascii("bext")
            bytes.u32le(UInt32(body.count))
            bytes.append(body)
            let rest = space - UInt64(bytes.data.count)
            if rest >= 8 {
                bytes.ascii("FLLR")
                bytes.u32le(UInt32(rest - 8))
                bytes.append(Data(count: Int(rest - 8)))
            }
            try handle.seek(toOffset: filler.offset)
            try handle.write(contentsOf: bytes.data)
            return true
        }
        guard head.hasPrefix("RIFF") else { return false }
        let end = try handle.seekToEnd()
        var start = end
        if end & 1 == 1 { try handle.write(contentsOf: Data([0])); start += 1 }
        let total = start + needed
        guard total - 8 <= UInt64(UInt32.max) else { try handle.truncate(atOffset: end); return false }
        var bytes = ByteWriter()
        bytes.ascii("bext")
        bytes.u32le(UInt32(payload.count))
        bytes.append(payload)
        try handle.write(contentsOf: bytes.data)
        try handle.seek(toOffset: 4)
        var size = ByteWriter()
        size.u32le(UInt32(total - 8))
        try handle.write(contentsOf: size.data)
        return true
    }
}
