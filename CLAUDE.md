# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

**Wick** (formerly Atlas) is a small, private web browser by Ninebolt Studios. Only the names people see were changed to Wick. Internal names stay `atlas` on purpose: folders, bundle/package ids (`com.ninebolt.atlas`), build file names (`Atlas.app` inside the build, `Atlas.mobileconfig`, `atlas-512.png`), localStorage keys, data folders, and every sync string (`atlas-vault:`, `atlas-sync-v1`, `app:'atlas'`, `ATLAS1:`). Changing those would break installs, links or sync. Downloads are published under both names: `Wick.ipa`, `Wick-Android.apk`, `Wick-Windows.exe`, `Wick-Mac.dmg` (what the website links to) plus the old `Atlas*` names (old links, and the Windows update check). The Mac .dmg holds the app as `Wick.app` (same bundle id, the executable is still `Atlas`). The app is built **four separate times** (iOS/Mac, Android, Windows, web app), with no shared code between them, plus a website and a sync server:

| Folder | Platform | Stack |
|---|---|---|
| `ios/` | iPhone, iPad **and Mac** (Mac Catalyst, universal arm64 + x86_64) | Swift / SwiftUI + WKWebView, iOS 17+ |
| `android/` | Android | Kotlin, hand-built views (no XML layouts except the widget) + Android WebView, minSdk 24 |
| `windows/` | Windows 10/11 | C# 10 / WPF built **entirely in code** (no XAML files) on .NET Framework 4.8 + Edge WebView2 |
| `app/` | Home Screen web app (iPhone launcher) | One `index.html` (inline CSS + JS) + `sw.js` service worker |
| `index.html` (root) | Marketing website + download page | Static HTML |
| `sync/` | Sync server | Cloudflare Worker + D1 |

**Any user-facing feature is expected on every platform.** When adding or changing a feature, implement it in iOS, Android and Windows, and in the web app where possible. Then update the feature cards in the root `index.html`. The web app opens sites in iOS's own viewer, not in a frame, so page-level features can't exist there: ad blocking, reader view, dark websites, downloads and page scripts.

Live URLs:
- Website and web app: https://wick.browser-atlas.workers.dev (the old https://atlas.browser-atlas.workers.dev gets the same copy; also GitHub Pages: https://ninebolt-studios.github.io/Wick-Browser/)
- Sync server: https://atlas-sync.browser-atlas.workers.dev

Repo: `Ninebolt-Studios/Wick-Browser` (renamed from `Atlas-Browser`; GitHub redirects the old links). Work is committed and pushed **straight to `main`**; every push triggers the cloud builds. A push may print a "repository moved" notice; it's harmless.

## Building and checking

There is no test suite. **CI is the build and test step** for iOS, Mac and Android: the Swift toolchain and Android SDK usually aren't available locally. Push, then check the runs:

```bash
gh api "repos/Ninebolt-Studios/Wick-Browser/actions/runs?head_sha=$(git rev-parse HEAD)&per_page=10" --jq '.workflow_runs[]|.name+"|"+.status+"|"+(.conclusion//"")'
```

Workflows only run when their paths change (each also triggers on edits to its own workflow file, and all can be started by hand with `workflow_dispatch`):

| Workflow | Triggers on | Does | Publishes release |
|---|---|---|---|
| `atlas-ios.yml` | `ios/**` | `xcodegen generate` in `ios/`, unsigned `xcodebuild` for iphoneos on `macos-15-intel`, packages `Atlas.ipa` | `atlas-latest` |
| `atlas-desktop.yml` | `windows/**`, `ios/**` | Windows: `dotnet build`, then runs `Atlas.exe --selftest`, then Inno Setup (`installer.iss`) → `Atlas-Windows.exe`. Mac: Catalyst build, ad-hoc `codesign`, `.dmg` | `atlas-desktop` |
| `atlas-android.yml` | `android/**` | `gradle -p android assembleRelease` (Gradle 8.10.2, JDK 17) → `Atlas-Android.apk` | `atlas-android` |
| `atlas-site.yml` | root html/png/jpg, `Atlas.mobileconfig`, `app/**`, `site/**` | Copies site + `app/` into `site/public`, `wrangler deploy` | — |
| `atlas-sync.yml` | `sync/**` | Creates D1 db/table if needed, deploys worker, commits `app/sync.json` with the worker URL | — |

The `.dmg` is also copied to `Atlas-Mac-AppleSilicon.dmg` and `Atlas-Mac-Intel.dmg`, because old website links use those names. It's the same universal app.

Local checks that do work:
- **Windows compiles on Linux**: `cd windows && dotnet build -c Release -o /tmp/winout`. It uses `Microsoft.NETFramework.ReferenceAssemblies`. The `--selftest` run (crypto check + builds and lays out the whole window) only runs on Windows in CI.
- **Web app JS syntax**: pull the `<script>` body out of `app/index.html` and run `node --check` on it. To try it in a browser, serve `app/` with `python3 -m http.server` and drive it with Playwright.
- `ios/project.yml` (XcodeGen) is the real build definition. `ios/Atlas.swiftpm/Package.swift` exists so the folder also opens in Swift Playgrounds. New Swift files in `Atlas.swiftpm/` are picked up automatically by both.
- The Windows `.csproj` is SDK-style, so new `.cs` files compile automatically.

**After changing `app/`, bump `CACHE` in `app/sw.js`** (e.g. `'atlas-v21'` → `'atlas-v22'`). Otherwise installed web apps keep the old version. `site/_headers` sets `Cache-Control: no-cache` on `/` and `/index.html` for the same reason.

## Cross-platform contracts (must stay identical everywhere)

### Auto-save / sync format
Devices sync through end-to-end encrypted "vaults". The server only ever sees a hash and ciphertext. Implemented separately in `ios/.../SaveSync.swift`, `android/.../Vault.kt`, `windows/Vault.cs` + the `Snapshot`/`ApplyRemote` methods in `MainWindow.cs`, and the sync section of `app/index.html`. These must agree exactly:

- **Secret**: `"u:" + name.trim().lowercase() + "\n" + password`. Older saves used a 16-character code; an old code is normalized to uppercase A–Z/0–9.
- **Vault id**: hex `SHA-256("atlas-vault:" + secret)`
- **Key**: `PBKDF2-SHA256(secret, salt "atlas-sync-v1", 150000 iterations)` → AES-256-GCM
- **Data**: base64url(`iv(12) + ciphertext + tag`)
- **API** (`sync/worker.js`): `GET/PUT /v1/vault/{64-hex-id}`. PUT takes `{data, updated}`; a 409 response returns the newer server copy. Max size is 2 MB. CORS allows the known site origins plus `null` (Android's built-in pages).
- **Snapshot JSON**:
  ```
  {app:'atlas', v:1, at, favs:[{name,url}], tabs:[{id,kind:'site'|'search',label,url,t,group?}],
   recent:[{kind,label,url,t?,n?}], groups:[string], reading:[{url,title,t,read?}],
   engine, wp, wpimg, accent, ...}
  ```
  - Newest change wins (`updated` / `changedAt`).
  - Every platform must **preserve keys it doesn't understand**. Windows merges into the last remote copy. A device that drops `groups` or tab `group` would erase another device's tab groups.
  - Tab groups: `""` is the main group (shown as "Tabs"). A tab whose group isn't in `groups` falls back to `""`.

### Shared constants
- **Search engines**: `ddg, google, bing, brave, startpage, ecosia`.
- **Shortcuts**: `w, yt, gh, r, a, m, g` + a space + query (the web app also has `img`).
- **Wallpaper keys**: `wick` (the default: dark with a warm glow), `flame` (the Wick wallpaper, live: the glow flickers like a candle), `live` (animated), `aurora, dusk, ember, ocean, forest, sunset, rose, mint, midnight, black, photo`.
  - Dark wallpapers (white text): `wick`, `flame`, `black`, `midnight`, `photo`. In the web app these also switch the panels to warm dark cards (`body.dk`).
  - Each platform has its own copy of the blob colors. Keep them in sync: Swift `Wallpaper.swift`, Kotlin `Look.kt`, C# `Theme.cs` `Sets`, web `WP` map.
  - `wpimg` is a JPEG data URL, synced only when it's under ~900 KB.
- **Accents**: `blue, purple, green, orange, pink, white`. Default is `orange` (the flame). Every app has a color picker, and the accent syncs.

### Page scripts
`ios/Atlas.swiftpm/PageScripts.swift` is the **source of truth** for the JavaScript injected into pages: `darkMode`, `keepPlaying` (background audio), `extractArticle` (reader view), the reader page HTML, `ReaderTheme` (paper/white/sepia/night) and `ReaderFont` (serif/sans/rounded). `android/.../Scripts.kt` and `windows/Scripts.cs` were **generated from it** by a small Python script that pulls out each `static let name = #"""...""""#` block. The script isn't in the repo; it was a scratch file. When you change a script, copy it to every platform that has it. In C# verbatim strings, `"` is written `""`.

The three files don't hold the same set of scripts:
- iOS only: `pickElementToHide` / `cancelPick` / `hiddenElementsScript` (the "hide this element" picker, saved per site in `BrowserStore.hiddenElements`).
- Android and iOS have `keepPlaying`; Windows doesn't.
- Windows only: `ScrollWatch` (sends the `atlas:bars:hide|show` message).
- Android and Windows: `hideCss` / `HideCss` wraps filter-list CSS for injection.

### Ad blocking (two layers)
1. **Built-in list**: `tools/blocklist.txt` → `python3 tools/blocklist.py` writes it between the `// BLOCKLIST START` / `// BLOCKLIST END` markers in `windows/MainWindow.cs`, `android/.../MainActivity.kt` and `ios/.../ContentBlocker.swift`. Don't edit those arrays by hand.
2. **EasyList + EasyPrivacy**: downloaded **on the device** at runtime, refreshed weekly, with a mirror at `easylist-downloads.adblockplus.org`. Nothing is bundled. Each platform converts the lists conservatively and **skips any rule it can't represent exactly**:
   - iOS `FilterLists.swift`: compiles to a WebKit content-rule list (id `AtlasEasyList-v1`).
     - Max 140k rules, with allow rules last.
     - Only a safe regex subset: no `|` alternation, and no `()[]{}$|` inside patterns.
     - One bad CSS selector makes WebKit reject the whole list, so selectors are filtered strictly.
   - Android `Filters.kt` and Windows `Filters.cs` use the same compact on-disk format (`filters.txt`): `b`/`f`/`a` domain lines, `h site\tselectors`, `g selector` (max 6000 generic).
     - Network blocking is by host suffix.
     - Element hiding is injected CSS wrapped in `:is(...)`, so one bad selector doesn't break the rest.
     - On Windows, a `"*"` `WebResourceRequested` filter is added only when the big list is loaded; otherwise it filters only the built-in domains.
   - A blocked network's own website is never blocked from itself (first-party exemption).

## Per-platform architecture

### iOS / Mac (`ios/Atlas.swiftpm/`)
- `BrowserStore` (ObservableObject) owns everything:
  - tabs, tab groups (`groups`, `currentGroup`, `visibleTabs(isPrivate:)`), history, favorites, settings
  - content-rule lists and scripts added to the web view configuration
  - `atlas://` deep links (`search|new|private|open?url=`) via `handle(_:)`, used by the widget
- `BrowserTab` wraps one `WKWebView`:
  - KVO on scroll offset → `barsHidden`, so the address bar shrinks while scrolling
  - downloads go to `Downloads.shared`
  - link long-press preview (`LinkPreviewController`), `Haptics`
- `SaveSync` handles the snapshot and merge.
- `Downloads` saves files to `Documents/Downloads`, which appears in the Files app because `Atlas-Info.plist` sets `UIFileSharingEnabled` / `LSSupportsOpeningDocumentsInPlace`.
- `Atlas-Info.plist` also declares background audio mode (picture-in-picture and background play), the `atlas` URL scheme and the photo-library usage text.
- `ios/AtlasWidget/` is a WidgetKit extension: target `AtlasWidget`, bundle `com.ninebolt.atlas.widget`, embedded by `project.yml`.
- Bundle id `com.ninebolt.atlas`. The version is set in `project.yml`.

### Android (`android/app/src/main/java/com/ninebolt/atlas/`)
- `MainActivity.kt` is the whole UI, built in code. It handles:
  - tabs with `group`, and groups stored in prefs `"groups"` / `"group"`
  - `SwipeRefreshLayout`, a fling on the address bar to switch tabs, and a mini bar while scrolling (`autoHideBars`)
  - `WebViewCompat.addDocumentStartJavaScript` for page scripts, and `shouldInterceptRequest` for blocking
  - fullscreen video plus picture-in-picture in `onUserLeaveHint`
  - downloads via `DownloadManager`, plus a `blob:` saver JS bridge (`AtlasDownload`, only accepted within 60 s of a user-started download)
  - menus and screens for link preview, history, reader, groups and block lists
- Supporting files:
  - `History.kt`: JSON file, max 1000 entries, day-word search
  - `Look.kt`: wallpapers, including the animated `Live` drawable
  - `Vault.kt`: sync
  - `AtlasWidget.kt`: home-screen widget with the `SEARCH` / `NEW_TAB` actions
- `assets/migrate.html` is a one-time copy of the old web app's localStorage into the native app.
- `launchMode=singleTask`, `supportsPictureInPicture`.

### Windows (`windows/`)
- `Program.cs`:
  - Single instance: a `Mutex` plus a named pipe `AtlasBrowser-<user>`. A second launch forwards `url` / `new` / `private` / `focus` to `MainWindow.HandleCommand` and exits.
  - Taskbar jump list ("New tab" `--new`, "New private tab" `--private`), standing in for a widget.
  - `--selftest` is used by CI.
- `MainWindow.cs` (~2400 lines) is almost the entire UI (it's a `partial` class; `Features.cs` holds the reading list, most visited, tab search and bookmark import):
  - Tabs (`Tab.Group`, `Visible()`, `SwitchTab`, animated open and close), and suggestions (open tabs → favorites → history ranked by visits).
  - Page views: `CreateView` wires up each WebView2 (blocking, page scripts, downloads, link-preview context-menu items, the toolbar-hide message `atlas:bars:hide|show`).
  - Reader overlay, downloads popup, history panel on the home page, group menus, link-preview window.
  - Settings (`RenderSettings` with the `Row`/`Switch`/`Seg` helpers), auto-save (`Changed` → `Push`/`Pull`, `Snapshot`, `ApplyRemote`).
- **WebView2 is an HWND (airspace)**: WPF elements can't draw on top of a page. Overlays must hide the current `View` (as the reader does) or be a `Popup` / `Window` (suggestions, toasts, downloads, link preview). A popup isn't in the logical tree, so `DynamicResource` colors don't reach it; set colors explicitly there.
- `Store.cs`: `Settings` is serialized with `JavaScriptSerializer` (`Vault.Json`) to `%LOCALAPPDATA%\Atlas\settings.json`.
  - `Hist` entries are `[url, title, utcTicks, visits]`. Old entries have only 2 elements; use `Visits()` / `Visited()`.
  - `Session` entries are `[url, title, group]`.
- `Theme.cs`: wallpapers (`Sets`, `Paint`, the animated `PaintLive`) and color resources applied by `Apply`. The XAML styles are inline strings.
- Google sign-in pages get a Firefox user agent, because Google blocks embedded browsers.

### Web app (`app/`)
- All state is in localStorage under the `kite.` prefix (an old name; keep it).
- Sites open through a real `<a>` click. `open.html?u=` is a hop page, so iOS doesn't hand YouTube, TikTok and similar sites to their native apps.
- Also has backup files and backup codes (`ATLAS1:` + deflate + base64url), and a first-run setup.
- `app/sync.json` is written by the sync workflow; don't hand-edit it.
- `Atlas.mobileconfig` is the iPhone profile that adds the web app to the Home Screen. Rebuild it with `python3 tools/make_atlas_profile.py [URL]`.

## Working with the owner's folder

The owner keeps this repo on their computer at `~/Desktop/Atlas Browser`, and that's the folder they want sessions to use.

- **This Mac has no developer tools, and the owner doesn't want them.** Apple's Command Line Tools aren't installed, so `git`, `python3`, `make`, `clang` and similar commands pop up an "install developer tools" dialog. **Never run them here.** `gh`, `node`, `npm`, `dotnet` and `wrangler` aren't installed either. Use the built-in shell tools (`ls`, `cat`, `grep`, `sed`, `diff`, `sips`...) and Claude's file tools.
  - The folder is **not a git checkout** (no `.git`). It's a plain copy of the repo. Don't try to set one up.
  - So the `git push` / `gh` / `python3 tools/...` steps elsewhere in this file **don't work on this Mac**. To publish a change, the owner uploads the changed files on github.com (repo → **Add file → Upload files**, into the matching folder), or a cloud session pushes it. Every push to `main` still triggers the cloud builds.
  - **Checking the web app here**: there's no `node`, but macOS has its own JavaScript engine. Copy the `<script>` body of `app/index.html` into a scratch file, and run a file containing `new Function(readFile("app.js"))` with `/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc`. A syntax error prints; otherwise nothing does.
  - Claude's built-in browser pane **won't drive files inside this folder** (it refuses page tools on local project files). To click through a change, check the live site after the owner uploads it.

## Known issues (couldn't fix on this Mac)

Fix these from a cloud session or a computer with the tools. Remove each line once it's done.

- **DuckDuckGo site icons on Android and Windows** (`icons.duckduckgo.com/ip3/<host>.ico`) build fine in CI, but nobody has yet checked on a real phone or PC that the `.ico` files show up. If they don't decode, the app shows the first letter instead, so nothing breaks.
- **The Python tools can't run here**: `tools/blocklist.py` (built-in ad block list) and `tools/make_atlas_profile.py` (`Atlas.mobileconfig`). Changes to `tools/blocklist.txt` need a cloud session to regenerate the lists in all three apps.
- **Give results to the owner in the folder.** Anything made for them goes into the folder, and you tell them its exact path in plain words (e.g. "it's in Atlas Browser → downloads → Atlas-Windows.exe"). That includes notes, guides, exported files and fresh copies of the apps.
- **Fresh app downloads**: once CI has built them, put the latest builds in the folder's `downloads/` subfolder (it's already in `.gitignore`). `gh` isn't installed, so use `curl -L -o` with the public links: `https://github.com/Ninebolt-Studios/Wick-Browser/releases/download/<release>/<file>`, e.g. `atlas-latest/Wick.ipa`, `atlas-desktop/Wick-Windows.exe`, `atlas-desktop/Wick-Mac.dmg`, `atlas-android/Wick-Android.apk`.
- **When you finish, say what changed** in plain language, and list every file you changed or added with its path, so the owner knows exactly which files to upload to GitHub.

## Rules for working in this repo

- **Never ask for, accept or store passwords, API keys or tokens in chat or code.** The Cloudflare token lives only in the GitHub Actions secret `CLOUDFLARE_API_TOKEN`.
- **Cloudflare account**: only touch `wick`, `atlas`, `atlas-sync` and the `atlas-sync` D1 database. Don't touch the `washandrenew` D1 database or the `washandrenewlaundry` worker; they belong to someone else. Don't rename the account's `workers.dev` subdomain.
- Don't help with iOS "executors", anti-revoke tools or other ways around Apple's signing. The `.ipa` is installed normally with Sideloadly, which needs an Apple ID owned by someone **13 or older**. Don't suggest faking an age.
- Keep user-facing copy (website, settings text, release notes) in plain, friendly language for non-technical users. Describe features honestly: don't claim something works on a platform where it doesn't.
- Downloads are deliberately tiny (≈2 MB native, ≈0.2 MB Android, ~20 KB web app). Don't bundle large assets or filter lists into the apps.
