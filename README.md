# Wick Browser by Ninebolt Studios

**Wick Browser** is a free, open-source, small, fast, private web browser for **iPhone, iPad, Android, Mac and Windows**, made by **Ninebolt Studios**. It blocks ads and trackers, syncs your tabs with end-to-end encryption, and doesn't watch you. (Wick used to be called Atlas.)

**Website:** https://wick.browser-atlas.workers.dev

## Get Wick Browser

| Device | How |
|---|---|
| iPhone & iPad (web app) | Open the [web app](https://wick.browser-atlas.workers.dev/app/) in Safari and tap **Share → Add to Home Screen**. |
| iPhone & iPad (full app) | Install [Wick.ipa](https://github.com/Ninebolt-Studios/Atlas-Browser/releases/download/atlas-latest/Wick.ipa) with Sideloadly. Needs an Apple ID owned by someone 13 or older; reinstall every 7 days. |
| Android (Samsung, Pixel, …) | [Wick-Android.apk](https://github.com/Ninebolt-Studios/Atlas-Browser/releases/download/atlas-android/Wick-Android.apk): download on the phone and tap to install. |
| Windows 10 & 11 | [Wick-Windows.exe](https://github.com/Ninebolt-Studios/Atlas-Browser/releases/download/atlas-desktop/Wick-Windows.exe): a small installer, no admin password. |
| Mac (Apple Silicon & Intel) | [Wick-Mac.dmg](https://github.com/Ninebolt-Studios/Atlas-Browser/releases/download/atlas-desktop/Wick-Mac.dmg) |

Inside the code, the app is still called `atlas` (folders, file names and ids), so older installs and links keep working.

## License

Wick Browser is open source under the [MIT License](LICENSE). Copyright © 2026 Ninebolt Studios.

## What's in this repo

| Folder | What |
|---|---|
| `/` | The website (`index.html`) and the install profile (`Atlas.mobileconfig`) |
| `app/` | Atlas for the Home Screen: one HTML file plus an offline service worker |
| `ios/` | The native iPhone, iPad and Mac app in Swift (SwiftUI + WebKit; the Mac build uses Mac Catalyst). It also opens in Swift Playgrounds or Xcode. |
| `android/` | Atlas for Android (Kotlin, native views + Android WebView) |
| `windows/` | Atlas for Windows (C# / WPF on .NET Framework 4.8 + Edge WebView2, both built into Windows) |
| `.github/workflows/` | Cloud builds: `Atlas.ipa` (release `atlas-latest`) the Windows/Mac downloads (release `atlas-desktop`) and the Android APK (release `atlas-android`) |
| `tools/make_atlas_profile.py` | Rebuilds `Atlas.mobileconfig` |
