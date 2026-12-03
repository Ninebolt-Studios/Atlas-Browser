# Atlas

A small, fast, quiet browser for **iPhone, iPad, Android, Mac and Windows**, by Ninebolt Studios.

**Website:** https://ninebolt-studios.github.io/Atlas-Browser/

## Get it

| Device | How |
|---|---|
| iPhone & iPad | Open [Atlas.mobileconfig](https://ninebolt-studios.github.io/Atlas-Browser/Atlas.mobileconfig) in Safari, then **Settings → Profile Downloaded → Install**. (Or open the [web app](https://ninebolt-studios.github.io/Atlas-Browser/app/) and tap **Share → Add to Home Screen**.) |
| iPhone & iPad (full app) | Install [Atlas.ipa](https://github.com/Ninebolt-Studios/Atlas-Browser/releases/download/atlas-latest/Atlas.ipa) with Sideloadly. Needs an Apple ID owned by someone 13 or older; reinstall every 7 days. |
| Android (Samsung, Pixel, …) | [Atlas-Android.apk](https://github.com/Ninebolt-Studios/Atlas-Browser/releases/download/atlas-android/Atlas-Android.apk): download on the phone and tap to install. |
| Windows | [Atlas-Windows.exe](https://github.com/Ninebolt-Studios/Atlas-Browser/releases/download/atlas-desktop/Atlas-Windows.exe), with no install needed. |
| Mac (Apple Silicon) | [Atlas-Mac-AppleSilicon.dmg](https://github.com/Ninebolt-Studios/Atlas-Browser/releases/download/atlas-desktop/Atlas-Mac-AppleSilicon.dmg) |
| Mac (Intel) | [Atlas-Mac-Intel.dmg](https://github.com/Ninebolt-Studios/Atlas-Browser/releases/download/atlas-desktop/Atlas-Mac-Intel.dmg) |

## What's in this repo

| Folder | What |
|---|---|
| `/` | The website (`index.html`) and the install profile (`Atlas.mobileconfig`) |
| `app/` | Atlas for the Home Screen: one HTML file plus an offline service worker |
| `ios/` | The native iPhone/iPad app in Swift (SwiftUI + WebKit). It also opens in Swift Playgrounds or Xcode. |
| `android/` | Atlas for Android (Kotlin + WebView) |
| `desktop/` | Atlas for Windows and Mac (Electron) |
| `.github/workflows/` | Cloud builds: `Atlas.ipa` (release `atlas-latest`) the Windows/Mac downloads (release `atlas-desktop`) and the Android APK (release `atlas-android`) |
| `tools/make_atlas_profile.py` | Rebuilds `Atlas.mobileconfig` |
