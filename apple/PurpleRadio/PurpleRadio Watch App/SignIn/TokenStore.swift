nonisolated protocol TokenStore: Sendable {
    func load() async throws -> TwitchCredentials?
    func save(_ credentials: TwitchCredentials) async throws
    func clear() async throws
}
