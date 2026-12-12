import Observation
import OSLog

@Observable
final class FollowedStreamsModel {
    enum State: Equatable {
        case loading
        case loaded([LiveStream])
        case failed
    }

    private(set) var state = State.loading
    private(set) var refreshing = false
    private let provider: any FollowedStreamsProvider

    init(provider: any FollowedStreamsProvider) {
        self.provider = provider
    }

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        if state == .failed { state = .loading }
        do {
            let streams = try await provider.liveFollowedStreams()
            if !Task.isCancelled { state = .loaded(streams) }
        } catch {
            guard !Task.isCancelled else { return }
            Log.twitch.error("Loading streams failed: \(Log.redacted(error), privacy: .public)")
            state = .failed
        }
    }
}
