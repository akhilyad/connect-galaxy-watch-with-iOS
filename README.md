# WatchLink

Two apps that connect a Samsung Galaxy Watch 7 to an iPhone: `watch/` (Wear OS, Kotlin) and `iphone/` (iOS 18+, SwiftUI). "WatchLink" is a working name.

| Feature | How | Checked on real devices |
|---|---|---|
| Notifications | Apple's ANCS Bluetooth service | Not yet |
| Cellular calls: answer, decline, call back | Hands-free profile, with ANCS as fallback | Not yet |
| Music controls | Apple's AMS Bluetooth service | Not yet |
| Heart rate and steps to Apple Health | Wear OS Health Services, synced over Bluetooth | Not yet |

There is no account and no cloud. The one internet lookup is for app icons: the watch sends an app's identifier to Apple's public App Store service and keeps the icon.

Not a medical device.

## Builds

GitHub Actions builds both apps on every push: `watch-app` (an `.apk`) and `iphone-app` (an `.ipa` that must be signed with an Apple Account before an iPhone accepts it).

`watch/test-signing.keystore` is a throwaway key with a public password. It keeps test builds updatable. Replace it before sharing the app with anyone else.

## Pairing

1. Open WatchLink on the watch and allow what it asks for.
2. Open WatchLink on the iPhone, tap **Find the watch**, then **Pair**.
3. On the iPhone: Settings > Bluetooth > (i) next to the watch > **Share System Notifications**.

## Credit

The Bluetooth, call and music code is adapted from [galaxy-watch-ios](https://github.com/asp616848/galaxy-watch-ios) by Abhijeet Shashwat, MIT licence, in `THIRD_PARTY_LICENSE`.
