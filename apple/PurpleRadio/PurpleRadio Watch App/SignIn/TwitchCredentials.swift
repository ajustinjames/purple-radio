import Foundation

nonisolated struct TwitchCredentials: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var scopes: [String]
}

nonisolated extension TwitchCredentials: CustomStringConvertible, CustomDebugStringConvertible {
    var description: String { "TwitchCredentials(redacted)" }
    var debugDescription: String { description }
}
