import AVFoundation
import OSLog

enum AudioSession {
    static func activateForPlayback() async throws -> Bool {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, policy: .longFormAudio, options: [])
        return try await session.activate(options: [])
    }

    static func deactivate() {
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            Log.playback.error("Audio session deactivation failed: \(Log.redacted(error), privacy: .public)")
        }
    }
}
