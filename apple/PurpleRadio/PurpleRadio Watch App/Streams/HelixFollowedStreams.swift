import Foundation

/// https://dev.twitch.tv/docs/api/reference/streams#get-followed-streams
nonisolated struct HelixFollowedStreams: FollowedStreamsProvider {
    let clientID: String
    let session: TwitchSession
    var transport: any HTTPTransport = URLSession.shared

    private struct Page<Row: Decodable>: Decodable {
        struct Pagination: Decodable { let cursor: String? }
        let data: [Row]
        let pagination: Pagination?
    }

    private struct User: Decodable { let id: String }

    private struct Stream: Decodable {
        let id, user_id, user_login, user_name, title, game_name: String
    }

    @concurrent
    func liveFollowedStreams() async throws -> [LiveStream] {
        let users: Page<User> = try await get("users")
        guard let user = users.data.first else { throw URLError(.badServerResponse) }

        var result: [LiveStream] = []
        var seen = Set<String>()
        var cursors = Set<String>()
        var cursor: String?
        repeat {
            var query = [URLQueryItem(name: "user_id", value: user.id), URLQueryItem(name: "first", value: "100")]
            if let cursor { query.append(URLQueryItem(name: "after", value: cursor)) }
            let page: Page<Stream> = try await get("streams/followed", query: query)
            // Channels can move between pages while the viewer counts change.
            for row in page.data where seen.insert(row.user_id).inserted {
                result.append(LiveStream(
                    id: row.id, channelID: row.user_id, channelLogin: row.user_login,
                    channelName: row.user_name, title: row.title, category: row.game_name
                ))
            }
            guard let next = page.pagination?.cursor, !next.isEmpty else { break }
            guard cursors.insert(next).inserted else { throw URLError(.badServerResponse) }
            cursor = next
        } while true
        return result
    }

    private func get<Row>(_ path: String, query: [URLQueryItem] = []) async throws -> Page<Row> {
        try Task.checkCancellation()
        var url = URL(string: "https://api.twitch.tv/helix/")!.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(clientID, forHTTPHeaderField: "Client-Id")
        let token = try await session.accessToken()
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        var (data, response) = try await transport.send(request)
        if response.statusCode == 401 {
            try Task.checkCancellation()
            let fresh = try await session.accessToken(replacing: token)
            request.setValue("Bearer \(fresh)", forHTTPHeaderField: "Authorization")
            (data, response) = try await transport.send(request)
        }
        guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Page<Row>.self, from: data)
    }
}
