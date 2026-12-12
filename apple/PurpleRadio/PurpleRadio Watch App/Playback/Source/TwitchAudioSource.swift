import Foundation

nonisolated enum SourceError: Error {
    case offline, unavailable, noAudio
}

/// Experimental public playback. Never attach OAuth credentials or browser cookies.
/// See docs/app-store-mvp.md for distribution limitations.
nonisolated struct TwitchAudioSource: AudioSourceResolver {
    let clientID: String
    var transport: any HTTPTransport = URLSession(configuration: .ephemeral)

    private struct Response: Decodable {
        struct Payload: Decodable {
            struct Token: Decodable { let signature, value: String }
            let streamPlaybackAccessToken: Token?
        }
        let data: Payload?
    }

    @concurrent
    func audioPlaylistURL(for stream: LiveStream) async throws -> URL {
        let login = stream.channelLogin
        guard !login.isEmpty, login.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") })
        else { throw SourceError.unavailable }

        var request = URLRequest(url: URL(string: "https://gql.twitch.tv/gql")!)
        request.httpShouldHandleCookies = false
        request.httpMethod = "POST"
        request.setValue(clientID, forHTTPHeaderField: "Client-ID")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "query": """
                query LiveAudio($channel: String!) {
                  streamPlaybackAccessToken(channelName: $channel,
                    params: {platform: "web", playerBackend: "mediaplayer", playerType: "site"}) {
                    signature value
                  }
                }
                """,
            "variables": ["channel": login],
        ])
        let (data, response) = try await transport.send(request)
        guard response.statusCode == 200,
              let token = try JSONDecoder().decode(Response.self, from: data).data?.streamPlaybackAccessToken,
              !token.value.isEmpty, !token.signature.isEmpty else { throw SourceError.unavailable }

        try Task.checkCancellation()
        var url = URLComponents(string: "https://usher.ttvnw.net/api/v2/channel/hls/\(login).m3u8")!
        url.queryItems = [
            URLQueryItem(name: "sig", value: token.signature),
            URLQueryItem(name: "token", value: token.value),
            URLQueryItem(name: "allow_audio_only", value: "true"),
            URLQueryItem(name: "player_backend", value: "mediaplayer"),
            URLQueryItem(name: "platform", value: "web"),
        ]
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let playlist = url.url else { throw SourceError.unavailable }
        var master = URLRequest(url: playlist, cachePolicy: .reloadIgnoringLocalCacheData)
        master.httpShouldHandleCookies = false
        let (bytes, result) = try await transport.send(master)
        if result.statusCode == 404 { throw SourceError.offline }
        guard result.statusCode == 200, let text = String(data: bytes, encoding: .utf8) else {
            throw SourceError.unavailable
        }
        return try Self.audioVariant(in: text, relativeTo: result.url ?? playlist)
    }

    /// Twitch labels the audio variant with VIDEO="audio_only". Require the
    /// AAC codec alone too. This says nothing about tracks inside stitched ads.
    static func audioVariant(in playlist: String, relativeTo base: URL) throws -> URL {
        var expectingAudioURL = false
        for line in playlist.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                let fields = line.dropFirst("#EXT-X-STREAM-INF:".count)
                var quoted = false
                let attributes = fields.split { character in
                    if character == "\"" { quoted.toggle() }
                    return !quoted && character == ","
                }.map { $0.trimmingCharacters(in: .whitespaces) }
                expectingAudioURL = !quoted
                    && attributes.filter { $0.hasPrefix("VIDEO=") } == ["VIDEO=\"audio_only\""]
                    && attributes.filter { $0.hasPrefix("CODECS=") } == ["CODECS=\"mp4a.40.2\""]
                    && !attributes.contains(where: { $0.hasPrefix("RESOLUTION=") })
            } else if !line.isEmpty && !line.hasPrefix("#") {
                if expectingAudioURL, let url = URL(string: line, relativeTo: base)?.absoluteURL,
                   url.scheme == "https", url.host != nil, url.user == nil, url.password == nil,
                   url != base {
                    return url
                }
                expectingAudioURL = false
            }
        }
        throw SourceError.noAudio
    }
}
