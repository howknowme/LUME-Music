import AVFoundation
import LumeCore
import Observation
import UIKit

/// Queue, transport, system integration and listening history.
@MainActor @Observable
final class PlayerController {
    private(set) var queue = PlaybackQueue()
    private(set) var current: Track?
    private(set) var isPlaying = false
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    private(set) var errorMessage: String?
    /// Remaining sleep timer seconds; nil when off.
    private(set) var sleepRemaining: Double?
    private(set) var sleepAtTrackEnd = false

    let spectrum = SpectrumAnalyzer()

    @ObservationIgnored private let engine: PlaybackEngine
    /// No audio device is used; tests run on machines that have none.
    @ObservationIgnored private let silent: Bool
    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var prepared: (index: Int, item: EngineItem)?
    @ObservationIgnored private var prepareTask: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var listened: Double = 0
    @ObservationIgnored private var lastTick = Date()
    @ObservationIgnored private var tickCount = 0
    @ObservationIgnored private var resumeAfterInterruption = false
    /// Whether a track that is still loading should start; pause() withdraws it.
    @ObservationIgnored private var pendingAutoplay = false
    @ObservationIgnored var onStateChange: (() -> Void)?

    init(library: LibraryStore, settings: AppSettings, defaults: UserDefaults = .standard, silent: Bool = false) {
        self.silent = silent
        engine = PlaybackEngine(offline: silent)
        self.library = library
        self.settings = settings
        self.defaults = defaults
        if !silent { try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio) }
        engine.nextProvider = { [weak self] in self?.providedNext() }
        engine.onAdvance = { [weak self] item in self?.advanced(to: item) }
        engine.onFinish = { [weak self] in self?.finished() }
        library.onDelete = { [weak self] id in self?.removed(id) }
        applyAudioSettings()
        NowPlayingCenter.configure(player: self)
        observeSession()
        restore()
    }

    // MARK: Commands

    func play(_ tracks: [Track], startAt: Int = 0, shuffle: Bool = false) {
        guard !tracks.isEmpty else { return }
        record(completed: false)
        let start = shuffle ? Int.random(in: 0..<tracks.count) : startAt
        queue.load(tracks.map(\.id), startAt: start, shuffle: shuffle)
        startCurrent(autoplay: true)
    }

    func toggle() { isPlaying ? pause() : resume() }

    func resume() {
        guard current != nil else { return }
        if engine.currentItem == nil {
            startCurrent(autoplay: true, at: position)
            return
        }
        do {
            try engine.play()
            isPlaying = true
            startTimer()
        } catch {
            errorMessage = L("Audio is unavailable right now")
        }
        publish()
    }

    func pause() {
        pendingAutoplay = false
        engine.pause()
        position = engine.currentItem == nil ? position : engine.position
        isPlaying = false
        timer?.cancel()
        timer = nil
        persist()
        publish()
    }

    func next() {
        record(completed: false)
        if queue.advance(automatic: false) == nil {
            pause()
            seek(to: 0)
            return
        }
        startCurrent(autoplay: true)
    }

    func previous() {
        if position > 3 {
            seek(to: 0)
            return
        }
        record(completed: false)
        queue.goBack()
        startCurrent(autoplay: true)
    }

    func seek(to seconds: Double) {
        let target = min(max(seconds, 0), duration)
        engine.seek(to: target)
        position = target
        persist()
        publish()
    }

    func jump(toUpNext offset: Int) {
        record(completed: false)
        queue.jump(to: queue.index + 1 + offset)
        startCurrent(autoplay: true)
    }

    func playNext(_ track: Track) {
        if current == nil { play([track]) } else { queue.playNext(track.id); queueChanged() }
    }

    func addToQueue(_ track: Track) {
        if current == nil { play([track]) } else { queue.append(track.id); queueChanged() }
    }

    func moveUpNext(from: IndexSet, to: Int) {
        queue.moveUpNext(from: from, to: to)
        queueChanged()
    }

    func removeUpNext(at offsets: IndexSet) {
        for offset in offsets.sorted(by: >) { queue.removeUpNext(at: offset) }
        queueChanged()
    }

    var isShuffled: Bool { queue.isShuffled }
    var repeatMode: RepeatMode { queue.repeatMode }

    func toggleShuffle() {
        queue.setShuffle(!queue.isShuffled)
        queueChanged()
    }

    func cycleRepeat() {
        queue.repeatMode = queue.repeatMode.next
        queueChanged()
    }

    func toggleFavorite() {
        guard let current else { return }
        library.toggleFavorite(current)
        publish()
    }

    func setSleepTimer(minutes: Int?) {
        sleepRemaining = minutes.map { Double($0) * 60 }
        sleepAtTrackEnd = false
    }

    func sleepAfterCurrentTrack() {
        sleepRemaining = nil
        sleepAtTrackEnd = true
        engine.invalidateNext()
    }

    func applyAudioSettings() {
        engine.crossfade = settings.crossfade
        engine.gapless = settings.gapless
        engine.rate = Float(settings.playbackRate)
        let preamp = Equalizer.effectivePreamp(gains: settings.eqGains, preamp: settings.eqPreamp, autoHeadroom: settings.eqAutoHeadroom)
        engine.setEqualizer(enabled: settings.eqEnabled, gains: settings.eqGains, preamp: preamp)
        publish()
    }

    func startVisualizer() { spectrum.start(on: engine.outputMixer) }
    func stopVisualizer() { spectrum.stop() }

    // MARK: Loading

    private func gain(for track: Track) async -> Float {
        guard settings.normalize else { return 1 }
        if let tagged = track.replayGainDB { return ReplayGain.linearGain(gainDB: tagged, peak: track.replayPeak) }
        guard let url = try? await AudioConverter.shared.playableURL(source: track.url, format: track.audioFormat, id: track.id),
              let estimate = await AudioConverter.shared.estimatedGain(url: url) else { return 1 }
        // Stored so each file is analysed once.
        track.replayGainDB = estimate
        library.commit()
        return ReplayGain.linearGain(gainDB: estimate, peak: nil)
    }

    private func item(for track: Track) async throws -> EngineItem {
        let url = try await AudioConverter.shared.playableURL(source: track.url, format: track.audioFormat, id: track.id)
        return EngineItem(id: track.id, url: url, gain: await gain(for: track))
    }

    private func startCurrent(autoplay: Bool, at seconds: Double = 0, failures: Int = 0) {
        loadTask?.cancel()
        prepared = nil
        guard let track = library.track(queue.current) else {
            engine.stop()
            current = nil
            isPlaying = false
            position = 0
            duration = 0
            persist()
            publish()
            return
        }
        current = track
        duration = track.duration
        position = seconds
        listened = 0
        errorMessage = nil
        pendingAutoplay = autoplay
        loadTask = Task {
            do {
                let next = try await item(for: track)
                try Task.checkCancellation()
                try engine.load(next, at: seconds, autoplay: pendingAutoplay)
                duration = engine.duration
                isPlaying = pendingAutoplay
                if isPlaying { startTimer() }
                persist()
                publish()
                prepareNext()
            } catch is CancellationError {
            } catch {
                errorMessage = Lf("Could not play “%@”", track.title)
                // Skip damaged files, but never loop over a whole broken queue.
                if failures < 3 && queue.advance(automatic: false) != nil {
                    startCurrent(autoplay: autoplay, failures: failures + 1)
                } else {
                    isPlaying = false
                    publish()
                }
            }
        }
    }

    private func prepareNext() {
        prepareTask?.cancel()
        prepared = nil
        guard !sleepAtTrackEnd, let index = queue.nextIndex(automatic: true), let track = library.track(queue.items[index]) else { return }
        prepareTask = Task {
            guard let item = try? await item(for: track), !Task.isCancelled else { return }
            prepared = (index, item)
        }
    }

    private func providedNext() -> EngineItem? { sleepAtTrackEnd ? nil : prepared?.item }

    private func queueChanged() {
        engine.invalidateNext()
        prepareNext()
        persist()
        publish()
    }

    private func advanced(to item: EngineItem) {
        record(completed: true)
        if let index = prepared?.index, queue.items.indices.contains(index), queue.items[index] == item.id {
            queue.jump(to: index)
        }
        current = library.track(item.id)
        duration = engine.duration
        position = 0
        listened = 0
        persist()
        publish()
        prepareNext()
    }

    private func finished() {
        record(completed: true)
        isPlaying = false
        timer?.cancel()
        timer = nil
        if sleepAtTrackEnd {
            sleepAtTrackEnd = false
            if queue.advance(automatic: false) != nil { startCurrent(autoplay: false) }
        } else if queue.advance(automatic: true) != nil {
            // The next item was not prepared in time (very short file).
            startCurrent(autoplay: true)
        } else {
            position = duration
            publish()
        }
    }

    private func removed(_ id: UUID) {
        let wasCurrent = current?.id == id
        let wasPlaying = isPlaying
        queue.purge(id)
        if wasCurrent {
            engine.stop()
            isPlaying = false
            startCurrent(autoplay: wasPlaying && !queue.isEmpty)
        } else {
            queueChanged()
        }
    }

    // MARK: Time

    private func startTimer() {
        timer?.cancel()
        lastTick = .now
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                self?.tick()
            }
        }
    }

    private func tick() {
        guard isPlaying else { return }
        let now = Date()
        let elapsed = min(now.timeIntervalSince(lastTick), 1)
        lastTick = now
        listened += elapsed
        if silent { engine.renderSilently(seconds: elapsed) }
        engine.tick()
        tickCount += 1
        if tickCount % 4 == 0 { position = engine.position }
        if tickCount % 100 == 0 { persist() }
        if let remaining = sleepRemaining {
            let left = remaining - elapsed
            if left <= 0 {
                sleepRemaining = nil
                pause()
            } else {
                sleepRemaining = left
            }
        }
    }

    private func record(completed: Bool) {
        guard let track = current, listened > 0 else { return }
        library.record(trackID: track.id, seconds: listened, completed: completed, collect: settings.collectStatistics)
        listened = 0
    }

    private func publish() {
        NowPlayingCenter.update(track: current, position: position, duration: duration, rate: settings.playbackRate, playing: isPlaying)
        onStateChange?()
    }

    // MARK: Persistence

    func persist() {
        defaults.set(try? JSONEncoder().encode(queue), forKey: "queue")
        defaults.set(position, forKey: "position")
    }

    private func restore() {
        guard let data = defaults.data(forKey: "queue"), var saved = try? JSONDecoder().decode(PlaybackQueue.self, from: data) else { return }
        for id in Set(saved.items) where library.track(id) == nil { saved.purge(id) }
        queue = saved
        current = library.track(queue.current)
        duration = current?.duration ?? 0
        position = min(defaults.double(forKey: "position"), duration)
        publish()
    }

    // MARK: Session events

    private func observeSession() {
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated { self?.interruption(type: type, shouldResume: options.contains(.shouldResume)) }
        }
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            // Headphones unplugged: never continue on the speaker.
            if reason == .oldDeviceUnavailable { MainActor.assumeIsolated { self?.pause() } }
        }
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine.recoverFromConfigurationChange() }
        }
        center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.persist() }
        }
        center.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.record(completed: false)
                self?.persist()
            }
        }
    }

    private func interruption(type: AVAudioSession.InterruptionType?, shouldResume: Bool) {
        if type == .began {
            resumeAfterInterruption = isPlaying
            pause()
        } else if type == .ended {
            if resumeAfterInterruption && shouldResume { resume() }
            resumeAfterInterruption = false
        }
    }
}
