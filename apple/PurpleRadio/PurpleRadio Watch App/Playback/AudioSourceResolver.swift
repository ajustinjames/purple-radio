import Foundation

nonisolated protocol AudioSourceResolver: Sendable {
    // A multivariant URL would let AVPlayer switch to video.
    func audioPlaylistURL(for stream: LiveStream) async throws -> URL
}
