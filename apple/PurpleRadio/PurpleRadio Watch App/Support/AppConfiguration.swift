import Foundation

nonisolated struct AppConfiguration: Sendable {
    let twitchClientID: String?

    init(bundle: Bundle = .main) {
        self.init(infoDictionary: bundle.infoDictionary ?? [:])
    }

    init(infoDictionary: [String: Any]) {
        let value = infoDictionary["TwitchClientID"] as? String
        twitchClientID = value?.isEmpty == false ? value : nil
    }
}
