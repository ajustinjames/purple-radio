#if DEBUG && targetEnvironment(simulator)
import SwiftUI

/// Exercise the real list and player UI without Twitch, Keychain or an audio route.
struct ListeningTestView: View {
    @State private var streams = FollowedStreamsModel(provider: Channels())
    @State private var playback = PlaybackModel(resolver: Source())

    var body: some View {
        FollowedStreamsView(model: streams, playback: playback, onSignOut: {})
    }

    private nonisolated struct Channels: FollowedStreamsProvider {
        func liveFollowedStreams() async throws -> [LiveStream] {
            [LiveStream(id: "1", channelID: "2", channelLogin: "sample",
                        channelName: "Sample Radio", title: "Live show", category: "Music")]
        }
    }

    private actor Source: AudioSourceResolver {
        private var firstAttempt = true

        func audioPlaylistURL(for stream: LiveStream) async throws -> URL {
            if firstAttempt {
                firstAttempt = false
                throw SourceError.offline
            }
            // Hold the retry at Connecting so Stop has to cancel a pending request.
            try await Task.sleep(for: .seconds(60))
            throw SourceError.unavailable
        }
    }
}
#endif
