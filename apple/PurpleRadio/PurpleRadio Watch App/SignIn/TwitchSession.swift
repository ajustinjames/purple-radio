import Foundation
import OSLog

actor TwitchSession {
    enum SessionError: Error, Equatable {
        case signedOut
    }

    static let refreshMargin: TimeInterval = 5 * 60

    private let auth: any TwitchAuthAPI
    private let store: any TokenStore
    private let now: @Sendable () -> Date
    private var credentials: TwitchCredentials?
    private var refreshTask: Task<TwitchCredentials, any Error>?
    private let endedContinuation: AsyncStream<Void>.Continuation

    // Only involuntary sign-outs signal this stream.
    nonisolated let ended: AsyncStream<Void>

    init(auth: any TwitchAuthAPI, store: any TokenStore, now: @escaping @Sendable () -> Date = { Date() }) {
        self.auth = auth
        self.store = store
        self.now = now
        (ended, endedContinuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    func restore() async -> Bool {
        do {
            credentials = try await store.load()
        } catch {
            Log.signIn.error("Loading credentials failed: \(Log.redacted(error), privacy: .public)")
            credentials = nil
        }
        return credentials != nil
    }

    func begin(with credentials: TwitchCredentials) async throws {
        try await store.save(credentials)
        self.credentials = credentials
    }

    func accessToken() async throws -> String {
        guard let credentials else { throw SessionError.signedOut }
        if credentials.expiresAt.timeIntervalSince(now()) > Self.refreshMargin {
            return credentials.accessToken
        }
        return try await refreshed().accessToken
    }

    func accessToken(replacing rejectedToken: String) async throws -> String {
        guard let credentials else { throw SessionError.signedOut }
        if credentials.accessToken != rejectedToken { return credentials.accessToken }
        return try await refreshed().accessToken
    }

    func validate() async {
        guard let token = credentials?.accessToken else { return }
        do {
            if try await auth.validate(accessToken: token) { return }
            _ = try await accessToken(replacing: token)
        } catch {
            Log.signIn.error("Token validation failed: \(Log.redacted(error), privacy: .public)")
        }
    }

    func signOut() async {
        let token = credentials?.accessToken
        credentials = nil
        // A late Keychain write could restore credentials after sign-out.
        if let refreshTask {
            refreshTask.cancel()
            _ = await refreshTask.result
        }
        await clear()
        guard let token else { return }
        do {
            try await auth.revoke(accessToken: token)
        } catch {
            Log.signIn.error("Token revocation failed: \(Log.redacted(error), privacy: .public)")
        }
    }

    // MARK: - Refresh

    private func refreshed() async throws -> TwitchCredentials {
        // A refresh token can be spent only once.
        if let refreshTask {
            do {
                let renewed = try await refreshTask.value
                guard credentials != nil else { throw SessionError.signedOut }
                return renewed
            } catch TwitchAuthError.invalidRefreshToken {
                throw SessionError.signedOut  // The caller that started it ends the session.
            }
        }
        guard let current = credentials else { throw SessionError.signedOut }

        let task = Task { [auth, store] in
            let renewed = try await auth.refresh(current)
            try Task.checkCancellation()
            try await store.save(renewed)
            return renewed
        }
        refreshTask = task
        defer { refreshTask = nil }
        do {
            let renewed = try await task.value
            guard credentials != nil else { throw SessionError.signedOut }
            credentials = renewed
            return renewed
        } catch TwitchAuthError.invalidRefreshToken {
            guard credentials != nil else { throw SessionError.signedOut }
            Log.signIn.notice("Refresh token rejected; signing out")
            await clear()
            endedContinuation.yield()
            throw SessionError.signedOut
        }
    }

    private func clear() async {
        credentials = nil
        do {
            try await store.clear()
        } catch {
            Log.signIn.error("Clearing credentials failed: \(Log.redacted(error), privacy: .public)")
        }
    }
}
