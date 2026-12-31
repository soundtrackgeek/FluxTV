import AVFoundation
import AVKit
import Observation
import OSLog
import SwiftUI

/// Playback state shared by the iOS and tvOS player screens.
///
/// One `AVPlayer` and one `AVPlayerViewController` live for the whole session, so Picture in
/// Picture keeps running when the player screen is dismissed.
@MainActor
@Observable
final class PlayerModel: NSObject {
    let player = AVPlayer()
    @ObservationIgnored private(set) lazy var controller: AVPlayerViewController = makeController()

    private(set) var channel: Channel?
    private(set) var sourceId: Int64 = 0
    /// Channels to zap through (the list the channel was started from).
    private(set) var playlist: [Channel] = []
    private(set) var nowNext: NowNext?
    private(set) var status: PlaybackStatus?
    private(set) var errorMessage: String? {
        didSet {
            #if os(tvOS)
            if errorMessage != oldValue { updateErrorAlert() }
            #endif
        }
    }
    private(set) var isLoading = false {
        didSet { if !isLoading { finishSkip() } }
    }
    /// Flipping channels with the remote; `ChannelInterstitial` covers the loading state (tvOS).
    private(set) var isSkipping = false
    /// Now and next for the playlist, by XMLTV id (tvOS channel strip).
    private(set) var playlistGuide: [String: NowNext] = [:]
    /// Reopening a live stream that was interrupted.
    private(set) var isRecovering = false
    var isPresented = false
    private(set) var isPictureInPicture = false

    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored private var statusTask: Task<Void, Never>?
    @ObservationIgnored private var itemObservation: NSKeyValueObservation?
    @ObservationIgnored private var displayObservation: NSKeyValueObservation?
    @ObservationIgnored private static let logger = Logger(subsystem: "com.soundtrackgeek.fluxtv", category: "Playback")
    @ObservationIgnored private var playToken = 0
    #if os(tvOS)
    @ObservationIgnored private var errorAlert: UIAlertController?
    @ObservationIgnored private var errorAlertTask: Task<Void, Never>?
    #endif
    @ObservationIgnored private var skipCompletion: (@Sendable (Bool) -> Void)?
    /// The current live channel and the one before it, newest first.
    @ObservationIgnored private var lastWatched: [Watched] = []
    /// Where to continue the movie once it is ready.
    @ObservationIgnored private var resumeAt: Double?

    private struct Watched {
        var channel: Channel
        let playlist: [Channel]
        let sourceId: Int64
    }
    /// The current item is the provider's own HLS playlist and can still fall back to the relay.
    @ObservationIgnored private var canRelay = false
    /// The current item is the relay, started because the provider's HLS did not play.
    @ObservationIgnored private var relayedAfterDirect = false
    /// Accounts whose provider HLS failed where the relay worked: go straight to the relay.
    @ObservationIgnored private var relayOnlySources: Set<Int64> = []
    /// Accounts whose provider HLS has played, so a later failure is no reason to avoid it.
    @ObservationIgnored private var directSources: Set<Int64> = []
    @ObservationIgnored private var relayWatchdog: Task<Void, Never>?
    /// The current channel plays through the relay instead of the provider's HLS.
    @ObservationIgnored private var usingRelay = false
    /// The current channel has shown a picture or advanced, so an interruption is worth retrying.
    @ObservationIgnored private var hasPlayed = false
    @ObservationIgnored private var recoveryAttempts = 0
    @ObservationIgnored private var endObservers: [NSObjectProtocol] = []
    /// Closing the upstream connection; the next stream waits for it.
    @ObservationIgnored private var stopTask: Task<Void, Never>?
    /// Live playback was closed because the app went to the background (tvOS).
    @ObservationIgnored private var isSuspended = false
    /// When the current channel was opened, for the time to the first frame.
    @ObservationIgnored private var openedAt: TimeInterval = 0
    /// Waits before each attempt to reopen an interrupted live stream.
    private static let recoveryDelays: [Duration] = [.zero, .seconds(2), .seconds(5), .seconds(10), .seconds(20)]
    /// Status ticks (2 s each) without progress before a live stream is reopened. The relay
    /// reconnects by itself, so it gets longer.
    private static let directStallTicks = 6
    private static let relayStallTicks = 20
    /// Status ticks of steady playback after which the recovery attempts start over.
    private static let healthyTicks = 15
    /// How long the provider's HLS may take to show a first frame before using the relay.
    private static let directStartLimit: Duration = .seconds(15)
    /// Without a picture by then, check whether the provider sends the channel at all.
    private static let offlineCheckDelay: Duration = .seconds(4)

    var isLive: Bool { channel?.kind == .live }

    private func makeController() -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.delegate = self
        #if os(iOS)
        vc.allowsPictureInPicturePlayback = true
        vc.canStartPictureInPictureAutomaticallyFromInline = true
        vc.entersFullScreenWhenPlaybackBegins = false
        #else
        let strip = UIHostingController(rootView: TVChannelStrip(player: self))
        strip.title = "Channels"
        strip.preferredContentSize = CGSize(width: 0, height: 330)
        vc.customInfoViewControllers = [strip]
        #endif
        return vc
    }

    #if os(tvOS)
    /// Channel actions in the transport bar's menu.
    private func updateTransportBar() {
        guard let channel else { return }
        let noun = isLive ? "Channel" : "Movie"
        var items: [UIMenuElement] = []
        if !isLive {
            items.append(UIAction(title: "Start from Beginning", image: UIImage(systemName: "arrow.counterclockwise")) { [weak self] _ in
                self?.player.seek(to: .zero)
            })
        }
        if let last = lastChannel {
            items.append(UIAction(
                title: "Last Channel: \(last.channel.displayName)", image: UIImage(systemName: "arrow.uturn.backward")
            ) { [weak self] _ in
                self?.playLastChannel()
            })
        }
        if playlist.count > 1 {
            items.append(UIAction(title: "Previous \(noun)", image: UIImage(systemName: "chevron.up")) { [weak self] _ in
                self?.zap(-1)
            })
            items.append(UIAction(title: "Next \(noun)", image: UIImage(systemName: "chevron.down")) { [weak self] _ in
                self?.zap(1)
            })
        }
        let favorite = channel.favorite
        items.append(UIAction(
            title: favorite ? "Remove from Favorites" : "Add to Favorites",
            image: UIImage(systemName: favorite ? "star.slash" : "star")
        ) { [weak self] _ in
            guard let self, let app = self.app, let channel = self.channel else { return }
            Task { await app.toggleFavorite(channel) }
        })
        controller.transportBarCustomMenuItems = items
    }
    #endif

    #if os(tvOS)
    /// Errors use a system alert on tvOS. Buttons on top of the player would take the remote's
    /// focus away from it, and channel flipping stops working when the player doesn't get it
    /// back. The system returns focus to the player when an alert closes.
    private func updateErrorAlert() {
        guard let errorMessage else {
            errorAlertTask?.cancel()
            errorAlertTask = nil
            errorAlert?.dismiss(animated: false)
            errorAlert = nil
            return
        }
        if let errorAlert {
            errorAlert.message = errorMessage
            return
        }
        errorAlertTask?.cancel()
        errorAlertTask = Task { [weak self] in
            // A channel can fail while the player screen is still opening.
            while !Task.isCancelled {
                guard let self, let message = self.errorMessage else { return }
                if self.controller.viewIfLoaded?.window != nil, self.controller.presentedViewController == nil,
                   !self.controller.isBeingPresented {
                    let alert = self.makeErrorAlert(message)
                    self.errorAlert = alert
                    self.controller.present(alert, animated: true)
                    return
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func makeErrorAlert(_ message: String) -> UIAlertController {
        let alert = UIAlertController(title: channel?.displayName, message: message, preferredStyle: .alert)
        func add(_ title: String, style: UIAlertAction.Style = .default, _ action: @escaping (PlayerModel) -> Void) {
            alert.addAction(UIAlertAction(title: title, style: style) { [weak self] _ in
                guard let self else { return }
                self.errorAlert = nil  // the system has closed it
                action(self)
            })
        }
        if playlist.count > 1 {
            let noun = isLive ? "Channel" : "Movie"
            add("Next \(noun)") { $0.zap(1) }
            add("Previous \(noun)") { $0.zap(-1) }
        }
        add("Try Again") { $0.retry() }
        // Also the remote's Back button.
        add("Close", style: .cancel) { $0.isPresented = false }
        return alert
    }
    #endif

    // ----- control -------------------------------------------------------------------------

    func play(_ channel: Channel, in list: [Channel], sourceId: Int64) {
        saveResumePoint()
        playlist = list.contains(where: { $0.id == channel.id }) ? list : [channel]
        playlistGuide = [:]
        self.sourceId = sourceId
        isPresented = true
        start(channel)
    }

    /// Next (+1) or previous (-1) channel in the current list.
    func zap(_ delta: Int) {
        if let next = neighbor(delta) { start(next) }
    }

    private func neighbor(_ delta: Int) -> Channel? {
        guard let channel, playlist.count > 1,
              let index = playlist.firstIndex(where: { $0.id == channel.id })
        else { return nil }
        return playlist[(index + delta + playlist.count) % playlist.count]
    }

    /// The live channel watched before the current one.
    private var lastChannel: Watched? {
        guard isLive else { return nil }
        return lastWatched.first { $0.channel.id != channel?.id && $0.sourceId == sourceId }
    }

    private func playLastChannel() {
        guard let last = lastChannel else { return }
        // Keep zapping in the current list when it has the channel.
        if !playlist.contains(where: { $0.id == last.channel.id }) {
            playlist = last.playlist
            playlistGuide = [:]
        }
        start(last.channel)
    }

    private func rememberWatched(_ channel: Channel) {
        guard channel.kind == .live else { return }
        lastWatched.removeAll { $0.channel.id == channel.id && $0.sourceId == sourceId }
        lastWatched.insert(Watched(channel: channel, playlist: playlist, sourceId: sourceId), at: 0)
        lastWatched = Array(lastWatched.prefix(2))
    }

    private func finishSkip() {
        if isSkipping { isSkipping = false }
        completeSkip()
    }

    /// Tell AVKit that the flip is done, so it accepts the next one.
    private func completeSkip() {
        guard let completion = skipCompletion else { return }
        skipCompletion = nil
        completion(true)
    }

    /// Remember where the current movie is, before it is replaced and while it plays.
    private func saveResumePoint() {
        guard let app, let channel, channel.kind == .movie, resumeAt == nil,
              let item = player.currentItem, item.status == .readyToPlay
        else { return }
        let position = item.currentTime().seconds
        let duration = item.duration.seconds
        // Right after opening there is nothing to learn, and the old position may still matter.
        guard position.isFinite, duration.isFinite, position >= 5 else { return }
        app.setResumePoint(ResumePoint(position: position, duration: duration), movieId: channel.id, sourceId: sourceId)
    }

    /// Switch to a specific channel from the current list.
    func switchTo(_ channel: Channel) {
        guard channel.id != self.channel?.id else { return }
        start(channel)
    }

    func retry() {
        if let channel { start(channel) }
    }

    /// The player screen was dismissed: stop unless Picture in Picture is showing.
    func screenDismissed() {
        if !isPictureInPicture { stop() }
    }

    func stop() {
        saveResumePoint()
        resumeAt = nil
        playToken += 1
        statusTask?.cancel()
        statusTask = nil
        relayWatchdog?.cancel()
        relayWatchdog = nil
        canRelay = false
        isSuspended = false
        isRecovering = false
        clearObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)
        channel = nil
        nowNext = nil
        status = nil
        errorMessage = nil
        isLoading = false
        isPresented = false
        releaseUpstream()
    }

    private func releaseUpstream() {
        guard let app else { return }
        stopTask = Task { _ = try? await app.run { $0.stopPlayback() } }
    }

    #if os(tvOS)
    /// The app left the screen. Close a live stream: it would be stale on return, and it would
    /// keep holding the account's connection.
    func enteredBackground() {
        saveResumePoint()
        finishSkip()
        guard channel != nil, isLive, isPresented, !isPictureInPicture, errorMessage == nil else { return }
        playToken += 1
        statusTask?.cancel()
        relayWatchdog?.cancel()
        clearObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)
        isSuspended = true
        releaseUpstream()
    }

    /// Back on screen: reopen the channel at the live edge.
    func becameActive() {
        guard isSuspended, let channel else { return }
        isSuspended = false
        recoveryAttempts = 0
        // The network may still be waking up, so a channel that worked before gets retries.
        if hasPlayed { load(channel, recoveryDelay: .zero) } else { start(channel) }
    }
    #endif

    private func clearObservers() {
        itemObservation = nil
        displayObservation = nil
        for observer in endObservers { NotificationCenter.default.removeObserver(observer) }
        endObservers = []
    }

    func favoriteChanged(_ id: String, _ on: Bool) {
        if channel?.id == id { channel?.favorite = on }
        if let i = playlist.firstIndex(where: { $0.id == id }) { playlist[i].favorite = on }
        for i in lastWatched.indices where lastWatched[i].channel.id == id { lastWatched[i].channel.favorite = on }
        #if os(tvOS)
        updateTransportBar()
        #endif
    }

    private func start(_ channel: Channel) {
        saveResumePoint()
        rememberWatched(channel)
        resumeAt = channel.kind == .movie ? app?.resumePoint(for: channel)?.position : nil
        recoveryAttempts = 0
        hasPlayed = false
        usingRelay = false
        nowNext = nil
        player.pause()
        // Clear the previous picture and its display-ready state before measuring a zap.
        player.replaceCurrentItem(with: nil)
        load(channel, recoveryDelay: nil)
    }

    /// Reopen an interrupted live stream the way it was playing, or give up after a few tries.
    private func recover() {
        guard let channel, isLive else { return }
        guard recoveryAttempts < Self.recoveryDelays.count else {
            let reason = status?.message.map { ": \($0)" } ?? ""
            playToken += 1
            statusTask?.cancel()
            clearObservers()
            player.pause()
            player.replaceCurrentItem(with: nil)
            isRecovering = false
            isLoading = false
            errorMessage = "The stream was interrupted and could not be restarted\(reason)."
            releaseUpstream()
            return
        }
        let delay = Self.recoveryDelays[recoveryAttempts]
        recoveryAttempts += 1
        Self.logger.info("live stream interrupted; reopening (attempt \(self.recoveryAttempts, privacy: .public))")
        load(channel, recoveryDelay: delay)
    }

    /// Open a channel. With `recoveryDelay`, reopen the current one: the last picture stays up
    /// until the new item replaces it, and failures lead to further attempts.
    private func load(_ channel: Channel, recoveryDelay: Duration?) {
        guard let app else { return }
        playToken += 1
        let token = playToken
        let startedAt = ProcessInfo.processInfo.systemUptime
        relayWatchdog?.cancel()
        relayWatchdog = nil
        canRelay = false
        relayedAfterDirect = false
        isSuspended = false
        clearObservers()
        self.channel = channel
        status = nil
        errorMessage = nil
        isLoading = true
        isRecovering = recoveryDelay != nil
        #if os(tvOS)
        updateTransportBar()
        #endif
        let sourceId = self.sourceId
        let relayOnly = usingRelay || relayOnlySources.contains(sourceId)
        let stopping = stopTask
        Task {
            await stopping?.value
            if let recoveryDelay { try? await Task.sleep(for: recoveryDelay) }
            guard token == playToken else { return }
            do {
                var playback = try await app.run {
                    try $0.play(sourceId: sourceId, kind: channel.kind, channelId: channel.id)
                }
                guard token == playToken else { return }
                if playback.canRelay, relayOnly {
                    usingRelay = true
                    playback = try await app.run { try $0.playRelayed(sourceId: sourceId, channelId: channel.id) }
                    guard token == playToken else { return }
                }
                try await open(playback, channel: channel, token: token, startedAt: startedAt)
            } catch {
                guard token == playToken else { return }
                if isRecovering {
                    recover()
                    return
                }
                isLoading = false
                errorMessage = message(for: error)
            }
        }
    }

    /// Hand a prepared playback to AVPlayer.
    private func open(_ playback: Playback, channel: Channel, token: Int, startedAt: TimeInterval) async throws {
        guard let url = URL(string: playback.url) else { return }
        // Let the local server prepare its first segments before AVPlayer opens
        // the playlist. A delayed initial response can leave AVPlayer unresolved.
        // Direct provider HLS URLs keep their normal single player request.
        let local = url.host == "127.0.0.1"
        if playback.live, local, url.path.hasPrefix("/live/"), url.pathExtension == "m3u8" {
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 50)
            let (data, response) = try await URLSession.shared.data(for: request)
            guard token == playToken else { return }
            let httpStatus = (response as? HTTPURLResponse)?.statusCode
            guard httpStatus == 200 else {
                if isRecovering {
                    // Often a 403 while the provider still counts the lost connection.
                    recover()
                    return
                }
                isLoading = false
                if httpStatus == 403 {
                    await reportProviderRefusal(sourceId: sourceId, token: token)
                } else {
                    await reportFailure(nil, token: token, fallback: String(decoding: data, as: UTF8.self))
                }
                return
            }
        }
        // The provider's HLS worked before an interruption: reopen it instead of relaying.
        canRelay = playback.canRelay && !isRecovering
        try? AVAudioSession.sharedInstance().setActive(true)
        let item = AVPlayerItem(url: url)
        // Let AVPlayer buffer and resume playback if the live stream runs dry.
        item.externalMetadata = metadata(for: channel, programme: nowNext?.now)
        observe(item, token: token)
        player.replaceCurrentItem(with: item)
        completeSkip()
        openedAt = startedAt
        if !isRecovering { observeFirstFrame(item, token: token) }
        player.play()
        startStatusUpdates(token: token, stallTicks: local ? Self.relayStallTicks : Self.directStallTicks)
        if canRelay {
            relayWatchdog = Task { [weak self] in
                try? await Task.sleep(for: Self.offlineCheckDelay)
                guard !Task.isCancelled else { return }
                if let self, token == self.playToken, self.displayObservation != nil, !self.isPlayingItem,
                   await Self.isOffline(url) {
                    self.failOffline(token: token)
                    return
                }
                try? await Task.sleep(for: Self.directStartLimit - Self.offlineCheckDelay)
                guard let self, !Task.isCancelled, token == self.playToken, self.displayObservation != nil else { return }
                // Never replace a stream that plays, even if its first frame went unnoticed.
                if self.isPlayingItem {
                    self.playbackStarted()
                    return
                }
                Self.logger.info("provider HLS showed no picture in time; switching to the relay")
                self.relay(channel, token: token, startedAt: startedAt)
            }
        }
    }

    /// Providers answer for a dead channel with a short finished clip instead of a live playlist.
    private static func isOffline(_ url: URL) async -> Bool {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return false }
        return String(decoding: data, as: UTF8.self).contains("#EXT-X-ENDLIST")
    }

    private func failOffline(token: Int) {
        guard token == playToken, canRelay, !hasPlayed else { return }
        Self.logger.info("the provider sent a finished clip instead of a live playlist")
        playToken += 1
        canRelay = false
        statusTask?.cancel()
        relayWatchdog?.cancel()
        relayWatchdog = nil
        clearObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)
        isLoading = false
        errorMessage = "Your provider is not sending this channel right now."
    }

    /// The provider's own HLS did not play: serve its MPEG-TS stream through the local media
    /// server instead (the path that works for providers that only allow `ts`).
    private func relay(_ channel: Channel, token: Int, startedAt: TimeInterval) {
        guard token == playToken, canRelay, let app else { return }
        canRelay = false
        relayedAfterDirect = true
        usingRelay = true
        hasPlayed = false
        relayWatchdog?.cancel()
        relayWatchdog = nil
        clearObservers()
        player.pause()
        player.replaceCurrentItem(with: nil)
        isLoading = true
        errorMessage = nil
        let sourceId = self.sourceId
        Task {
            // Give the provider a moment to release AVPlayer's HLS session, which counts
            // against single-connection accounts.
            try? await Task.sleep(for: .seconds(2))
            guard token == playToken else { return }
            do {
                let playback = try await app.run { try $0.playRelayed(sourceId: sourceId, channelId: channel.id) }
                guard token == playToken else { return }
                try await open(playback, channel: channel, token: token, startedAt: startedAt)
            } catch {
                guard token == playToken else { return }
                isLoading = false
                errorMessage = message(for: error)
            }
        }
    }

    private func observe(_ item: AVPlayerItem, token: Int) {
        let itemId = ObjectIdentifier(item)
        itemObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let status = item.status
            let error = item.error
            Task { @MainActor [weak self] in
                guard let self, token == self.playToken else { return }
                switch status {
                case .readyToPlay:
                    self.isLoading = false
                    // The picture can be on screen before this status arrives.
                    if self.displayObservation != nil, self.controller.isReadyForDisplay { self.playbackStarted() }
                    self.resumeMovie(token: token)
                case .failed:
                    await self.itemFailed(itemId, error: error, token: token)
                default:
                    break
                }
            }
        }
        let center = NotificationCenter.default
        endObservers = [
            center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] note in
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                Task { @MainActor [weak self] in await self?.itemFailed(itemId, error: error, token: token) }
            },
            // A live stream has no end: the provider closed the playlist.
            center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isLive else { return }
                    await self.itemFailed(itemId, error: nil, token: token)
                }
            },
        ]
    }

    /// Continue a movie where it was left.
    private func resumeMovie(token: Int) {
        guard let position = resumeAt else { return }
        let tolerance = CMTime(seconds: 5, preferredTimescale: 600)
        player.seek(
            to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: tolerance, toleranceAfter: .zero
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, token == self.playToken else { return }
                self.resumeAt = nil  // from now on the position can be saved
            }
        }
    }

    /// The current item stopped with an error. One failure can be reported more than once.
    private func itemFailed(_ itemId: ObjectIdentifier, error: Error?, token: Int) async {
        guard token == playToken, let item = player.currentItem, ObjectIdentifier(item) == itemId else { return }
        if isLive, hasPlayed || isRecovering {
            recover()
        } else if canRelay, let channel {
            if let url = (item.asset as? AVURLAsset)?.url, await Self.isOffline(url) {
                failOffline(token: token)
                return
            }
            guard token == playToken, canRelay else { return }
            Self.logger.info("provider HLS failed (\(error?.localizedDescription ?? "unknown", privacy: .public)); switching to the relay")
            relay(channel, token: token, startedAt: ProcessInfo.processInfo.systemUptime)
        } else {
            isLoading = false
            await reportFailure(error, token: token)
        }
    }

    private func observeFirstFrame(_ item: AVPlayerItem, token: Int) {
        displayObservation = controller.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, change in
            guard change.newValue == true else { return }
            Task { @MainActor [weak self] in
                guard let self, self.displayObservation != nil, token == self.playToken, self.player.currentItem === item,
                      self.controller.isReadyForDisplay, item.status == .readyToPlay
                else { return }
                self.playbackStarted()
            }
        }
    }

    private var isPlayingItem: Bool {
        player.currentItem?.status == .readyToPlay && player.timeControlStatus == .playing
    }

    /// The channel shows a picture or advances: keep this stream, and remember which kind works.
    private func playbackStarted() {
        let milliseconds = Int((ProcessInfo.processInfo.systemUptime - openedAt) * 1000)
        let path = usingRelay ? "relay" : "direct"
        Self.logger.info("time to first frame: \(milliseconds, privacy: .public) ms (Apple, \(path, privacy: .public))")
        isLoading = false
        hasPlayed = true
        displayObservation = nil
        relayWatchdog?.cancel()
        relayWatchdog = nil
        if canRelay {
            directSources.insert(sourceId)
            canRelay = false
        } else if relayedAfterDirect, !directSources.contains(sourceId) {
            relayOnlySources.insert(sourceId)
        }
    }

    /// Explain a failed item with what the media server saw (provider errors, codecs).
    private func reportFailure(_ error: Error?, token: Int, fallback: String? = nil) async {
        guard let app else { return }
        let status = try? await app.run { $0.playbackStatus() }
        guard token == playToken else { return }
        self.status = status
        if let unsupported = status?.unsupported, !unsupported.isEmpty {
            errorMessage = "This channel uses \(unsupported.joined(separator: " and ")), which Apple devices can't play."
        } else if let m = status?.message ?? fallback, !m.isEmpty {
            errorMessage = "The stream could not be played: \(m)."
        } else {
            errorMessage = error.map { $0.localizedDescription } ?? "The stream could not be played."
        }
    }

    private func reportProviderRefusal(sourceId: Int64, token: Int) async {
        errorMessage = "Your provider refused this stream (HTTP 403). Check that your account is active and try again."
        guard let engine = app?.engine,
              let account = try? await engine.accountInfo(sourceId: sourceId),
              token == playToken
        else { return }
        if account.maxConnections > 0, account.activeConnections >= account.maxConnections {
            errorMessage = "All streams allowed by your account are in use. Stop playback on another device or app, then try again."
        }
    }

    /// Poll the media server and the guide, and reopen a live stream that stopped advancing.
    private func startStatusUpdates(token: Int, stallTicks: Int) {
        statusTask?.cancel()
        statusTask = Task { [weak self] in
            var tick = 0
            var lastTime: Double?
            var stalled = 0
            var healthy = 0
            while !Task.isCancelled {
                guard let self, token == self.playToken, let app = self.app, let channel = self.channel else { return }
                if tick % 15 == 0, channel.kind == .live, let epg = channel.epgId {
                    let id = self.sourceId
                    let nn = try? await app.run { try $0.nowNext(sourceId: id, epgIds: [epg]).first }
                    if token == self.playToken, let nn {
                        if nn.now?.title != self.nowNext?.now?.title {
                            self.player.currentItem?.externalMetadata = self.metadata(for: channel, programme: nn.now)
                        }
                        self.nowNext = nn
                    }
                }
                #if os(tvOS)
                if tick % 30 == 0, channel.kind == .live {
                    let guide = await app.nowNext(for: self.playlist, sourceId: self.sourceId)
                    if token == self.playToken { self.playlistGuide = guide }
                }
                #endif
                if tick % 5 == 4 { self.saveResumePoint() }
                if let s = try? await app.run({ $0.playbackStatus() }), token == self.playToken {
                    self.status = s
                    if s.state == .failed, self.errorMessage == nil {
                        if self.hasPlayed || self.isRecovering {
                            self.recover()
                            return
                        }
                        self.errorMessage = "The stream stopped: \(s.message ?? "the provider closed the connection")."
                    }
                }
                guard !Task.isCancelled, token == self.playToken else { return }
                if channel.kind == .live, self.player.currentItem != nil {
                    let time = self.player.currentTime().seconds
                    let state = self.player.timeControlStatus
                    if state == .paused {
                        stalled = 0
                    } else if let last = lastTime, abs(time - last) > 0.05 {
                        stalled = 0
                        if state == .playing {
                            if self.displayObservation != nil { self.playbackStarted() }
                            self.hasPlayed = true
                            self.isRecovering = false
                            healthy += 1
                            if healthy == Self.healthyTicks { self.recoveryAttempts = 0 }
                        }
                    } else {
                        healthy = 0
                        // The relay is already reconnecting to the provider.
                        if self.status?.state != .reconnecting { stalled += 1 }
                    }
                    lastTime = time
                    if stalled >= stallTicks, self.hasPlayed || self.isRecovering, self.errorMessage == nil {
                        self.recover()
                        return
                    }
                }
                tick += 1
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    // ----- metadata ------------------------------------------------------------------------

    private func metadata(for channel: Channel, programme: Programme?) -> [AVMetadataItem] {
        func item(_ id: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let m = AVMutableMetadataItem()
            m.identifier = id
            m.value = value as NSString
            m.extendedLanguageTag = "und"
            return m
        }
        var items: [AVMetadataItem] = []
        if let p = programme {
            items.append(item(.commonIdentifierTitle, p.title))
            items.append(item(.iTunesMetadataTrackSubTitle, channel.displayName))
            if let d = p.description, !d.isEmpty { items.append(item(.commonIdentifierDescription, d)) }
        } else {
            items.append(item(.commonIdentifierTitle, channel.displayName))
        }
        return items
    }
}

extension PlayerModel: AVPlayerViewControllerDelegate {
    nonisolated func playerViewControllerWillStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
        MainActor.assumeIsolated {
            isPictureInPicture = true
            isPresented = false
        }
    }

    nonisolated func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
        MainActor.assumeIsolated {
            isPictureInPicture = false
            if !isPresented { stop() }
        }
    }

    nonisolated func playerViewController(
        _ playerViewController: AVPlayerViewController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        MainActor.assumeIsolated {
            isPresented = true
        }
        completionHandler(true)
    }

    #if os(tvOS)
    // Flipping through live channels with the remote.

    nonisolated func playerViewController(
        _ playerViewController: AVPlayerViewController, skipToNextChannel completion: @escaping @Sendable (Bool) -> Void
    ) {
        MainActor.assumeIsolated { skip(1, completion: completion) }
    }

    nonisolated func playerViewController(
        _ playerViewController: AVPlayerViewController, skipToPreviousChannel completion: @escaping @Sendable (Bool) -> Void
    ) {
        MainActor.assumeIsolated { skip(-1, completion: completion) }
    }

    nonisolated func nextChannelInterstitialViewController(for playerViewController: AVPlayerViewController) -> UIViewController {
        MainActor.assumeIsolated { interstitial(1) }
    }

    nonisolated func previousChannelInterstitialViewController(for playerViewController: AVPlayerViewController) -> UIViewController {
        MainActor.assumeIsolated { interstitial(-1) }
    }

    private func skip(_ delta: Int, completion: @escaping @Sendable (Bool) -> Void) {
        finishSkip()
        guard let next = neighbor(delta) else {
            completion(false)
            return
        }
        start(next)
        skipCompletion = completion
        isSkipping = true
        // Finish the flip once the new channel is opened, not when it plays: a dead channel takes
        // long to fail, and flipping again with a flip still pending can leave AVKit stuck.
        // `PlayerScreen` keeps showing the channel until it is ready.
        let token = playToken
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, token == self.playToken else { return }
            self.completeSkip()
        }
    }

    /// AVKit shows this above everything in `PlayerScreen`, but does not size it to the screen.
    /// The content gets a fixed screen size inside a container, so AVKit's layout can't shrink it.
    private func interstitial(_ delta: Int) -> UIViewController {
        let container = UIViewController()
        let bounds = UIScreen.main.bounds
        container.view.frame = bounds
        container.view.backgroundColor = .black
        guard let next = neighbor(delta) else { return container }
        let content = UIHostingController(
            rootView: ChannelInterstitial(channel: next, nowNext: next.epgId.flatMap { playlistGuide[$0] })
                .frame(width: bounds.width, height: bounds.height))
        content.safeAreaRegions = []
        container.addChild(content)
        content.view.frame = bounds
        content.view.autoresizingMask = []
        container.view.addSubview(content.view)
        content.didMove(toParent: container)
        return container
    }
    #endif
}
