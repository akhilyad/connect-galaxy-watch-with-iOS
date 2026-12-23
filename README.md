<div align="center">

<img src="docs/images/logo.png" alt="Onyx logo: a ring split diagonally into a dark half and a blue half" width="140">

# Onyx + WatchLink

**Use a Samsung Galaxy Watch with an iPhone.**

Calls, notifications and music from the iPhone, on the watch.<br />
Watch faces, settings and health readings from the watch, on the iPhone.

[![Build](https://github.com/akhilyad/connect-galaxy-watch-with-iOS/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/akhilyad/connect-galaxy-watch-with-iOS/actions/workflows/build.yml)
![iOS 18 or later](https://img.shields.io/badge/iOS-18%2B-000000?style=flat-square&logo=apple)
![Android API 33 or later on the watch](https://img.shields.io/badge/Wear%20OS-API%2033%2B-4285F4?style=flat-square&logo=wearos&logoColor=white)
[![GitHub stars](https://img.shields.io/github/stars/akhilyad/connect-galaxy-watch-with-iOS?style=flat-square&logo=github)](https://github.com/akhilyad/connect-galaxy-watch-with-iOS/stargazers)

<a href="#get-started"><img alt="Get started" src="https://img.shields.io/badge/Get%20started-0B7A4B?style=for-the-badge" height="40"></a> <a href="https://github.com/akhilyad/connect-galaxy-watch-with-iOS/releases/latest"><img alt="Download the latest release" src="https://img.shields.io/badge/Download-1F6FEB?style=for-the-badge&logo=github&logoColor=white" height="40"></a>

<br />

<img src="docs/images/hero.png" alt="Three Onyx screens on iPhone: a choice of four watch faces, the home screen showing a Galaxy Watch7 with Everything works underneath, and the notifications page in dark mode with quiet hours and a switch for each app." width="1000" />

<sub>Onyx on the iPhone. The app screens in this README are simulator captures with sample data, in drawn phone frames.</sub>

</div>

## What it does

Samsung's phone app for the Galaxy Watch 7 needs an Android phone. This project
connects the watch to an iPhone with two apps:

| App | Runs on | Job |
|---|---|---|
| **WatchLink** (`watch/`) | The watch, Wear OS, Kotlin | Holds the Bluetooth link. Shows notifications, takes calls, controls music, records heart rate and steps. |
| **Onyx** (`iphone/`) | The iPhone, iOS 18+, SwiftUI | Shows whether the link really works. Changes alerts, watch faces, tiles and settings. |

Notifications, calls and music need **only WatchLink**. Onyx is optional.
There is no account to create.

## Get started

You need the watch, the iPhone, and a computer with
[adb](https://developer.android.com/tools/adb) to install WatchLink.

### 1. Install WatchLink on the watch

Download the WatchLink file, ending in `.apk`, from the [latest release](https://github.com/akhilyad/connect-galaxy-watch-with-iOS/releases/latest).
On the watch, turn on **Developer options** and **Wireless debugging**. Then, with
the addresses and code the watch shows:

```bash
adb pair <watch-ip>:<pairing-port>
adb connect <watch-ip>:<port>
adb install -r <downloaded-file>.apk
```

### 2. Pair the iPhone

<img src="docs/images/pairing.png" alt="WatchLink on a round watch screen saying No iPhone yet, with a Pair iPhone button, next to Onyx's three pairing steps on the iPhone." width="800" />

<sub>Left: captured on a Galaxy Watch 7 running WatchLink 0.1.3; newer versions have more buttons further down. Right: the same steps in Onyx.</sub>

1. Turn off Bluetooth on any other phone paired with the watch. The watch may stay invisible while it is connected to one.
2. On the watch, open WatchLink, allow what it asks for and tap **Pair iPhone**.
3. On the iPhone, open **Settings > Bluetooth**, tap the watch, then **Pair**. Allow notifications if it asks.
4. Tap (i) next to the watch and turn on **Share System Notifications**.
5. For call audio on the watch, tap the watch once more in that list.

Notifications, calls and music now go to the watch. You can stop here.

### 3. Add Onyx to the iPhone (optional)

Download the Onyx file, ending in `.ipa`, from the [latest release](https://github.com/akhilyad/connect-galaxy-watch-with-iOS/releases/latest).
It isn't signed for a real iPhone, so install it with a tool that signs it with your
Apple Account.
[iloader](https://github.com/nab138/iloader) 2.4.5 has worked. Then open Onyx, tap
**Set up the watch**, and **Find the watch**.

> [!IMPORTANT]
> With a free Apple Account the install expires after 7 days and has to be
> repeated. Once expired, Onyx won't open, but calls, notifications and music keep
> working. An install made with iloader also can't save to Apple Health.

## Features

### Link: see what works, and fix what doesn't

<img src="docs/images/alerts-and-link.png" alt="The Link page listing two things to fix, with alerts blocked on the watch and how to allow them, next to the Notifications page with nine alerts today and quiet hours from 10 PM to 7 AM." width="800" />

Alerts, calls, music and health each show their state and when they last worked.
If one fails, Onyx says what to change. Quiet hours and per-app switches are
applied on the watch, so they hold even when Onyx is closed.

### Watch faces and tiles

<img src="docs/images/faces-and-tiles.png" alt="The Watch faces page with the Clear, Stack, Classic and Photo faces in coral and five colour choices, next to the Tiles page previewing steps, heart rate and watch battery." width="800" />

Four faces in five colours, one of them with your own photo, sent over Bluetooth.
The Onyx tile shows up to three lines you choose. Faces need Wear OS 6, and the
watch asks for permission the first time.

### Quick panel and apps

<img src="docs/images/quick-panel-and-apps.png" alt="The Quick panel page with media, ringtone and notification volume sliders and screen settings below, next to the list of apps on the watch." width="800" />

Set volumes, make the watch ring to find it, or open one of its apps. Each change
is read back from the watch before Onyx shows it as done.
Screen settings and Do Not Disturb stay read-only until you
[allow them](#allow-screen-settings).

### Health

<img src="docs/images/health.png" alt="The Health page with a heart rate of 71 bpm and 3,591 steps today, each with a chart by hour, next to the home screen in dark mode." width="800" />

The watch records heart rate and steps in the background and keeps them until the
iPhone has them, for up to 14 days. Onyx can add them to Apple Health if it was
signed with the HealthKit permission. This is not a medical device.

## What has been tested

On a Galaxy Watch 7 and an iPhone 16, up to version 0.1.37:

| Feature | On real devices |
|---|---|
| Notifications on the watch | Works |
| Calls: ringing, speaker and microphone on the watch | Works |
| Find my watch | Works |
| Watch faces, including the photo face | Works |
| Do Not Disturb, brightness, always-on display, raise and touch to wake | Works, once allowed |
| Music | Link works, controls not confirmed yet |
| Onyx tile, automatic brightness switch | Not confirmed yet |
| Reconnecting after the iPhone was out of range | Not confirmed yet |
| Saving to Apple Health | Not possible with an iloader install, otherwise untested |

**What it can't do:** reply to messages from the watch, switch to Samsung's own
watch faces, or reorder the watch's tiles, apps and quick panel buttons.

## How it works

```mermaid
flowchart LR
    subgraph iPhone
        iOS["iOS<br/>notifications, calls, music"]
        Onyx["Onyx<br/>(optional)"]
        AH["Apple Health"]
    end
    subgraph Watch["Galaxy Watch"]
        WL["WatchLink"]
        WOS["Wear OS<br/>alerts, Phone app, faces, sensors"]
    end
    Log[("Online log<br/>(optional)")]
    iOS -- "ANCS: notifications" --> WL
    iOS <-- "AMS: music" --> WL
    iOS <-- "Hands-free: calls" --> WOS
    WL <--> WOS
    Onyx <-- "Onyx's own Bluetooth service" --> WL
    Onyx -. "heart rate, steps" .-> AH
    Onyx -. "times, counts, errors" .-> Log
```

ANCS and AMS are Bluetooth services built into iOS, which is why the basics need no
iPhone app. Onyx talks to WatchLink through a separate service, described message
by message in [docs/PROTOCOL.md](docs/PROTOCOL.md).

## Allow screen settings

Wear OS doesn't let an app change these by default. With the watch connected
over adb, you can allow it:

```bash
adb shell pm grant app.watchlink android.permission.WRITE_SECURE_SETTINGS  # always-on, raise and touch to wake
adb shell appops set app.watchlink WRITE_SETTINGS allow                    # brightness
adb shell cmd notification allow_dnd app.watchlink                         # Do Not Disturb
```

> [!WARNING]
> `WRITE_SECURE_SETTINGS` reaches further than these switches: it lets WatchLink
> change other protected watch settings too. Undo it with
> `adb shell pm revoke app.watchlink android.permission.WRITE_SECURE_SETTINGS`.

## Privacy

- Messages, names and numbers go between the iPhone and the watch over an encrypted Bluetooth link.
- WatchLink uses the internet only for app icons: it sends an app's identifier to Apple's public App Store service.
- Onyx can keep an online log of link times, counts and errors. Setup asks first. It never holds messages, names, numbers or health readings, and turning it off deletes it. See [backend/README.md](backend/README.md).

## Build it yourself

[GitHub Actions](.github/workflows/build.yml) tests and builds both apps for every
pull request and every push to `main`, so you don't need a Mac to get an `.ipa`.

**Watch app.** Needs Java 17, Python 3, and the Android SDK with `ANDROID_HOME` set.
The first script builds the watch faces that go inside the app.

```bash
cd watch
faces/build.sh
./gradlew testDebugUnitTest assembleDebug
# app/build/outputs/apk/debug/app-debug.apk
```

**iPhone app.** Needs a Mac with Xcode and Homebrew.

```bash
cd iphone
brew install xcodegen
xcodegen generate
open Onyx.xcodeproj
```

A debug build in the simulator can show any screen with sample data and no watch.
With Onyx installed in a running simulator:

```bash
xcrun simctl launch booted app.watchlink.Onyx -demo good -screen watch
```

Use `-demo trouble` for a failing link. The screen names are listed in
[Demo.swift](iphone/Onyx/Demo.swift).

> [!CAUTION]
> `watch/test-signing.keystore` and `watch/faces/faces.keystore` are throwaway keys
> with a public password. They keep test builds updatable. Replace them before you
> share your own build, and point `OnlineLog.swift` at your own Supabase project.

## Project layout

| Path | Contents |
|---|---|
| [`watch/app`](watch/app) | WatchLink and its unit tests |
| [`watch/faces`](watch/faces) | The watch faces, described in Python and built as Watch Face Format |
| [`iphone/Onyx`](iphone/Onyx) | Onyx |
| [`iphone/OnyxTests`](iphone/OnyxTests) | Its unit tests |
| [`backend`](backend) | Database schema for the online log |
| [`docs`](docs) | Bluetooth protocol and README images |

## Contributing

[Open an issue](https://github.com/akhilyad/connect-galaxy-watch-with-iOS/issues) for a bug,
with your watch model and both app versions, or
[send a pull request](https://github.com/akhilyad/connect-galaxy-watch-with-iOS/pulls).
Results from other Galaxy Watch models are especially useful.

## Credits and license

The Bluetooth, call and music code is adapted from
[galaxy-watch-ios](https://github.com/asp616848/galaxy-watch-ios) by Abhijeet
Shashwat, under the MIT license in [THIRD_PARTY_LICENSE](THIRD_PARTY_LICENSE).
Pairing from the iPhone's own Bluetooth settings follows the approach of
[Galaxios](https://github.com/sherifrahim/galaxios). The fonts in the watch faces
are under the [SIL Open Font License](watch/faces/OFL.txt).

The rest of the project has no license file yet.

Not affiliated with Samsung or Apple.
