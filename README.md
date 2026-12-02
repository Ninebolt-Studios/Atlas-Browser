# Atlas

A small, fast, quiet browser for **iPhone, iPad, Mac and Windows**, by Ninebolt Studios.

**Website:** https://ninebolt-studios.github.io/Atlas-Browser/

## Get it

| Device | How |
|---|---|
| iPhone & iPad | Open [Atlas.mobileconfig](https://ninebolt-studios.github.io/Atlas-Browser/Atlas.mobileconfig) in Safari, then **Settings → Profile Downloaded → Install**. (Or open the [web app](https://ninebolt-studios.github.io/Atlas-Browser/app/) and tap **Share → Add to Home Screen**.) |
| iPhone & iPad (full app) | Install [Atlas.ipa](https://github.com/Ninebolt-Studios/Atlas-Browser/releases/download/atlas-latest/Atlas.ipa) with Sideloadly. Needs an Apple ID owned by someone 13 or older; reinstall every 7 days. |
| Windows | [Atlas-Windows.exe](https://github.com/Ninebolt-Studios/Atlas-Browser/releases/download/atlas-desktop/Atlas-Windows.exe), with no install needed. |
| Mac (Apple Silicon) | [Atlas-Mac-AppleSilicon.zip](https://github.com/Ninebolt-Studios/Atlas-Browser/releases/download/atlas-desktop/Atlas-Mac-AppleSilicon.zip) |
| Mac (Intel) | [Atlas-Mac-Intel.zip](https://github.com/Ninebolt-Studios/Atlas-Browser/releases/download/atlas-desktop/Atlas-Mac-Intel.zip) |

## What's in this repo

| Folder | What |
|---|---|
| `/` | The website (`index.html`) and the install profile (`Atlas.mobileconfig`) |
| `app/` | Atlas for the Home Screen: one HTML file plus an offline service worker |
| `ios/` | The native iPhone/iPad app in Swift (SwiftUI + WebKit). It also opens in Swift Playgrounds or Xcode. |
| `desktop/` | Atlas for Windows and Mac (Electron) |
| `.github/workflows/` | Cloud builds: `Atlas.ipa` (release `atlas-latest`) and the Windows/Mac downloads (release `atlas-desktop`) |
| `tools/make_atlas_profile.py` | Rebuilds `Atlas.mobileconfig` |
