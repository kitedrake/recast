import AppKit
import RecastCore
import SwiftUI

/// Every setting, grouped. The bar covers the common choices; this is for the rest.
struct SettingsInspector: View {
    @Environment(AppModel.self) private var model

    /// Snapshot mode scrolls the panel to a section by posting this with the section's ID ("top" or "processing").
    static let scrollRequest = Notification.Name("RecastScrollSettings")

    var body: some View {
        @Bindable var model = model
        ScrollViewReader { proxy in
            form($model.settings)
                .onReceive(NotificationCenter.default.publisher(for: Self.scrollRequest)) { note in
                    if let id = note.object as? String { proxy.scrollTo(id, anchor: .top) }
                }
        }
    }

    private func form(_ settings: Binding<ConversionSettings>) -> some View {
        Form {
            Section {
                LabeledContent("Preset") { PresetMenu() }
            }
            .id("top")
            formatSection(settings)
            audioSection(settings)
            processingSection(settings)
                .id("processing")
            pluginsSection(settings)
                .id("plugins")
            volumeSection(settings)
            Section("Tags") {
                Toggle("Copy tags", isOn: settings.copyTags)
                Toggle("Copy cover art", isOn: settings.copyArtwork)
                    .disabled(!settings.wrappedValue.copyTags)
                Toggle("Keep original file dates", isOn: settings.keepFileDates)
            }
            outputSection(settings)
        }
        .formStyle(.grouped)
        .disabled(model.isConverting)
    }

    // MARK: Format

    @ViewBuilder
    private func formatSection(_ settings: Binding<ConversionSettings>) -> some View {
        let value = settings.wrappedValue
        Section {
            Picker(selection: Binding<OutputFormat?>(get: { value.keepFormat ? nil : value.format }, set: { format in
                settings.wrappedValue.keepFormat = format == nil
                if let format { settings.wrappedValue.format = format }
            })) {
                Text("Same as source").tag(OutputFormat?.none)
                Section("Lossless") { ForEach(OutputFormat.lossless) { Text($0.title).tag(Optional($0)) } }
                Section("Compressed") { ForEach(OutputFormat.compressed) { Text($0.title).tag(Optional($0)) } }
            } label: {
                InfoLabel("Format", formatInfo(value))
            }
            switch value.keepFormat ? nil : value.format {
            case nil:
                EmptyView()
            case .wav, .aiff, .caf, .flac, .alac:
                Picker(selection: Binding(get: { value.selectedDepth }, set: { settings.wrappedValue.setDepth($0) })) {
                    ForEach(value.format.bitDepths.filter { !$0.isCompanded }) { Text($0.title).tag($0) }
                    if value.format.bitDepths.contains(where: \.isCompanded) {
                        Divider()
                        ForEach(value.format.bitDepths.filter(\.isCompanded)) { Text($0.title).tag($0) }
                    }
                } label: {
                    InfoLabel("Bit depth", depthInfo(value.format))
                }
                if value.format == .flac {
                    Toggle("Faster encoding", isOn: settings.flacFast)
                }
                if value.format == .wav {
                    Toggle(isOn: settings.broadcastWAV) {
                        InfoLabel("Broadcast WAV", "Adds a bext chunk (EBU Tech 3285): description, originator, date, time reference, loudness and coding history. Files that already have one keep it either way.")
                    }
                    .disabled(value.pcmDepth.isCompanded)
                }
            case .mp3:
                Picker(selection: settings.mp3Mode) { ForEach(MP3Mode.allCases) { Text($0.title).tag($0) } } label: {
                    InfoLabel("Mode", "Variable bit rate gives the best quality for the size; constant bit rate suits old players.")
                }
                if value.mp3Mode == .vbr {
                    Picker("Quality", selection: settings.mp3VBRQuality) {
                        ForEach(0...9, id: \.self) { level in
                            Text(level == 0 ? "V0 (best, about 245 kbps)" : level == 2 ? "V2 (about 190 kbps)" : level == 4 ? "V4 (about 165 kbps)" : "V\(level)").tag(level)
                        }
                    }
                } else {
                    bitRatePicker(settings.mp3Bitrate, [32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320])
                }
                Toggle(isOn: settings.mp3JointStereo) {
                    InfoLabel("Joint stereo", "Saves bits on what both channels share. Turn off only for material with very different channels.")
                }
            case .aac, .m4b:
                Picker(selection: settings.aacProfile) { ForEach(AACProfile.allCases) { Text($0.title).tag($0) } } label: {
                    InfoLabel("Profile", "AAC-LC suits most uses. HE-AAC is for low bit rates; HE-AAC v2 is for stereo at the lowest.")
                }
                Picker(selection: settings.aacMode) { ForEach(AACMode.allCases) { Text($0.title).tag($0) } } label: {
                    InfoLabel("Mode", "Constrained variable is what Apple Music uses.")
                }
                if value.aacMode == .vbr {
                    LabeledContent("Quality") {
                        Slider(value: Binding(get: { Double(value.aacVBRQuality) }, set: { settings.wrappedValue.aacVBRQuality = Int($0.rounded()) }),
                               in: 0...127, step: 1) {
                            EmptyView()
                        } minimumValueLabel: { Text("Smaller").font(.caption) } maximumValueLabel: { Text("Better").font(.caption) }
                    }
                } else {
                    bitRatePicker(settings.aacBitrate, value.aacProfile.bitRates)
                }
            case .vorbis:
                Picker("Mode", selection: settings.vorbisMode) { ForEach(VorbisMode.allCases) { Text($0.title).tag($0) } }
                if value.vorbisMode == .quality {
                    LabeledContent {
                        HStack {
                            Slider(value: settings.vorbisQuality, in: -1...10, step: 1)
                            Text(String(Int(value.vorbisQuality)))
                                .monospacedDigit()
                                .frame(width: 22, alignment: .trailing)
                        }
                    } label: {
                        InfoLabel("Quality", "Quality 6 is about 192 kbps.")
                    }
                } else {
                    bitRatePicker(settings.vorbisBitrate, [64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 500])
                }
            case .opus:
                bitRatePicker(settings.opusBitrate, [24, 32, 48, 64, 96, 128, 160, 192, 256, 320, 384, 510])
            case .ima4:
                EmptyView() // one fixed quality
            }
        } header: {
            Text("Format")
        }
    }

    private func formatInfo(_ settings: ConversionSettings) -> String {
        if settings.keepFormat {
            return "Each file keeps its format: lossless files their bit depth, compressed files about their bit rate (encoding them again loses a little quality). Files in formats Recast can't write are saved as WAV or FLAC."
        }
        switch settings.format {
        case .wav, .aiff, .caf, .alac, .flac:
            return settings.format.summary
        case .mp3:
            return "Plays everywhere. Encoded with LAME 3.100."
        case .aac:
            return "Better than MP3 at the same size. Apple's AAC encoder, saved as .m4a."
        case .vorbis:
            return "Open format, used by games. Encoded with libvorbis 1.3.7."
        case .opus:
            return "The best quality at low bit rates. Apple's Opus encoder in an Ogg file. Opus always plays at 48 kHz, so other rates are resampled."
        case .m4b:
            return "Apple's AAC encoder, saved as an .m4b audiobook: Books and audiobook players remember where you stopped. Uses the AAC settings; for speech, 64 kbps or HE-AAC is plenty."
        case .ima4:
            return "Apple's IMA ADPCM in a CAF file: a quarter of the size of 16-bit audio, at one fixed quality, mono or stereo. Apple's audio frameworks play it; few other players open it."
        }
    }

    private func depthInfo(_ format: OutputFormat) -> String {
        var text = "“Same as source” keeps each file's bit depth; compressed sources become 24-bit."
        if format == .flac { text += " FLAC stores up to 24 bits." }
        if format.isPCM { text += " µ-law and A-law are 8-bit telephone formats, usually at 8 kHz mono." }
        return text
    }

    private func bitRatePicker(_ binding: Binding<Int>, _ rates: [Int]) -> some View {
        Picker("Bit rate", selection: binding) {
            ForEach(rates.contains(binding.wrappedValue) ? rates : (rates + [binding.wrappedValue]).sorted(), id: \.self) { rate in
                Text("\(rate) kbps").tag(rate)
            }
        }
    }

    // MARK: Audio

    @ViewBuilder
    private func audioSection(_ settings: Binding<ConversionSettings>) -> some View {
        let value = settings.wrappedValue
        let allRates: [Double] = [8000, 11025, 16000, 22050, 24000, 32000, 44100, 48000, 88200, 96000, 176400, 192000]
        let rates = value.keepFormat ? allRates : value.format.sampleRates.map { allowed in allRates.filter(allowed.contains) } ?? allRates
        Section {
            Picker(selection: settings.sampleRate) {
                Text("Same as source").tag(Double?.none)
                Divider()
                ForEach(rates, id: \.self) { rate in Text(ConversionSettings.rateText(rate)).tag(Double?.some(rate)) }
            } label: {
                InfoLabel("Sample rate", "Converted with Apple's mastering-quality converter.")
            }
            .onChange(of: value.format) { _, format in
                if !settings.wrappedValue.keepFormat, let rate = settings.wrappedValue.sampleRate, let allowed = format.sampleRates, !allowed.contains(rate) {
                    settings.wrappedValue.sampleRate = nil
                }
            }
            Picker(selection: settings.channels) {
                ForEach(ChannelMode.allCases) { Text($0.title).tag($0) }
            } label: {
                InfoLabel("Channels", "Stereo to mono averages the channels; surround is mixed down with the standard ITU levels.")
            }
            if usesIntegerSamples(value) {
                Toggle(isOn: settings.dither) {
                    InfoLabel("Dither", "Adds a trace of noise when samples are rounded to fewer bits, so quiet passages fade out smoothly. It's skipped when nothing changes.")
                }
                Toggle(isOn: settings.noiseShaping) {
                    InfoLabel("Noise shaping", "Moves the dither noise to where it's hardest to hear (44.1 and 48 kHz).")
                }
                .disabled(!value.dither)
            }
        } header: {
            Text("Audio")
        }
    }

    private func usesIntegerSamples(_ settings: ConversionSettings) -> Bool {
        settings.keepFormat || (settings.format.isLossless && settings.selectedDepth != .float32 && settings.selectedDepth != .int32
            && !settings.selectedDepth.isCompanded)
    }

    // MARK: Processing

    @ViewBuilder
    private func processingSection(_ settings: Binding<ConversionSettings>) -> some View {
        let value = settings.wrappedValue
        Section {
            Toggle(isOn: settings.alignForLayering) {
                InfoLabel("Align for layering", "For one-shots such as hits, footsteps and drums: starts each file on the zero crossing just before the hit and flips it if its first strong swing goes down, so layered sounds add up instead of cancelling. Removes DC offset and trims the start too.")
            }
            // Aligning always trims the start, so the picker shows what happens and offers only what's possible.
            Picker(selection: Binding(get: { value.appliedTrim }, set: { settings.wrappedValue.trim = $0 })) {
                ForEach(TrimMode.allCases.filter { !value.alignForLayering || $0.trimsStart }) { Text($0.title).tag($0) }
            } label: {
                InfoLabel("Trim silence", "Cuts everything before the first and after the last sample above the level you set.")
            }
            if value.appliedTrim != .off {
                LabeledContent("Silence below") {
                    NumberField(value: settings.trimThreshold, range: -96...(-20), step: 6, unit: "dB")
                }
            }
            LabeledContent {
                NumberField(value: settings.fadeInMS, range: 0...60000, step: 10, unit: "ms", width: 64)
            } label: {
                InfoLabel("Fade in", "Fades use a smooth curve that starts and ends silent.")
            }
            LabeledContent("Fade out") { NumberField(value: settings.fadeOutMS, range: 0...60000, step: 10, unit: "ms", width: 64) }
            LabeledContent {
                HStack(spacing: 8) {
                    if value.highPass { NumberField(value: settings.highPassFrequency, range: 10...2000, step: 10, unit: "Hz") }
                    Toggle("High-pass", isOn: settings.highPass).labelsHidden().toggleStyle(.switch)
                }
            } label: {
                InfoLabel("High-pass", "Cuts rumble and handling noise below the frequency (24 dB per octave).")
            }
            LabeledContent {
                HStack(spacing: 8) {
                    if value.lowPass { NumberField(value: Binding(get: { value.lowPassFrequency / 1000 }, set: { settings.wrappedValue.lowPassFrequency = $0 * 1000 }),
                                                 range: 1...40, step: 0.5, unit: "kHz") }
                    Toggle("Low-pass", isOn: settings.lowPass).labelsHidden().toggleStyle(.switch)
                }
            } label: {
                InfoLabel("Low-pass", "Cuts hiss and everything else above the frequency (24 dB per octave).")
            }
            Toggle(isOn: Binding(get: { value.removesDCOffset }, set: { settings.wrappedValue.removeDC = $0 })) {
                InfoLabel("Remove DC offset", "Centres a waveform that sits above or below zero, which wastes headroom and can click at the start and end. Always on with Align for layering.")
            }
            .disabled(value.alignForLayering)
            LabeledContent("Add silence before") { NumberField(value: settings.padStartMS, range: 0...60000, step: 100, unit: "ms", width: 64) }
            LabeledContent("Add silence after") { NumberField(value: settings.padEndMS, range: 0...60000, step: 100, unit: "ms", width: 64) }
            Toggle("Swap left and right", isOn: settings.swapChannels)
            Toggle(isOn: settings.invertPolarity) {
                InfoLabel("Invert polarity", "Turns the waveform upside down. With Align for layering, each file's first strong swing goes down instead of up.")
            }
        } header: {
            InfoLabel("Processing", "Always in this order: swap and invert, DC offset, filters, Audio Units, trim, fades, added silence; then the volume.")
        }
    }

    // MARK: Audio Units

    @ViewBuilder
    private func pluginsSection(_ settings: Binding<ConversionSettings>) -> some View {
        let value = settings.wrappedValue
        Section {
            ForEach(Array(value.plugins.enumerated()), id: \.element.id) { index, plugin in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(plugin.name)
                            .lineLimit(1)
                        Text(plugin.manufacturer)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button("Edit…") { model.editPlugin(plugin) }
                        .disabled(plugin.bypassed)
                        .help("Open the plugin's own controls")
                    Toggle("On", isOn: Binding(get: { !plugin.bypassed }, set: { on in
                        if let position = settings.wrappedValue.plugins.firstIndex(where: { $0.id == plugin.id }) {
                            settings.wrappedValue.plugins[position].bypassed = !on
                        }
                    }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .help("Turn the plugin off without removing it")
                    Menu {
                        Button("Move Up") { model.movePlugin(plugin.id, by: -1) }
                            .disabled(index == 0)
                        Button("Move Down") { model.movePlugin(plugin.id, by: 1) }
                            .disabled(index == value.plugins.count - 1)
                        Divider()
                        Button("Remove", role: .destructive) { model.removePlugin(plugin.id) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("More for \(plugin.name)")
                }
            }
            LabeledContent("Add") {
                Menu("Audio Unit") {
                    if model.installedEffects.isEmpty {
                        Text("Looking for Audio Units…")
                    }
                    ForEach(manufacturers, id: \.self) { manufacturer in
                        Menu(manufacturer) {
                            ForEach(model.installedEffects.filter { $0.manufacturer == manufacturer }) { effect in
                                Button(effect.name) { model.addPlugin(effect) }
                            }
                        }
                    }
                }
                .fixedSize()
            }
            if !value.plugins.isEmpty {
                Toggle(isOn: settings.keepPluginTails) {
                    InfoLabel("Keep effect tails", "Lets reverbs and echoes ring out after the end instead of stopping at the file's length.")
                }
            }
        } header: {
            InfoLabel("Audio Units", "Effects installed on this Mac, after the filters and before trimming, top to bottom. Each runs in a process of its own, so a plugin that crashes stops only that file. Their settings are saved with presets.")
        }
        .onAppear { model.loadInstalledEffects() }
    }

    private var manufacturers: [String] {
        var seen = Set<String>()
        return model.installedEffects.map(\.manufacturer).filter { seen.insert($0).inserted }
    }

    // MARK: Volume

    @ViewBuilder
    private func volumeSection(_ settings: Binding<ConversionSettings>) -> some View {
        let value = settings.wrappedValue
        Section {
            Picker(selection: settings.volume) {
                ForEach(VolumeMode.allCases) { Text($0.title).tag($0) }
            } label: {
                InfoLabel("Volume", volumeInfo(value))
            }
            switch value.volume {
            case .none:
                EmptyView()
            case .loudness:
                LabeledContent("Target") {
                    HStack(spacing: 6) {
                        NumberField(value: settings.loudnessTarget, range: -40...0, step: 1, unit: "LUFS")
                        Menu {
                            ForEach([(-14.0, "Spotify, YouTube, Tidal"), (-16, "Apple Music, podcasts"), (-23, "EBU R128 broadcast"), (-24, "US broadcast")], id: \.0) { target, use in
                                Button {
                                    settings.wrappedValue.loudnessTarget = target
                                } label: {
                                    Text("\(Int(target)) LUFS")
                                    Text(use)
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Common targets")
                    }
                }
            case .peak:
                LabeledContent("Peaks at") {
                    NumberField(value: settings.peakTarget, range: -20...0, step: 0.5, unit: "dB")
                }
            case .gain:
                LabeledContent("Change by") {
                    NumberField(value: settings.gainDB, range: -40...40, step: 0.5, unit: "dB")
                }
            }
            Toggle(isOn: settings.limiter) {
                InfoLabel("Limiter", "Keeps true peaks under the limit by turning the loudest moments down smoothly."
                    + (value.volume == .loudness ? " With it, every file reaches the loudness target." : ""))
            }
            if value.volume == .loudness || value.limiter {
                LabeledContent("Peak limit") {
                    NumberField(value: settings.truePeakCeiling, range: -6...0, step: 0.5, unit: "dBTP")
                }
            }
        } header: {
            Text("Volume")
        }
    }

    private func volumeInfo(_ settings: ConversionSettings) -> String? {
        switch settings.volume {
        case .none:
            return nil
        case .loudness:
            return "Measures each file's loudness (EBU R128) and sets it to the target, without letting the peaks pass the limit."
                + (settings.limiter ? "" : " Without the limiter, a file that can't get louder without going over stays a little quieter.")
        case .peak:
            return "Raises or lowers each file so its loudest sample sits at this level."
        case .gain:
            return "The same change for every file." + (settings.limiter ? "" : " Without the limiter, samples pushed past full scale are clipped.")
        }
    }

    // MARK: Output

    @ViewBuilder
    private func outputSection(_ settings: Binding<ConversionSettings>) -> some View {
        let value = settings.wrappedValue
        Section {
            Picker("Save to", selection: Binding(get: { value.destination }, set: { destination in
                if destination == .folder, value.folderPath == nil { model.chooseFolder() } else { settings.wrappedValue.destination = destination }
            })) {
                Text("Next to originals").tag(Destination.nextToOriginal)
                Text("A folder").tag(Destination.folder)
            }
            if value.destination == .folder {
                LabeledContent("Folder") {
                    HStack(spacing: 6) {
                        Text(value.folderPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "None")
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                        Button("Choose…") { model.chooseFolder() }
                    }
                }
                Toggle(isOn: settings.keepFolderStructure) {
                    InfoLabel("Keep folder structure", "Dropped folders are recreated inside the destination folder.")
                }
            }
            Picker(selection: settings.collision) {
                ForEach(CollisionPolicy.allCases) { Text($0.title).tag($0) }
            } label: {
                InfoLabel("If a file exists", "Originals are never replaced; a file of the same name gets a number instead.")
            }
            LabeledContent("File name") {
                HStack(spacing: 6) {
                    TextField("File name", text: settings.namePattern, prompt: Text("{name}"))
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                    Menu {
                        ForEach(OutputPlanner.tokens, id: \.token) { token in
                            Button(token.title) { settings.wrappedValue.namePattern += (value.namePattern.isEmpty || value.namePattern.hasSuffix(" ") ? "" : " ") + token.token }
                        }
                        Divider()
                        Button("Reset to Original Name") { settings.wrappedValue.namePattern = "{name}" }
                    } label: {
                        Image(systemName: "plus.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Insert a tag into the name")
                }
            }
        } header: {
            Text("Output")
        } footer: {
            Text(outputFooter(value))
        }
    }

    private func outputFooter(_ settings: ConversionSettings) -> String {
        var example = AudioTags()
        example.title = "Song"
        example.artist = "Artist"
        example.album = "Album"
        example.track = 1
        example.date = "2024"
        // With "same as source", show what happens to a WAV file.
        let format = settings.keepFormat ? OutputFormat.wav : settings.format
        let name = OutputPlanner.fileName(pattern: settings.namePattern, input: URL(fileURLWithPath: "/Original Name.wav"),
                                          tags: example, format: format)
        return "Example: “\(name).\(format.fileExtension)”"
    }
}

/// An option's name with a small raised ⓘ after it that explains the option, so the panel itself stays short.
struct InfoLabel: View {
    let title: String
    let info: String?

    init(_ title: String, _ info: String?) {
        self.title = title
        self.info = info
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(title)
            if let info { InfoButton(topic: title, info: info) }
        }
    }
}

/// The raised ⓘ: pointing at it shows the text as a tooltip, clicking it as a popover.
struct InfoButton: View {
    let topic: String
    let info: String
    @State private var isShown = false

    var body: some View {
        Button { isShown.toggle() } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                // A larger target than the symbol, without taking more room.
                .padding(5)
                .contentShape(Rectangle())
                .padding(-5)
        }
        .buttonStyle(.plain)
        // Raised like a superscript.
        .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 4 }
        // Readable for options that are off limits right now, and while converting.
        .environment(\.isEnabled, true)
        .help(info)
        .accessibilityLabel("About \(topic)")
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            Text(info)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 250, alignment: .leading)
                .padding(12)
        }
    }
}

/// A number with a stepper and a unit, e.g. "-14 LUFS".
struct NumberField: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let unit: String
    var width: CGFloat = 52

    var body: some View {
        HStack(spacing: 4) {
            TextField("", value: Binding(get: { value }, set: { value = min(range.upperBound, max(range.lowerBound, $0)) }),
                      format: .number.precision(.fractionLength(0...1)))
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: width)
            Text(unit)
                .foregroundStyle(.secondary)
            Stepper("", value: $value, in: range, step: step)
                .labelsHidden()
        }
    }
}

struct PresetMenu: View {
    @Environment(AppModel.self) private var model
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        Menu {
            ForEach(Preset.builtIn) { preset in item(preset) }
            if !model.userPresets.isEmpty {
                Divider()
                ForEach(model.userPresets) { preset in item(preset) }
            }
            Divider()
            Button("Save Current Settings as Preset…") { name = ""; naming = true }
            if !model.userPresets.isEmpty {
                Menu("Delete Preset") {
                    ForEach(model.userPresets) { preset in Button(preset.name) { model.deletePreset(preset) } }
                }
            }
        } label: {
            Text(currentName)
        }
        .menuStyle(.button)
        .buttonStyle(.borderless)
        .fixedSize()
        .help("Apply or save a set of settings")
        .alert("Save Preset", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Save") { model.savePreset(named: name) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves the format, quality, audio, processing, volume and tag settings. Where files go isn't part of a preset.")
        }
    }

    private var currentName: String {
        (Preset.builtIn + model.userPresets).first(where: model.isCurrent)?.name ?? "Custom"
    }

    private func item(_ preset: Preset) -> some View {
        Button {
            model.apply(preset)
        } label: {
            if model.isCurrent(preset) { Image(systemName: "checkmark") }
            Text(preset.name)
        }
    }
}
