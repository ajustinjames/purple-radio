# Purple Radio: app architecture (first draft)

Status: first draft for the MVP ([#29](https://github.com/ajustinjames/purple-radio/issues/29)). It describes how sign-in, followed streams and playback work together. It isn't the final HLD; open product and feasibility questions stay in the [PRD](prd.md#open-decisions-and-feasibility-risks).

## Source layout

The Apple Watch app's sources live in `apple/PurpleRadio/PurpleRadio Watch App/`, grouped by feature. It's a synchronized folder, so new files and folders join the app target without project file edits:

| Folder | Contents |
| --- | --- |
| `App/` | App entry point, `AppModel`, and `RootView`, which switches between signed-out and signed-in views. |
| `SignIn/` | QR sign-in UI and flow, `TwitchCredentials`, and the `TokenStore` protocol with its Keychain implementation ([#19](https://github.com/ajustinjames/purple-radio/issues/19)). |
| `Streams/` | Followed live streams view, the `LiveStream` model, and the `FollowedStreamsProvider` protocol with its Helix implementation ([#20](https://github.com/ajustinjames/purple-radio/issues/20)). |
| `Twitch/` | Device authorization and the HTTP transport shared with Helix. |
| `Playback/` | `AudioSession`, the `AudioSourceResolver` protocol, the player, and Now Playing ([#21](https://github.com/ajustinjames/purple-radio/issues/21), [#23](https://github.com/ajustinjames/purple-radio/issues/23)). |
| `Playback/Source/` | `TwitchAudioSource` is the **only** code that calls undocumented Twitch endpoints (`gql.twitch.tv`, Usher). |
| `Support/` | Logging and `AppConfiguration`. |

The asset catalog stays at the top of the folder.

Keep the undocumented playback flow inside `Playback/Source/`, behind `AudioSourceResolver`. Its output is an audio-only media playlist URL for a `LiveStream`. Nothing else should depend on how that URL was obtained, so the flow can be replaced or removed after the [distribution review](https://github.com/ajustinjames/purple-radio/issues/16).

## State and navigation

`AppModel` owns the session and playback model. On launch, `RootView` waits for credential restoration before choosing a screen. If credentials are missing or unreadable, the watch shows sign-in. A restored or newly authorized session gets a fresh followed-streams list. Ending the session stops playback and discards the list.

## Sign-in and credentials

The watch uses the [Twitch device code grant](https://dev.twitch.tv/docs/authentication/getting-tokens-oauth/#device-code-grant-flow) as a public client with no client secret. It requests only `user:read:follows`. The QR code contains the full verification URL. The watch also shows the short user code and a readable activation address with the query removed.

| Event | Watch behavior |
| --- | --- |
| Waiting for approval | Wait for the supplied poll interval, with a one-second minimum, before each request. A pending response or network error during polling leaves the code on screen. |
| Twitch asks the app to slow down | Add five seconds to the interval for the remaining life of that code. |
| Code expires | Request a replacement on the same screen. Treat an invalid device code as expired. Use the local deadline to interpret an otherwise unrecognized HTTP 400 response. |
| Approval succeeds | Save the credentials before showing followed channels. |
| Code request, QR encoding or credential storage fails, or Twitch rejects the request | Offer Try Again to start a new attempt. |

The QR encoder chooses the smallest version from 1 through 10 that fits the UTF-8 payload in byte mode with level M error correction. It scores all eight masks and uses the lowest penalty. Payloads above 213 bytes fail. A two-module white margin leaves more room for the symbol on the watch. Scan reliability at this size needs physical testing.

### Session lifetime

`TwitchSession` stores both tokens, expiry and scopes in one device-only Keychain item. The item uses `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` so background refresh can read it after the first unlock. The app [validates the access token](https://dev.twitch.tv/docs/authentication/validate-tokens/) when it enters the signed-in state and hourly while the validation task runs.

- Refresh when five minutes or less remain, or when Twitch rejects the current token. If another request already replaced the rejected token, reuse its replacement.
- [Device-flow refresh tokens](https://dev.twitch.tv/docs/authentication/getting-tokens-oauth/#device-code-grant-flow) are single use and expire after 30 days of inactivity. Concurrent callers share one refresh. Save the new pair before returning the access token.
- If Twitch rejects the refresh token, clear stored credentials and notify the app to return to sign-in. Temporary network failures leave the session in place.
- Explicit sign-out cancels and awaits any pending refresh before clearing the Keychain. This prevents a late write from restoring the session. The watch then attempts to revoke the previous access token. Revocation failure leaves the listener signed out.

## Listening loop

### Followed channels

On list launch and manual refresh, `HelixFollowedStreams` looks up the viewer and pages through [Get Followed Streams](https://dev.twitch.tv/docs/api/reference/streams#get-followed-streams). Keep the first occurrence of each broadcaster because channels can change position across pages. A repeated cursor fails the request. On HTTP 401, retry once through the shared session. Only a successful empty result shows “No live channels”. A failed request offers Refresh.

### Selecting audio

`TwitchAudioSource` uses the channel login and configured client ID. Its requests omit viewer credentials and browser cookies. Select the first variant with exactly one `VIDEO="audio_only"` attribute, exactly one `CODECS="mp4a.40.2"` attribute, no resolution and an HTTPS media URL. Pass only that URL to AVPlayer. Passing the multivariant playlist could allow video selection. Stitched ads remain intact, so the variant label alone cannot guarantee audio-only transfer. See the [distribution note](app-store-mvp.md).

### Playback and recovery

`WatchAudioPlayer` activates the shared audio session with the playback category and long-form audio policy, then manages AVPlayer, Now Playing metadata and remote controls. Background playback uses `UIBackgroundModes` with `audio`, based on the [watch experiment](mini-poc-audio-feasibility.md#physical-watch-smoke-test--2026-11-03).

| Event | Watch behavior |
| --- | --- |
| Return to the list | Keep listening. The waveform row reopens the current player. |
| Change channel | Cancel the old request and ignore late callbacks. If route activation is still pending, only the latest selection can start audio. |
| Stop, including while connecting | Cancel startup, release playback resources, clear the current selection and return to the list. |
| Temporary stall | Let AVPlayer buffer and show Connecting while it waits. |
| Playlist returns HTTP 404 or playback ends | Show Stream ended. Try Again resolves a fresh playlist. |
| Missing audio variant, unavailable stream or terminal player error | Show the failure and offer Try Again. Never fall back to video. |

Network handoff, interruptions and long-running playback still need device checks under [#24](https://github.com/ajustinjames/purple-radio/issues/24).

## Views

Build screens from system SwiftUI and WatchKit components wherever possible, for compatibility with future watchOS releases and speed of development (owner decision, 2026-11-04). Use `NavigationStack` and `List` for the followed streams, `ContentUnavailableView` for empty and error states, `ProgressView` for loading, and `confirmationDialog` for sign-out. Playback uses WatchKit's `NowPlayingView`, fed through `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter`, instead of custom player controls. Write a custom view only when no system component fits, such as the sign-in QR code: Core Image isn't in the watchOS SDK, so there's no system QR generator.

The [watch screen mockups](mockups/watch-screens.html) show each screen and state, and the components it uses.

## Services and dependencies

Inject services through initializers starting with `AppModel`. Reserve singletons for system services such as `AVAudioSession.sharedInstance()`. Feature views read their observable models. Unit tests can substitute the HTTP transport, credential store, followed-streams provider, audio resolver and player independently. Production uses `URLSession` for HTTP and `KeychainTokenStore` for credentials. Only `TwitchSession` manages token renewal.

## Concurrency

The project uses Swift 6 language mode with strict concurrency. The app target keeps the template's defaults: main-actor isolation by default and approachable concurrency. So views and models are on the main actor without annotations.

Networking, Keychain access, and playlist parsing run off the main actor in `Sendable` services and return results to the models. Declare those services, the data types they pass around (such as `TwitchCredentials` and `LiveStream`), and their protocols `nonisolated`. Otherwise their conformances, including `Codable`, are tied to the main actor and can't be used from a service.

`nonisolated` alone doesn't move work off the main actor. With approachable concurrency, a `nonisolated async` function runs on its caller's actor, so a service called from a main-actor model would still do its work on the main thread. Make a service an `actor` when it holds mutable state, such as the token refresher. Otherwise mark its blocking or CPU-heavy `async` methods `@concurrent`. Both can conform to the `async` service protocols.

## Configuration

`apple/PurpleRadio/Config/Config.xcconfig` is the base configuration for every target. Signing settings and the Twitch client ID stay in the ignored `Local.xcconfig`. `Config/Info.plist` passes `TWITCH_CLIENT_ID` to `AppConfiguration` as the `$(TWITCH_CLIENT_ID)` build setting, so the committed plist holds no value.

No Twitch client ID is committed ([#31](https://github.com/ajustinjames/purple-radio/issues/31)). `Config.xcconfig` leaves `TWITCH_CLIENT_ID` empty, and each developer sets their own registered app's ID in `Local.xcconfig`. A public client's ID isn't a secret, since anyone can read it from a built app's Info.plist. The reason is ownership: a fork building with our ID would show our app's name when its users approve sign-in, and its traffic would count against our app's Twitch rate limits. `AppConfiguration` treats an empty value as unset, and sign-in shows that it isn't configured rather than failing. A fresh clone with no `Local.xcconfig` still builds and passes the unit tests, which don't call Twitch. If a CI job ever needs the ID, such as a release build, store it as a GitHub Actions variable or secret and pass it to `xcodebuild` as `TWITCH_CLIENT_ID=...`; don't write it into a committed file.

## Logging and secrets

- Use the `Log` loggers. Log errors with `Log.redacted(_:)`, which keeps only the domain and code.
- Never log tokens, device codes, verification URLs, signed playlist URLs or raw error descriptions. Networking and player errors can embed signed URLs. Both `DeviceAuthorization` and `TwitchCredentials` redact their descriptions.
- Store credentials only through `TokenStore`, which means the Keychain on device.

## Testing

Unit tests in `apple/PurpleRadio/PurpleRadio Watch AppTests/` use Swift Testing and run in CI on the watch simulator. They cover logic that doesn't need a device: playlist parsing and variant selection, Helix response decoding, and token expiry handling. Feature models are tested with fake services. The test target isn't main-actor by default, so mark tests of main-actor types, such as feature models, `@MainActor`. The Keychain store's test needs a signed build: unsigned builds, including CI's, lack the Keychain entitlement, so it's skipped there and runs when you test from Xcode with signing. Playback, audio routes, and background behavior, including `AudioSession`, are checked on the physical watch.

`apple/PurpleRadio/PurpleRadio Watch AppUITests/` checks signed-out launch and the path from a live channel through an offline error, retry and Stop. The latter uses a simulated source in Debug simulator builds so it can run without an account or audio route. CI skips UI tests because they take a few minutes. Run the full scheme locally before merging app changes. Code that does something needs a test in the same change. Declarations such as protocols and plain data types don't.
