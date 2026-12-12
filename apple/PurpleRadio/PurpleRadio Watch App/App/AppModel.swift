import Foundation
import Observation

@Observable
final class AppModel {
    enum Phase: Equatable {
        case launching
        case signedOut
        case signedIn
    }

    private(set) var phase: Phase = .launching
    private(set) var signIn: SignInModel?
    private(set) var streams: FollowedStreamsModel?
    let playback: PlaybackModel
    private let clientID: String

    private let auth: (any TwitchAuthAPI)?
    let session: TwitchSession?
    private let sleep: @Sendable (Duration) async throws -> Void

    init(
        auth: (any TwitchAuthAPI)?,
        store: any TokenStore,
        clientID: String = "",
        playback: PlaybackModel? = nil,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.auth = auth
        self.clientID = clientID
        self.playback = playback ?? PlaybackModel(resolver: TwitchAudioSource(clientID: clientID))
        self.session = auth.map { TwitchSession(auth: $0, store: store) }
        self.sleep = sleep
    }

    convenience init(configuration: AppConfiguration = AppConfiguration()) {
        self.init(
            auth: configuration.twitchClientID.map { TwitchAuthClient(clientID: $0) },
            store: KeychainTokenStore(),
            clientID: configuration.twitchClientID ?? ""
        )
    }

    func start() async {
        guard let session else {
            enterSignedOut()
            return
        }
        if await session.restore() {
            enterSignedIn()
        } else {
            enterSignedOut()
        }
        for await _ in session.ended {
            enterSignedOut()
        }
    }

    func validatePeriodically() async {
        guard let session else { return }
        while phase == .signedIn {
            await session.validate()
            do {
                try await sleep(.seconds(60 * 60))
            } catch {
                return
            }
        }
    }

    func signOut() async {
        phase = .launching
        streams = nil
        playback.stop()
        await session?.signOut()
        enterSignedOut()
    }

    private func enterSignedIn() {
        guard let session else { return }
        streams = FollowedStreamsModel(provider: HelixFollowedStreams(clientID: clientID, session: session))
        signIn = nil
        phase = .signedIn
    }

    private func enterSignedOut() {
        playback.stop()
        streams = nil
        phase = .signedOut
        guard let auth, let session else {
            signIn = nil
            return
        }
        signIn = SignInModel(auth: auth, session: session) { [weak self] in
            self?.enterSignedIn()
        }
    }
}
