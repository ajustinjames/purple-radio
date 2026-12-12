import Foundation
import Observation
import OSLog

protocol LiveAudioPlayer: AnyObject {
    func start(url: URL, stream: LiveStream, onChange: @escaping @MainActor (PlaybackModel.State) -> Void) async throws
    func stop()
}

@Observable
final class PlaybackModel {
    enum State: Equatable {
        case idle, connecting, playing, paused, ended, failed(String)
    }

    private(set) var state = State.idle
    private(set) var stream: LiveStream?
    private let resolver: any AudioSourceResolver
    private let player: any LiveAudioPlayer
    private var startup: Task<Void, Never>?
    private var attempt = UUID()

    init(resolver: any AudioSourceResolver, player: any LiveAudioPlayer = WatchAudioPlayer()) {
        self.resolver = resolver
        self.player = player
    }

    func play(_ stream: LiveStream) {
        stop()
        self.stream = stream
        state = .connecting
        startup = Task { [self, attempt] in
            do {
                try Task.checkCancellation()
                let url = try await resolver.audioPlaylistURL(for: stream)
                try Task.checkCancellation()
                try await player.start(url: url, stream: stream) { [weak self] next in
                    guard let self, attempt == self.attempt else { return }
                    switch next {
                    case .idle: self.stop()
                    case .ended, .failed: self.finish(next)
                    default: self.state = next
                    }
                }
            } catch {
                guard self.attempt == attempt else { return }
                Log.playback.error("Playback failed: \(Log.redacted(error), privacy: .public)")
                switch error {
                case SourceError.offline: finish(.ended)
                case SourceError.noAudio: finish(.failed("No audio-only feed"))
                case SourceError.unavailable: finish(.failed("Stream unavailable"))
                default: finish(.failed("Couldn’t start audio"))
                }
            }
        }
    }

    func stop() {
        finish(.idle)
        stream = nil
    }

    private func finish(_ next: State) {
        attempt = UUID()
        startup?.cancel()
        startup = nil
        player.stop()
        state = next
    }
}
