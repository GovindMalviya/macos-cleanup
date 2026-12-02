# Path catalog

Every location worth checking, with what it costs to get back.

**The question is never "is this a cache?" It is "what does restoring it cost?"**
Three tiers:

| Tier | Meaning | How to remove |
|---|---|---|
| **cache** | Rebuilds silently, next build is slower | Delete permanently |
| **orphan** | App is gone, data is dead weight | Trash (recoverable) |
| **ask** | You may still need it, or restoring is manual | Trash, never pre-checked |

## Build caches — free to delete

| Path | What |
|---|---|
| `~/Library/Caches/go-build` | Go build cache |
| `~/go/pkg/mod` | Go modules (`go mod download`) |
| `~/.npm/_cacache` | npm cache |
| `~/.cache/uv`, `~/Library/Caches/pip` | Python package caches |
| `~/.yarn/berry` | Yarn Berry cache |
| `~/.cargo/registry` | Rust crates |
| `~/.gradle/caches` | Gradle — often 5–20 GB on Android machines |
| `~/.m2/repository` | Maven |
| `~/Library/Caches/CocoaPods` | CocoaPods specs |
| `~/Library/Caches/org.swift.swiftpm` | Swift PM |
| `~/Library/Caches/JetBrains` | IntelliJ/PyCharm/GoLand caches |
| `~/Library/Caches/Homebrew` | Downloaded bottles (`brew cleanup`) |
| `~/Library/Caches/ccache` | C/C++ compile cache |

## Project build output — the biggest dev win

Usually larger than every system cache combined and almost always overlooked.

| Directory | Framework |
|---|---|
| `.next` | Next.js — routinely 300 MB–2 GB **per project** |
| `dist`, `build` | bundlers |
| `target` | Rust / Maven — Rust `target` hits several GB |
| `.turbo`, `.nuxt`, `.svelte-kit` | framework caches |
| `__pycache__`, `.pytest_cache` | Python |
| `node_modules` | **only when untouched 90+ days** |

Never delete `node_modules` in an active project. The 90-day rule is the guard.

## Browser binaries — a cache in name only

These live under `Caches/` but nothing re-downloads them automatically. Deleting
one silently breaks every tool that depends on it until someone runs the restore
command by hand.

| Path | Restore with |
|---|---|
| `~/Library/Caches/ms-playwright` | `npx playwright install` |
| `~/.cache/puppeteer` | `npx puppeteer browsers install chrome` |
| `~/Library/Caches/Cypress` | `npx cypress install` |

**This is not hypothetical.** During this skill's own development, deleting
`ms-playwright` (1 GB, labelled "cache, re-downloads browsers") broke the
gstack `browse` tool mid-session. The label was true and still misleading. That
failure is why the `restore` field exists.

## Xcode — huge on iOS machines

| Path | Tier | Notes |
|---|---|---|
| `~/Library/Developer/Xcode/DerivedData` | cache | Safe. Often 10 GB+. Usually the single biggest item on an iOS machine |
| `~/Library/Developer/Xcode/iOS DeviceSupport` | cache | Per-iOS-version symbols, rebuilt on device attach |
| `~/Library/Developer/CoreSimulator/Caches` | cache | Safe |
| `~/Library/Developer/Xcode/Archives` | **ask** | **The binaries you shipped, plus dSYMs.** Without them you cannot symbolicate crash reports from released builds. Gone means gone. |

Since macOS Sequoia, **simulator runtimes live outside the Xcode bundle** as disk
images, so old iOS 15/16 runtimes survive every Xcode upgrade and pile up:

```
~/Library/Developer/CoreSimulator/Volumes
/Library/Developer/CoreSimulator/Images
```

Use Apple's own tooling rather than deleting these by hand:

```
xcrun simctl delete unavailable
```

```
xcrun simctl runtime list
```

```
xcrun simctl runtime delete <build>
```

Also present on device-testing machines: `watchOS DeviceSupport` and
`tvOS DeviceSupport` alongside the iOS one. A never-cleaned iOS machine
commonly gives back 20–60 GB, sometimes over 100 GB.

## Irreplaceable — never auto-check

| Path | Why |
|---|---|
| `~/Library/Application Support/MobileSync/Backup` | iPhone/iPad backups. Often 20–60 GB. If the device is lost or wiped, this is the only copy. |
| `~/Library/Developer/Xcode/Archives` | See above |
| Any database data directory | Ask what is in it, offer a dump first |

## Shared stores — deleting breaks existing installs

| Path | Breakage |
|---|---|
| `~/Library/pnpm/store` | pnpm hard-links `node_modules` into this store. Removing it leaves every existing `node_modules` pointing at nothing. Recover with `pnpm install -r`. |
| `~/.cargo/registry` | Only a rebuild cost, but a slow one offline |

## Orphaned app data — match by bundle ID, not by name

macOS files app data under the **bundle identifier** (`com.vendor.App`), not the
display name. Name matching therefore misses most leftovers. This is how
Pearcleaner works, and `scripts/orphans.sh` implements the same idea:

1. Read `CFBundleIdentifier` from every installed app's `Info.plist`
2. Walk the Library paths for bundle-ID-shaped entries
3. Flag any whose owning app is neither installed nor running
4. Treat `com.vendor.App.Helper` as owned by `com.vendor.App`
5. Skip `com.apple.*` entirely

```
defaults read /Applications/Foo.app/Contents/Info CFBundleIdentifier
```

On a long-lived machine this typically finds 100–250 entries. Individually tiny,
collectively a few hundred MB, and they are the "old leftovers" people mean.
The picker aggregates them into one row backed by a manifest.

Paths to walk:

```
~/Library/Containers            ~/Library/Group Containers
~/Library/HTTPStorages          ~/Library/Saved Application State
~/Library/Application Scripts   ~/Library/Application Support
~/Library/Caches                ~/Library/Logs
~/Library/WebKit                ~/Library/Preferences
```

Also check:
- `~/Library/Containers/<bundle-id>` — TCC-protected, Finder only
- `~/Library/HTTPStorages`, `~/Library/Preferences/*.plist`
- `~/Library/LaunchAgents` — autostart entries for apps long gone
- `~/Library/Saved Application State`

## Electron apps — bigger than people expect

Slack, Discord, Teams, VS Code, Notion each keep a Chromium profile:

```
~/Library/Application Support/<App>/Cache
~/Library/Application Support/<App>/Code Cache
~/Library/Application Support/<App>/GPUCache
~/Library/Application Support/<App>/Service Worker/CacheStorage
```

Safe to delete while the app is quit. Logins survive — they live in
`Local Storage` and `Cookies`, not `Cache`.

## Containers

Prefer the tool's own pruning over `rm -rf`:

```
docker system prune -a --volumes
```

```
orb delete <machine>
```

Never delete `~/OrbStack` or `~/.docker` by hand while the app is installed —
that is the VM image holding every container, image and volume.

## System-owned — leave alone

| Path | Why |
|---|---|
| `/private/var/vm` | Swap and sleepimage. macOS recreates them instantly. |
| `/private/var/db` | System databases |
| `/System`, `/Library/Apple` | SIP-protected |
| `~/Library/Metadata/CoreSpotlight` | Delete and Spotlight reindexes for hours |

APFS local snapshots do belong on the list, but via the supported command:

```
tmutil listlocalsnapshots /
```

```
tmutil deletelocalsnapshots <date>
```

## Things that look big but are not yours

- **iCloud-optimized files** are counted at full size while only a stub is local.
  Deleting them frees nothing and may pull them down again on re-sync.
- **Purgeable space** is already counted as free by `df`. Chasing it is wasted work.
- **`com.apple.wallpaper`** can be several GB of aerial screensavers. System-owned.

## Quick wins, in order of yield

1. Project build output (`.next`, `target`, `dist`) — usually the single largest pile
2. Xcode `DerivedData` + `iOS DeviceSupport` on any iOS machine
3. `~/.gradle/caches` on any Android machine
4. Orphaned app data from uninstalled apps
5. `docker system prune -a`
6. Language package caches
7. iOS device backups — **only after asking**

## Unused packages — `scripts/packages.sh`

Every manager hides installs from the others. Check all of them:

| Manager | Listed with | Removed with |
|---|---|---|
| Homebrew orphans | `brew autoremove -n` | `brew autoremove` |
| Homebrew formulae | `brew leaves --installed-on-request` | `brew uninstall NAME` |
| Homebrew casks | `brew info --cask --installed --json=v2` | `brew uninstall --cask NAME` |
| npm globals | each `lib/node_modules` under brew, mise, nvm | `npm rm -g --prefix PREFIX NAME` |
| uv / pipx | `uv tool list`, `pipx list --short` | `uv tool uninstall`, `pipx uninstall` |
| cargo | `cargo install --list` | `cargo uninstall NAME` |
| mise runtimes | `mise ls` rows with no config source | `mise uninstall TOOL@VER` |

Usage evidence, any one hit keeps it:
- a command name in shell history **or** shell rc files (fzf, zoxide are wired in, never typed)
- brew: Cellar folder born < 90 days ago. **Not** binary atime — upgrades and
  bulk scans bump every brew binary's atime at once, so it lies.
- casks: Spotlight `kMDItemLastUsedDate` on the .app < 90 days

Libraries with no commands are never offered: something else links them.

## Other big piles

| Path | Tier | Notes |
|---|---|---|
| `~/.android/avd` | ask | Emulators; their app data is lost |
| `~/Library/Android/sdk/system-images` | ask | Re-download in Android Studio |
| `~/.cache/huggingface` | ask | Shared by every HF tool; slow re-download |
| `~/.ollama/models` | ask | `ollama pull` each model again |
| `~/.rustup/toolchains` | ask | `rustup toolchain install stable` |
| `/Applications/Install macOS*.app` | ask | ~13 GB, re-download from App Store |
| `~/Downloads/*.dmg/.pkg/.iso/.zip` 90+ days | ask | Trashed, not deleted |
| `~/Library/Caches/*.ShipIt` | orphan | Old auto-updater payloads |
| `~/Library/Caches/{Yarn,pnpm,node-gyp,typescript}` | cache | |
| `~/.gradle/wrapper/dists` | cache | |

Apple caches that look orphaned but are not: `GeoServices`, `CloudKit`,
`FamilyCircle`, `PassKit`, `SiriTTS`. The orphan sweep skips them.
