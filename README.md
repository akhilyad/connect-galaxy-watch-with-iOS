# Onyx and WatchLink

Two apps that connect a Samsung Galaxy Watch 7 to an iPhone: `watch/` (Wear OS, Kotlin) and `iphone/` (iOS 18+, SwiftUI). The watch app is called WatchLink and the iPhone app Onyx. `backend/` is a small online log.

| Feature | How | Checked on real devices |
|---|---|---|
| Notifications | Apple's ANCS Bluetooth service | Not yet |
| Cellular calls: answer, decline, call back | Hands-free profile, with ANCS as fallback | Not yet |
| Music controls | Apple's AMS Bluetooth service | Not yet |
| Heart rate and steps to Apple Health | Wear OS Health Services, synced over Bluetooth | Not yet |

Onyx shows whether each of these really works, sets alert rules, finds the watch and helps repair the link. Everything except heart rate, steps and alert rules works without it.

There is no account. Onyx can keep an online log of link times, counts and errors, which is asked about during setup and never holds messages, names, numbers or health readings (see `backend/README.md`). The watch's only internet lookup is for app icons: it sends an app's identifier to Apple's public App Store service and keeps the icon.

Not a medical device.

## Builds

GitHub Actions builds both apps on every push: `watch-app` (an `.apk`) and `iphone-app` (an `.ipa` that must be signed with an Apple Account before an iPhone accepts it).

`watch/test-signing.keystore` is a throwaway key with a public password. It keeps test builds updatable. Replace it before sharing the app with anyone else.

## Pairing

No app is needed on the iPhone for notifications, calls and music:

1. Turn off Bluetooth on any other phone paired with the watch. The watch may stay invisible while it is connected to one.
2. On the watch, open WatchLink, allow what it asks for and tap **Pair iPhone**.
3. On the iPhone: Settings > Bluetooth, tap the watch, then **Pair**. Allow notifications if it asks.
4. Tap (i) next to the watch and turn on **Share System Notifications**.
5. For call audio on the watch, tap the watch once more in that list.

In Onyx, tap **Find the watch**, then **Pair**.

## Credit

The Bluetooth, call and music code is adapted from [galaxy-watch-ios](https://github.com/asp616848/galaxy-watch-ios) by Abhijeet Shashwat, MIT licence, in `THIRD_PARTY_LICENSE`. Pairing from the iPhone's own Bluetooth settings follows the approach of [Galaxios](https://github.com/sherifrahim/galaxios).
