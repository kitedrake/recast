import AVFoundation
import AudioToolbox
import Foundation
import Observation

/// Plays a file from the list through one plugin while its window is open, so its settings can be judged by ear.
///
/// The plugin is fed for as long as the preview is awake, with silence when nothing plays: plugins that watch for
/// processing (meters, "processing suspended" notices) see it, and those that take up changed settings only while
/// processing do so. Only this plugin is heard, on the file as it is; the other settings aren't applied.
@MainActor @Observable
public final class PluginPreview {
    /// Silence before the file repeats: room for echoes, and short sounds don't run together.
    static let pause = 1.0

    @ObservationIgnored public let unit: AVAudioUnit
    /// The file loaded last, and its length in seconds.
    public private(set) var url: URL?
    public private(set) var duration = 0.0
    public private(set) var isPlaying = false
    /// Why nothing can be played, in words for the window; nil when all is well.
    public private(set) var problem: String?
    /// Counts moves, so views showing the position notice one while nothing plays.
    private var moves = 0

    @ObservationIgnored let engine = AVAudioEngine()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private let tempo = SteadyTempo()
    @ObservationIgnored private var feeder: PreviewFeeder?
    @ObservationIgnored private var lastPosition = 0.0
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var renderToken: Int?

    /// Connects the plugin and starts feeding it. `offline` renders by hand in that format instead of playing (tests).
    public init(unit: AVAudioUnit, offline: AVAudioFormat? = nil) {
        self.unit = unit
        do {
            if let offline { try engine.enableManualRenderingMode(.offline, format: offline, maximumFrameCount: 4096) }
            let output = engine.outputNode.outputFormat(forBus: 0)
            guard output.sampleRate > 0, output.channelCount > 0 else {
                throw ConversionError.plugin("This Mac has no sound output to play through.")
            }
            let format = try Self.usableFormat(unit.auAudioUnit, rate: output.sampleRate)
            engine.attach(player)
            engine.attach(unit)
            engine.connect(player, to: unit, format: format)
            engine.connect(unit, to: engine.mainMixerNode, format: format)
            tempo.isMoving = false
            tempo.attach(to: unit.auAudioUnit, sampleRate: format.sampleRate)
            let tempo = self.tempo
            renderToken = unit.auAudioUnit.token { flags, _, frames, _ in
                if flags.contains(.unitRenderAction_PostRender), tempo.isMoving { tempo.sampleTime += Double(frames) }
            }
            feeder = PreviewFeeder(player: player, format: format, pause: Self.pause)
        } catch {
            problem = error.localizedDescription
            return
        }
        observers.append(NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.outputChanged() }
        })
        wake()
    }

    /// Stereo, which nearly every effect takes, else mono. Asked of the plugin first: the engine would stop the app
    /// over a format the plugin refuses.
    private static func usableFormat(_ unit: AUAudioUnit, rate: Double) throws -> AVAudioFormat {
        for channels in [2, 1] {
            let format = floatFormat(rate: rate, channels: channels)
            if unit.inputBusses.count > 0, unit.outputBusses.count > 0,
               (try? unit.inputBusses[0].setFormat(format)) != nil, (try? unit.outputBusses[0].setFormat(format)) != nil {
                return format
            }
        }
        throw ConversionError.plugin("This plugin can't play stereo or mono sound at \(ConversionSettings.rateText(rate)).")
    }

    // MARK: Playing

    /// Plays from `seconds` into the file, over and over until paused.
    public func play(_ url: URL, from seconds: Double = 0) {
        guard let feeder else { return }
        guard wake() else { return }
        do {
            let info = try AudioProbe.info(url)
            let start = seconds < info.duration ? max(0, seconds) : 0
            try feeder.start(url, info: info, at: start)
            self.url = url
            duration = info.duration
            lastPosition = start
            problem = nil
            tempo.sampleTime = start * feeder.rate
            tempo.isMoving = true
            // Starting a player on an engine that isn't running stops the app.
            guard engine.isRunning else { return halt() }
            player.play()
            isPlaying = true
        } catch {
            halt()
            problem = error.localizedDescription
        }
    }

    /// Stops where it is; the plugin goes on hearing silence, so echoes ring out.
    public func pausePlaying() {
        lastPosition = position
        halt()
    }

    private func halt() {
        feeder?.stop()
        tempo.isMoving = false
        isPlaying = false
    }

    /// Moves within the file, playing or not.
    public func seek(to seconds: Double) {
        moves += 1
        lastPosition = min(max(0, seconds), duration)
        if isPlaying, let url { play(url, from: lastPosition) }
    }

    /// Picks another file; goes on playing with it if something plays.
    public func choose(_ url: URL) {
        guard url != self.url else { return }
        if isPlaying { return play(url) }
        self.url = url
        duration = (try? AudioProbe.info(url).duration) ?? 0
        lastPosition = 0
        problem = nil
    }

    /// Where in the file it is, in seconds.
    public var position: Double {
        _ = moves
        guard isPlaying, let feeder, let node = player.lastRenderTime, let time = player.playerTime(forNodeTime: node) else { return lastPosition }
        lastPosition = min(duration, feeder.position(after: max(0, time.sampleTime)))
        return lastPosition
    }

    // MARK: Engine

    /// Starts feeding the plugin, if it isn't being fed. Returns whether it is.
    @discardableResult
    public func wake() -> Bool {
        guard feeder != nil else { return false }
        guard !engine.isRunning else { return true }
        do {
            engine.prepare()
            try engine.start()
            return true
        } catch {
            problem = "Couldn't start the sound output: \(error.localizedDescription)"
            return false
        }
    }

    /// Lets the sound output go unless something plays, so a window left open doesn't keep the Mac awake.
    public func rest() {
        if !isPlaying { engine.pause() }
    }

    /// Headphones plugged in, another output chosen: the engine has stopped. Goes on where it was.
    private func outputChanged() {
        let wasPlaying = isPlaying
        halt()
        guard engine.outputNode.outputFormat(forBus: 0).sampleRate > 0 else {
            problem = "This Mac has no sound output to play through."
            return
        }
        engine.connect(engine.mainMixerNode, to: engine.outputNode, format: nil)
        problem = nil
        if wake(), wasPlaying, let url { play(url, from: lastPosition) }
    }

    /// Ends it, before the plugin goes away.
    public func close() {
        halt()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        if let renderToken { unit.auAudioUnit.removeRenderObserver(renderToken) }
        renderToken = nil
        engine.stop()
        feeder = nil
    }

    /// Waits until the feeder has caught up (tests, which render faster than real time).
    func settle() { feeder?.settle() }
}

/// Decodes a file piece by piece into the player, a second or so ahead, and starts over at the end. Decoding is the
/// same as for converting, so whatever Recast converts can be heard.
private final class PreviewFeeder: @unchecked Sendable {
    let rate: Double
    private let player: AVAudioPlayerNode
    private let format: AVAudioFormat
    private let pauseFrames: Int
    private let chunk: AVAudioFrameCount
    private let queue = DispatchQueue(label: "com.kitedrake.recast.preview", qos: .userInitiated)

    // Only on `queue`.
    private var reader: SourceReader?
    private var mixer: ChannelMixer?
    private var decoded: AVAudioPCMBuffer?
    private var run = 0
    private var scheduled: Int64 = 0
    private var silenceLeft = 0
    private var readSinceStart = false

    /// Where in the file (seconds) playing was at which frame since the start: one mark for each time round.
    private let lock = NSLock()
    private var marks: [(frame: Int64, seconds: Double)] = []

    init(player: AVAudioPlayerNode, format: AVAudioFormat, pause: Double) {
        self.player = player
        self.format = format
        rate = format.sampleRate
        pauseFrames = Int(pause * format.sampleRate)
        chunk = AVAudioFrameCount(format.sampleRate / 4)
    }

    /// Stops what plays and fills the player from `seconds` on; the caller starts the player.
    func start(_ url: URL, info: AudioFileInfo, at seconds: Double) throws {
        try queue.sync {
            end()
            let reader = try SourceReader(url: url, rate: rate)
            if seconds > 0 { try check(ExtAudioFileSeek(reader.file, Int64(seconds * info.sampleRate)), "move in") }
            self.reader = reader
            mixer = ChannelMixer.make(from: reader.channels, to: Int(format.channelCount))
            decoded = mixer == nil ? nil : AVAudioPCMBuffer(pcmFormat: floatFormat(rate: rate, channels: reader.channels), frameCapacity: chunk)
            scheduled = 0
            silenceLeft = 0
            readSinceStart = seconds > 0
            lock.withLock { marks = [(0, seconds)] }
            for _ in 0..<4 { scheduleNext() }
        }
    }

    func stop() { queue.sync { end() } }

    func settle() { queue.sync {} }

    private func end() {
        run += 1
        player.stop()
        reader = nil
    }

    private func scheduleNext() {
        guard reader != nil, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { return }
        do {
            guard try fill(buffer) else { return }
        } catch {
            // A damaged file: what was read plays, then it falls silent.
            reader = nil
            return
        }
        scheduled += Int64(buffer.frameLength)
        let run = self.run
        player.scheduleBuffer(buffer, completionCallbackType: .dataConsumed) { [weak self] _ in
            // Also called for buffers thrown away by stop(); those belong to an earlier run.
            guard let self else { return }
            queue.async { if run == self.run { self.scheduleNext() } }
        }
    }

    /// The next piece of the file, or of the pause after it. False when there's nothing to play at all.
    private func fill(_ buffer: AVAudioPCMBuffer) throws -> Bool {
        guard let reader else { return false }
        if silenceLeft == 0 {
            let frames: Int
            if let mixer, let decoded {
                frames = try reader.read(into: decoded)
                if frames > 0 { mixer.process(decoded, into: buffer) }
            } else {
                frames = try reader.read(into: buffer)
            }
            if frames > 0 {
                readSinceStart = true
                return true
            }
            guard readSinceStart else { return false }
            silenceLeft = pauseFrames
        }
        let frames = min(silenceLeft, Int(chunk))
        buffer.frameLength = AVAudioFrameCount(frames)
        for channel in 0..<Int(format.channelCount) { buffer.floatChannelData![channel].update(repeating: 0, count: frames) }
        silenceLeft -= frames
        if silenceLeft == 0 {
            try check(ExtAudioFileSeek(reader.file, 0), "move in")
            readSinceStart = false
            let next = scheduled + Int64(frames)
            // Only a second or so is ever scheduled ahead, so the last few marks are enough.
            lock.withLock { marks = marks.suffix(7) + [(next, 0)] }
        }
        return true
    }

    /// Seconds into the file after playing `frames`; past the end while pausing.
    func position(after frames: Int64) -> Double {
        lock.withLock {
            guard let mark = marks.last(where: { $0.frame <= frames }) ?? marks.first else { return 0 }
            return mark.seconds + Double(max(0, frames - mark.frame)) / rate
        }
    }
}

/// A steady 120 BPM in 4/4, playing from the start, for plugins that follow the host's tempo.
final class SteadyTempo: @unchecked Sendable {
    /// Frames since the start, kept by whoever renders.
    var sampleTime = 0.0
    var isMoving = true

    func attach(to unit: AUAudioUnit, sampleRate: Double) {
        unit.musicalContextBlock = { [self] tempo, numerator, denominator, beat, offset, downbeat in
            let beats = sampleTime / sampleRate * 2
            tempo?.pointee = 120
            numerator?.pointee = 4
            denominator?.pointee = 4
            beat?.pointee = beats
            offset?.pointee = Int((beats.rounded(.up) - beats) * sampleRate / 2)
            downbeat?.pointee = (beats / 4).rounded(.down) * 4
            return true
        }
        unit.transportStateBlock = { [self] flags, position, _, _ in
            flags?.pointee = isMoving ? .moving : []
            position?.pointee = sampleTime
            return true
        }
    }
}
