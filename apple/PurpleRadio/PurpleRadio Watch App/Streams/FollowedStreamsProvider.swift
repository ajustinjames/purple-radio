nonisolated protocol FollowedStreamsProvider: Sendable {
    func liveFollowedStreams() async throws -> [LiveStream]
}
