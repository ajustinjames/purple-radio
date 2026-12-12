import AVFoundation
import MediaPlayer

/// Owns one player and its observers for the lifetime of a listening session.
final class WatchAudioPlayer: LiveAudioPlayer {
    private var player: AVPlayer?
    private var observations: [NSKeyValueObservation] = []
    private var notifications: [NSObjectProtocol] = []
    private var commands: [(MPRemoteCommand, Any)] = []
    private var activation: Task<Bool, Error>?
    private var activationOwner: UUID?

    func start(
        url: URL, stream: LiveStream,
        onChange: @escaping @MainActor (PlaybackModel.State) -> Void
    ) async throws {
        // An uncancellable route activation can outlive Stop. Share it if another
        // selection arrives while the route picker is still open.
        let route = activation ?? Task { try await AudioSession.activateForPlayback() }
        activation = route
        let owner = UUID()
        activationOwner = owner
        defer {
            if activationOwner == owner {
                activation = nil
                activationOwner = nil
            }
        }
        let active = try await route.value
        guard activationOwner == owner else { throw CancellationError() }
        guard active else { throw URLError(.cannotConnectToHost) }
        if Task.isCancelled {
            if player == nil { AudioSession.deactivate() }
            throw CancellationError()
        }

        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        self.player = player
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: stream.channelName,
            MPMediaItemPropertyArtist: stream.title,
            MPNowPlayingInfoPropertyIsLiveStream: true,
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        let center = MPRemoteCommandCenter.shared()
        bind(center.playCommand) { $0.play() }
        bind(center.pauseCommand) { $0.pause() }
        bind(center.togglePlayPauseCommand) { player in
            if player.timeControlStatus == .paused { player.play() } else { player.pause() }
        }
        bind(center.stopCommand) { _ in onChange(.idle) }

        observations = [
            item.observe(\.status, options: [.initial, .new]) { item, _ in
                if item.status == .failed {
                    Task { @MainActor in onChange(.failed("Playback failed")) }
                }
            },
            player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in
                    guard let player = self?.player, player.currentItem === item else { return }
                    switch player.timeControlStatus {
                    case .playing: onChange(.playing)
                    case .waitingToPlayAtSpecifiedRate: onChange(.connecting)
                    case .paused: onChange(.paused)
                    @unknown default: break
                    }
                    MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] = player.rate
                }
            },
        ]
        let events = NotificationCenter.default
        notifications = [
            events.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { _ in
                Task { @MainActor in onChange(.ended) }
            },
            events.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { _ in
                Task { @MainActor in onChange(.failed("Connection lost")) }
            },
        ]
        player.play()
    }

    private func bind(_ command: MPRemoteCommand, action: @escaping @MainActor (AVPlayer) -> Void) {
        let target = command.addTarget { [weak player] _ in
            Task { @MainActor in
                if let player { action(player) }
            }
            return .success
        }
        commands.append((command, target))
    }

    func stop() {
        guard let player else { return }
        observations.removeAll()
        for token in notifications { NotificationCenter.default.removeObserver(token) }
        notifications.removeAll()
        for (command, target) in commands { command.removeTarget(target) }
        commands.removeAll()
        player.pause()
        player.replaceCurrentItem(with: nil)
        self.player = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        AudioSession.deactivate()
    }
}
