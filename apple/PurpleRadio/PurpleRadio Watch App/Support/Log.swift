import Foundation
import OSLog

nonisolated enum Log {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "PurpleRadio"

    static let signIn = Logger(subsystem: subsystem, category: "SignIn")
    static let twitch = Logger(subsystem: subsystem, category: "Twitch")
    static let playback = Logger(subsystem: subsystem, category: "Playback")

    // Network and player error descriptions can contain signed URLs.
    static func redacted(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain) \(error.code)"
    }
}
