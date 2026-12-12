# Purple Radio and App Store distribution

Status as of 2026-12-11 — native Twitch listening remains the MVP. Public distribution is unresolved in [#16](https://github.com/ajustinjames/purple-radio/issues/16). The maintainer reported an automated reply from Twitch saying it does not grant formal approval, written permission or separate commercial agreements on request. The reply did not authorize this app. No further outreach is scheduled.

## Watch playback

The MVP follows the [watch experiment](mini-poc-audio-feasibility.md#physical-watch-smoke-test--2026-11-03). The watch requests a playback token, fetches the Usher playlist and selects an explicit AAC audio variant before starting playback. It leaves ads intact. The experiment used a different client ID. Whether Twitch accepts Purple Radio’s registered client ID for playback is unverified. Viewer sign-in grants access to followed channels. Subscriber entitlements during playback are unverified.

## Distribution questions

- [Get Followed Streams](https://dev.twitch.tv/docs/api/reference/streams#get-followed-streams) returns channel metadata without playable URLs. Twitch documents a [video embed](https://dev.twitch.tv/docs/embed/video-and-clips/) with a minimum size of 400 × 300 pixels. No documented native live audio URL was found in the public API reviewed.
- [Twitch’s Developer Services Agreement](https://legal.twitch.com/en/legal/developer-agreement/), section XI, paragraph I, requires prior written permission for undocumented access. This applies to access itself. The separate video player requirement in Schedule 1, D.1 raises another question for [video-bearing ads](mini-poc-audio-feasibility.md#twitch-serves-video-inside-the-audio-only-rendition-during-ads). Playing the playlist unchanged preserves those ads but cannot establish audio-only transfer or compliance.
- [Apple’s guidelines 5.2.2 and 5.2.3](https://developer.apple.com/app-store/review/guidelines/#intellectual-property) require the service’s terms to permit the use and allow Apple to request evidence. Before public distribution, record the basis for access and playback, any ad or entitlement requirements and the evidence available for App Review. The automated reply provides no such evidence.

## Remaining submission work

Verify the [listening loop](prd.md#mvp-complete-listening-loop) on a physical watch. Supply an [icon](../AI_POLICY.md), screenshots, support contact, a public privacy policy linked in the app and App Store Connect, accurate privacy and age-rating answers and a working reviewer account. Validate the signed archive. See [Apple’s review checklist and guidelines 2.1 and 5.1.1](https://developer.apple.com/app-store/review/guidelines/).
