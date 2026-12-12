import Foundation
import Testing
@testable import PurpleRadio_Watch_App

private let sampleStream = LiveStream(
    id: "1", channelID: "23", channelLogin: "radio", channelName: "Radio", title: "Live", category: "Music"
)

struct HelixTests {
    let transport = FakeTransport()
    let auth = FakeAuth()

    private func provider() async throws -> HelixFollowedStreams {
        let session = TwitchSession(auth: auth, store: InMemoryTokenStore())
        try await session.begin(with: .sample())
        return HelixFollowedStreams(clientID: "client", session: session, transport: transport)
    }

    @Test func pagesByViewerAndDeduplicatesChannels() async throws {
        let row = #"{"id":"1","user_id":"23","user_login":"radio","user_name":"Radio","title":"Live","game_name":"Music"}"#
        await transport.enqueue("/helix/users", status: 200, body: #"{"data":[{"id":"42"}]}"#)
        await transport.enqueue("/helix/streams/followed", status: 200, body:
            #"{"data":[\#(row)],"pagination":{"cursor":"next"}}"#)
        await transport.enqueue("/helix/streams/followed", status: 200, body:
            #"{"data":[\#(row)],"pagination":{}}"#)
        let streams = try await provider().liveFollowedStreams()
        #expect(streams == [sampleStream])
        let requests = await transport.requests
        #expect(requests.count == 3)
        let last = try #require(requests.last)
        #expect(last.url?.host == "api.twitch.tv")
        #expect(last.url?.query?.contains("user_id=42") == true)
        #expect(last.url?.query?.contains("after=next") == true)
        #expect(last.value(forHTTPHeaderField: "Client-Id") == "client")
        #expect(last.value(forHTTPHeaderField: "Authorization") == "Bearer access-1")
    }

    @Test func retriesUnauthorizedOnceWithRefreshedToken() async throws {
        auth.set(refreshResult: .success(.sample("2")))
        await transport.enqueue("/helix/users", status: 401)
        await transport.enqueue("/helix/users", status: 200, body: #"{"data":[{"id":"42"}]}"#)
        await transport.enqueue("/helix/streams/followed", status: 200, body: #"{"data":[]}"#)
        let result = try await provider().liveFollowedStreams()
        #expect(result.isEmpty)
        #expect(auth.refreshCount == 1)
        let request = await transport.requests.last
        #expect(request?.value(forHTTPHeaderField: "Authorization") == "Bearer access-2")
    }

    @Test @MainActor func failuresAreDistinctFromEmptyAndCanRetry() async throws {
        let model = FollowedStreamsModel(provider: try await provider())
        await transport.enqueue("/helix/users", status: 503)
        await model.refresh()
        #expect(model.state == .failed)
        await transport.enqueue("/helix/users", status: 200, body: #"{"data":[{"id":"42"}]}"#)
        await transport.enqueue("/helix/streams/followed", status: 200, body: #"{"data":[]}"#)
        await model.refresh()
        #expect(model.state == .loaded([]))
    }
}

struct AudioSourceTests {
    let transport = FakeTransport()
    let base = URL(string: "https://media.example/master.m3u8")!
    let token = #"{"data":{"streamPlaybackAccessToken":{"value":"a+b&c","signature":"sig"}}}"#
    let audio = #"#EXT-X-STREAM-INF:BANDWIDTH=100000,CODECS="mp4a.40.2",VIDEO="audio_only""#
    let video = #"#EXT-X-STREAM-INF:VIDEO="720p",CODECS="avc1.42,mp4a.40.2""#

    @Test func selectsOnlyAudioAndKeepsOAuthOutOfPlayback() async throws {
        await transport.enqueue("/gql", status: 200, body: token)
        await transport.enqueue("/api/v2/channel/hls/radio.m3u8", status: 200, body: """
            #EXTM3U
            \(video)
            video.m3u8
            \(audio)
            #EXT-X-START:TIME-OFFSET=-2
            https://media.example/live.m3u8?sig=123
            """)
        let source = TwitchAudioSource(clientID: "client", transport: transport)
        let url = try await source.audioPlaylistURL(for: sampleStream)
        #expect(url.absoluteString == "https://media.example/live.m3u8?sig=123")
        let requests = await transport.requests
        #expect(requests.map { $0.url?.host } == ["gql.twitch.tv", "usher.ttvnw.net"])
        #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil && !$0.httpShouldHandleCookies })
        #expect(requests.last?.url?.absoluteString.contains("token=a%2Bb%26c") == true)
    }

    @Test func handlesRelativeRenditionAndCRLF() throws {
        let result = try TwitchAudioSource.audioVariant(in: "#EXTM3U\r\n\(audio)\r\nlive.m3u8\r\n", relativeTo: base)
        #expect(result.absoluteString == "https://media.example/live.m3u8")
    }

    @Test func rejectsMissingOrAmbiguousAudio() {
        for playlist in [
            "\(video)\nv.m3u8",
            "\(audio)\n\(video)\nv.m3u8",
            "\(audio)\nhttp://insecure.example/audio.m3u8",
            "\(audio),RESOLUTION=400x300\nmixed.m3u8",
            "\(audio),CODECS=\"avc1.42\"\nmixed.m3u8",
            "#EXT-X-STREAM-INF:VIDEO=\"audio_only\",CODECS=\"mp4a.40.2,avc1.42\"\nmixed.m3u8",
        ] {
            #expect(throws: SourceError.noAudio) {
                try TwitchAudioSource.audioVariant(in: playlist, relativeTo: base)
            }
        }
    }

    @Test func offlineAndDeniedAreDifferent() async {
        let source = TwitchAudioSource(clientID: "client", transport: transport)
        await transport.enqueue("/gql", status: 200, body: #"{"data":{"streamPlaybackAccessToken":null}}"#)
        await #expect(throws: SourceError.unavailable) { try await source.audioPlaylistURL(for: sampleStream) }
        await transport.enqueue("/gql", status: 200, body: token)
        await transport.enqueue("/api/v2/channel/hls/radio.m3u8", status: 404)
        await #expect(throws: SourceError.offline) { try await source.audioPlaylistURL(for: sampleStream) }
    }
}

@MainActor
struct PlaybackTests {
    private final class Player: LiveAudioPlayer {
        var starts: [LiveStream] = []
        var change: (@MainActor (PlaybackModel.State) -> Void)?
        func start(url: URL, stream: LiveStream, onChange: @escaping @MainActor (PlaybackModel.State) -> Void) async throws {
            starts.append(stream)
            change = onChange
            onChange(.playing)
        }
        func stop() { change = nil }
    }

    private struct Resolver: AudioSourceResolver {
        func audioPlaylistURL(for stream: LiveStream) async throws -> URL {
            URL(string: "https://media.example/live.m3u8")!
        }
    }

    @Test func stopAndReplacementInvalidateOlderCallbacks() async throws {
        let player = Player()
        let model = PlaybackModel(resolver: Resolver(), player: player)
        model.play(sampleStream)
        while model.state == .connecting { await Task.yield() }
        let previous = try #require(player.change)
        model.play(sampleStream)
        previous(.ended)
        #expect(model.state == .connecting)
        while model.state == .connecting { await Task.yield() }
        #expect(model.state == .playing)
        player.change?(.paused)
        #expect(model.state == .paused)
        player.change?(.ended)
        #expect(model.state == .ended)
        #expect(player.change == nil)
        model.stop()
        #expect(model.stream == nil)
        #expect(model.state == .idle)
    }

    @Test func signOutCancelsPendingPlaybackAndClearsChannels() async throws {
        let player = Player()
        let playback = PlaybackModel(resolver: Resolver(), player: player)
        let app = AppModel(auth: FakeAuth(), store: InMemoryTokenStore(.sample()), playback: playback)
        let task = Task { await app.start() }
        defer { task.cancel() }
        while app.phase == .launching { await Task.yield() }
        #expect(app.streams != nil)
        playback.play(sampleStream)
        await app.signOut()
        #expect(app.streams == nil)
        #expect(playback.state == .idle)
        #expect(player.starts.isEmpty)
    }
}
