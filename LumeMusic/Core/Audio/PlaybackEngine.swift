import AVFoundation
import LumeCore

struct EngineItem: Sendable, Equatable {
    let id: UUID
    let url: URL
    /// Linear loudness gain (ReplayGain).
    let gain: Float
}

/// Two-deck AVAudioEngine: gapless on one node, crossfade across both.
///
/// player A/B -> mixer -> 10-band EQ -> time pitch -> peak limiter -> output
@MainActor
final class PlaybackEngine {
    private final class Deck {
        let node = AVAudioPlayerNode()
        var file: AVAudioFile?
        var item: EngineItem?
        /// Player-timeline frame where the audible segment began.
        var segmentBase: AVAudioFramePosition = 0
        /// File frame that segment started from (after a seek).
        var startFrame: AVAudioFramePosition = 0
        var token = 0
        /// A second file appended to this node for a gapless hand-over.
        var queued: (item: EngineItem, file: AVAudioFile, token: Int)?
    }

    private let engine = AVAudioEngine()
    private let decks = [Deck(), Deck()]
    private var active = 0
    private let mixer = AVAudioMixerNode()
    private let eq = AVAudioUnitEQ(numberOfBands: Equalizer.frequencies.count)
    private let timePitch = AVAudioUnitTimePitch()
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    private var tokenCounter = 0
    private var fade: (start: AVAudioFramePosition, length: AVAudioFramePosition)?
    private var lastPosition: Double = 0
    private(set) var isPlaying = false

    var crossfade: Double = 0
    var gapless = true
    /// The item to play after the current one, or nil to stop there.
    var nextProvider: (() -> EngineItem?)?
    /// The given item has become the audible one without a manual command.
    var onAdvance: ((EngineItem) -> Void)?
    var onFinish: (() -> Void)?

    private var deck: Deck { decks[active] }
    private var other: Deck { decks[1 - active] }

    var currentItem: EngineItem? { deck.item }
    var duration: Double { deck.file.map { Double($0.length) / $0.processingFormat.sampleRate } ?? 0 }
    var outputMixer: AVAudioMixerNode {
        connectOutput()
        return engine.mainMixerNode
    }
    private var outputConnected = false

    private let offline: Bool

    /// `offline` renders into buffers instead of the speaker, so tests can inspect the signal.
    init(offline: Bool = false) {
        self.offline = offline
        if offline, let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2) {
            try? engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        }
        for d in decks { engine.attach(d.node) }
        engine.attach(mixer)
        engine.attach(eq)
        engine.attach(timePitch)
        engine.attach(limiter)
        for (band, frequency) in zip(eq.bands, Equalizer.frequencies) {
            band.filterType = .parametric
            band.frequency = frequency
            band.bandwidth = 1
            band.gain = 0
            band.bypass = false
        }
        eq.bypass = true
        connectChain()
    }

    private func connectChain() {
        engine.connect(mixer, to: eq, format: nil)
        engine.connect(eq, to: timePitch, format: nil)
        engine.connect(timePitch, to: limiter, format: nil)
        if outputConnected { engine.connect(limiter, to: engine.mainMixerNode, format: nil) }
    }

    /// Reaching the output starts the audio hardware, so it waits until sound is needed, not app launch.
    private func connectOutput() {
        guard !outputConnected else { return }
        outputConnected = true
        engine.connect(limiter, to: engine.mainMixerNode, format: nil)
    }

    // MARK: Processing

    func setEqualizer(enabled: Bool, gains: [Float], preamp: Float) {
        for (band, gain) in zip(eq.bands, Equalizer.clamp(gains)) { band.gain = gain }
        eq.globalGain = preamp
        eq.bypass = !enabled
    }

    var rate: Float {
        get { timePitch.rate }
        set {
            timePitch.rate = min(max(newValue, 0.5), 2)
            timePitch.bypass = abs(timePitch.rate - 1) < 0.001
        }
    }

    /// Offline mode only: renders and returns the RMS level of the output.
    func renderRMS(frames: Int) throws -> Float {
        guard offline, let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096) else { return 0 }
        var sum: Float = 0
        var count = 0
        while count < frames {
            guard try engine.renderOffline(4096, to: buffer) == .success, let data = buffer.floatChannelData else { break }
            for i in 0..<Int(buffer.frameLength) { sum += data[0][i] * data[0][i] }
            count += Int(buffer.frameLength)
        }
        return count > 0 ? (sum / Float(count)).squareRoot() : 0
    }

    /// Offline mode only: consumes audio as fast as a speaker would, so playback moves forward.
    func renderSilently(seconds: Double) {
        guard offline, engine.isRunning,
              let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 4096) else { return }
        var remaining = Int(seconds * engine.manualRenderingFormat.sampleRate)
        while remaining > 0 {
            let frames = AVAudioFrameCount(min(remaining, 4096))
            guard (try? engine.renderOffline(frames, to: buffer)) == .success else { return }
            remaining -= Int(frames)
        }
    }

    // MARK: Transport

    func load(_ item: EngineItem, at seconds: Double = 0, autoplay: Bool) throws {
        let file = try AVAudioFile(forReading: item.url)
        stopDecks()
        let d = deck
        connect(d, format: file.processingFormat)
        d.file = file
        d.item = item
        schedule(d, from: AVAudioFramePosition(seconds * file.processingFormat.sampleRate))
        lastPosition = seconds
        isPlaying = false
        if autoplay { try play() }
    }

    func play() throws {
        guard deck.file != nil else { return }
        if !offline { try AVAudioSession.sharedInstance().setActive(true) }
        connectOutput()
        if !engine.isRunning { try engine.start() }
        deck.node.play()
        if fade != nil { other.node.play() }
        isPlaying = true
    }

    func pause() {
        lastPosition = position
        decks.forEach { $0.node.pause() }
        engine.pause()
        isPlaying = false
    }

    func stop() {
        stopDecks()
        engine.stop()
        deck.file = nil
        deck.item = nil
        lastPosition = 0
        isPlaying = false
    }

    func seek(to seconds: Double) {
        guard let file = deck.file else { return }
        let wasPlaying = isPlaying
        let target = min(max(seconds, 0), max(duration - 0.1, 0))
        finishFade()
        let d = deck
        cancel(d)
        schedule(d, from: AVAudioFramePosition(target * file.processingFormat.sampleRate))
        lastPosition = target
        if wasPlaying && engine.isRunning { d.node.play() }
    }

    /// Forgets a queued gapless file after the queue was edited.
    func invalidateNext() {
        if deck.queued != nil { seek(to: position) }
    }

    /// Rebuilds the graph after a hardware route or format change.
    func recoverFromConfigurationChange() {
        let resume = isPlaying
        let time = lastPosition
        guard let item = deck.item else { return }
        stopDecks()
        engine.stop()
        connectChain()
        try? load(item, at: time, autoplay: resume)
    }

    var position: Double {
        guard isPlaying, let file = deck.file,
              let rendered = deck.node.lastRenderTime, rendered.isSampleTimeValid,
              let time = deck.node.playerTime(forNodeTime: rendered) else { return lastPosition }
        let frames = time.sampleTime - deck.segmentBase + deck.startFrame
        return min(max(Double(frames) / file.processingFormat.sampleRate, 0), duration)
    }

    // MARK: Scheduling

    private func connect(_ d: Deck, format: AVAudioFormat) {
        engine.disconnectNodeOutput(d.node)
        engine.connect(d.node, to: mixer, fromBus: 0, toBus: d === decks[0] ? 0 : 1, format: format)
    }

    private func schedule(_ d: Deck, from frame: AVAudioFramePosition) {
        guard let file = d.file, let item = d.item else { return }
        let start = min(max(frame, 0), max(file.length - 1, 0))
        d.startFrame = start
        d.segmentBase = 0
        d.queued = nil
        d.node.volume = item.gain
        tokenCounter += 1
        d.token = tokenCounter
        d.node.scheduleSegment(file, startingFrame: start, frameCount: AVAudioFrameCount(file.length - start), at: nil,
                               completionCallbackType: completionType, completionHandler: completion(token: tokenCounter))
    }

    /// Offline there is no speaker to "play back" on, so rendering is the end of a file.
    private var completionType: AVAudioPlayerNodeCompletionCallbackType { offline ? .dataRendered : .dataPlayedBack }

    /// Completion handlers arrive on an audio thread, so they only hop to the main actor.
    private nonisolated func completion(token: Int) -> @Sendable (AVAudioPlayerNodeCompletionCallbackType) -> Void {
        { [weak self] _ in
            Task { @MainActor in self?.segmentFinished(token: token) }
        }
    }

    private func segmentFinished(token: Int) {
        // Stale callbacks (after stop, seek or a skip) no longer match.
        guard let d = decks.first(where: { $0.token == token }) else { return }
        if d !== deck { return }
        if let queued = d.queued, let file = d.file {
            d.segmentBase += file.length - d.startFrame
            d.startFrame = 0
            d.file = queued.file
            d.item = queued.item
            d.token = queued.token
            d.queued = nil
            d.node.volume = queued.item.gain
            onAdvance?(queued.item)
        } else if let next = nextProvider?() {
            do {
                try load(next, autoplay: true)
                onAdvance?(next)
            } catch {
                pause()
                onFinish?()
            }
        } else {
            lastPosition = duration
            pause()
            onFinish?()
        }
    }

    private func cancel(_ d: Deck) {
        d.token = 0
        d.queued = nil
        d.node.stop()
    }

    private func stopDecks() {
        fade = nil
        decks.forEach(cancel)
    }

    // MARK: Transitions

    /// Call a few times per second while playing.
    func tick() {
        guard isPlaying else { return }
        lastPosition = position
        if fade != nil {
            updateFade()
            return
        }
        guard let file = deck.file, deck.queued == nil else { return }
        let remaining = duration - lastPosition
        guard remaining > 0, remaining < max(crossfade, 0) + 6, let next = nextProvider?(),
              let nextFile = try? AVAudioFile(forReading: next.url) else { return }
        let nextDuration = Double(nextFile.length) / nextFile.processingFormat.sampleRate
        let style = TransitionPlanner.style(crossfade: crossfade, gapless: gapless,
                                            sameAudioFormat: nextFile.processingFormat == file.processingFormat,
                                            currentDuration: duration, nextDuration: nextDuration)
        switch style {
        case .gapless:
            // The node applies one volume to both files; it switches at the boundary.
            tokenCounter += 1
            deck.queued = (next, nextFile, tokenCounter)
            deck.node.scheduleFile(nextFile, at: nil, completionCallbackType: completionType,
                                   completionHandler: completion(token: tokenCounter))
        case .crossfade(let seconds):
            guard remaining <= seconds else { return }
            startFade(to: next, file: nextFile, seconds: remaining)
        case .sequential:
            break
        }
    }

    private func startFade(to item: EngineItem, file: AVAudioFile, seconds: Double) {
        let incoming = other
        cancel(incoming)
        connect(incoming, format: file.processingFormat)
        incoming.file = file
        incoming.item = item
        schedule(incoming, from: 0)
        incoming.node.volume = 0
        incoming.node.play()
        active = 1 - active
        lastPosition = 0
        fade = (start: 0, length: AVAudioFramePosition(seconds * file.processingFormat.sampleRate))
        onAdvance?(item)
    }

    private func updateFade() {
        guard let fade, let file = deck.file else { return }
        let progress = Double(position * file.processingFormat.sampleRate) / Double(max(fade.length, 1))
        if progress >= 1 {
            finishFade()
            return
        }
        let gains = TransitionPlanner.gains(progress: progress)
        other.node.volume = (other.item?.gain ?? 1) * gains.out
        deck.node.volume = (deck.item?.gain ?? 1) * gains.in
    }

    private func finishFade() {
        guard fade != nil else { return }
        fade = nil
        cancel(other)
        deck.node.volume = deck.item?.gain ?? 1
    }
}
