import Foundation

/// The text of the help window: what the settings do, in the order the settings panel shows them. The panel itself
/// carries no explanations, so a new or changed setting is explained here.
public enum HelpGuide {
    public struct Topic: Identifiable, Equatable, Sendable {
        public let title: String
        public let text: String
        public var id: String { title }
    }

    public struct Section: Identifiable, Equatable, Sendable {
        public let title: String
        /// SF Symbol for the sidebar.
        public let symbol: String
        public let topics: [Topic]
        public var id: String { title }
    }

    /// The sections with a topic holding every word of `search` in its title, its text or its section's title; only
    /// those topics. Everything for an empty search.
    public static func matching(_ search: String) -> [Section] {
        let words = search.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return sections }
        return sections.compactMap { section in
            let topics = section.topics.filter { topic in
                words.allSatisfy { word in [topic.title, topic.text, section.title].contains { $0.localizedStandardContains(word) } }
            }
            return topics.isEmpty ? nil : Section(title: section.title, symbol: section.symbol, topics: topics)
        }
    }

    private static func section(_ title: String, _ symbol: String, _ topics: KeyValuePairs<String, String>) -> Section {
        Section(title: title, symbol: symbol, topics: topics.map { Topic(title: $0.key, text: $0.value) })
    }

    public static let sections: [Section] = [
        section("Converting", "arrow.triangle.2.circlepath", [
            "Convert files": "Drop files or folders on the window, choose a format in the bar at the bottom and press Convert. The originals stay as they are.",
            "Same as Source": "Keeps each file's format, for when you only want to process files. Lossless files keep their bit depth, compressed files about their bit rate; encoding them again loses a little quality. Files in formats Recast can't write are saved as WAV or FLAC.",
            "Results": "When a file is done, its row shows the new file and its size. Point at the ⓘ in the row to see what else changed, such as the level or the sample rate.",
            "Presets": "A preset holds the format and all sound settings, but not where files go. Choose or save one at the top of the settings, or in the format menu.",
            "Order of processing": "The settings are applied from top to bottom, from Audio to Volume. Dither comes last, when the file is written.",
        ]),
        section("Format", "waveform", [
            "Bit depth": "“Same as source” keeps each file's bit depth; compressed sources become 24-bit. FLAC stores up to 24 bits.",
            "µ-law and A-law": "8-bit telephone formats, usually at 8 kHz mono.",
            "Faster encoding (FLAC)": "Takes less time and makes slightly larger files. The sound is the same.",
            "Broadcast WAV": "Adds a bext chunk (EBU Tech 3285) with description, originator, date, time reference, loudness and coding history. Files that already have one keep it either way.",
            "MP3": "Encoded with LAME 3.100. Variable bit rate gives the best quality for the size; constant bit rate suits old players. Joint stereo saves bits on what both channels share: turn it off only for material with very different channels.",
            "AAC": "Apple's encoder, saved as .m4a. AAC-LC suits most uses, HE-AAC low bit rates, and HE-AAC v2 stereo at the lowest. Constrained variable is the mode Apple Music uses.",
            "M4B Audiobook": "AAC in an .m4b file: Books and audiobook players remember where you stopped. For speech, 64 kbps or HE-AAC is plenty.",
            "Ogg Vorbis": "Encoded with libvorbis 1.3.7. Quality 6 is about 192 kbps.",
            "Opus": "Apple's encoder in an Ogg file. Opus always plays at 48 kHz, so other sample rates are converted.",
            "IMA ADPCM": "A quarter of the size of 16-bit audio, at one fixed quality, mono or stereo, in a CAF file. Apple's audio frameworks play it; few other players open it.",
        ]),
        section("Audio", "slider.horizontal.3", [
            "Sample rate": "Converted with Apple's mastering-quality converter. Formats that don't allow a rate use the closest one they do.",
            "Channels": "Stereo to mono averages the two channels. Surround is mixed down with the standard ITU levels.",
            "Dither": "Adds a trace of noise when samples are rounded to fewer bits, so quiet passages fade out smoothly. It's skipped when nothing changes.",
            "Noise shaping": "Moves the dither noise to where it's hardest to hear, at 44.1 and 48 kHz.",
        ]),
        section("Processing", "wand.and.sparkles", [
            "Swap left and right": "Exchanges the two channels of stereo files.",
            "Invert polarity": "Turns the waveform upside down. With Align for layering, each file's first strong swing then goes down instead of up.",
            "Remove DC offset": "Centres a waveform that sits above or below zero, which wastes headroom and can click at the start and end. Always on with Align for layering.",
            "High-pass": "Cuts rumble and handling noise below the frequency, by 24 dB per octave.",
            "Low-pass": "Cuts hiss and everything else above the frequency, by 24 dB per octave.",
        ]),
        section("Audio Units", "puzzlepiece.extension", [
            "Add a plugin": "Add lists the effects installed on this Mac. They run from top to bottom; the menu next to each one moves or removes it. Their settings are saved with presets.",
            "Set it by ear": "Edit… opens the plugin's window. The bar at its top plays a file from your list through this plugin only, over and over with a second's pause.",
            "Keep effect tails": "Lets reverbs and echoes ring out after the end instead of stopping at the file's length.",
            "When a plugin fails": "Each plugin runs in a process of its own, so one that crashes stops only that file. View › Show Plugin Log says what happened.",
        ]),
        section("Trim and Fades", "scissors", [
            "Align for layering": "For one-shots such as hits, footsteps and drums, so layered sounds add up instead of cancelling. Starts each file on the zero crossing just before the hit, and turns it over if its first strong swing goes down. Removes DC offset and trims the start too.",
            "Trim silence": "Cuts everything before the first and after the last sample above the “Silence below” level.",
            "Fades": "A smooth curve that starts and ends silent.",
            "Add silence": "Added after the fades, so they don't touch it.",
        ]),
        section("Volume", "speaker.wave.2", [
            "Match loudness": "Measures each file's loudness (EBU R128) and sets it to the target, without letting the peaks pass the limit. Without the limiter, a file that can't get louder without going over stays a little quieter. Common targets: −14 LUFS for Spotify, YouTube and Tidal, −16 for Apple Music and podcasts, −23 for European and −24 for US broadcast.",
            "Normalize peaks": "Raises or lowers each file so its loudest sample sits at the level you set.",
            "Change by": "The same change for every file. Without the limiter, samples pushed past full scale are clipped.",
            "Limiter": "Keeps true peaks under the limit by turning the loudest moments down smoothly. With Match loudness, every file then reaches the target.",
        ]),
        section("Tags and Output", "folder", [
            "Tags": "Title, artist, album, cover art and the other tags are copied to the new file, as far as its format can hold them.",
            "Keep folder structure": "Recreates dropped folders inside the destination folder.",
            "If a file exists": "Keep both adds a number to the new file, Replace replaces the old one, Skip leaves it. An original is never replaced: the new file gets a number instead.",
            "File name": "Combine tags and text, such as {track} {title}. The + menu inserts tags, and the example below shows the result.",
        ]),
    ]
}
