#!/bin/bash
# Candidate detection. READ ONLY — writes a TSV, deletes nothing.
# Fields: size_mb <TAB> path <TAB> why <TAB> class <TAB> restore <TAB> lastused
#
# class decides how clean.sh removes it:
#   cache  - regenerates by itself. Deleted permanently, space freed now.
#   orphan - app is gone. Moved to Trash so it is recoverable.
#   ask    - you may still need it. Unchecked by default, moved to Trash.
#
# restore is the command that brings it back, or "-" if it is automatic.
# This field exists because "it is only a cache" is not always true: deleting
# ~/Library/Caches/ms-playwright is a 1 GB re-download that breaks every
# Playwright-based tool until someone runs `npx playwright install`.

TSV=${TSV:-/tmp/macos-cleanup-candidates.tsv}
MINMB=${MINMB:-20}
: > "$TSV"
mb() { du -sm "$1" 2>/dev/null | cut -f1; }

# How long since anything inside changed. This is the "are you still using it?"
# signal the user sees per row, rather than a generic category label.
lastused() {
  local p="$1" m now days
  m=$(stat -f %m "$p" 2>/dev/null) || { echo "unknown"; return; }
  now=$(date +%s); days=$(( (now - m) / 86400 ))
  if   [ "$days" -le 0 ];  then echo "used today"
  elif [ "$days" -eq 1 ];  then echo "used yesterday"
  elif [ "$days" -lt 14 ]; then echo "used ${days}d ago"
  elif [ "$days" -lt 60 ]; then echo "used $((days/7))w ago"
  elif [ "$days" -lt 365 ];then echo "not used ${days}d"
  else echo "not used $((days/365))y+"
  fi
}

add() { # add <path> <why> <class> [restore]
  local p="$1" why="$2" cls="$3" res="${4:--}" s
  [ -e "$p" ] || return
  # first label wins: the orphan sweep must not re-add a known cache
  awk -F'\t' -v p="$p" '$2==p{f=1} END{exit !f}' "$TSV" && return
  s=$(mb "$p"); [ -z "$s" ] && return; [ "$s" -lt "$MINMB" ] && return
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$s" "$p" "$why" "$cls" "$res" "$(lastused "$p")" >> "$TSV"
}

# ---------- 1. build caches: rebuild themselves, free to delete ----------
add ~/Library/Caches/go-build      "Go build cache"            cache
add ~/go/pkg/mod                   "Go module cache"           cache
add ~/.npm/_cacache                "npm cache"                 cache
add ~/.cache/uv                    "uv cache"                  cache
add ~/.yarn/berry                  "Yarn Berry cache"          cache
add ~/Library/Caches/pip           "pip cache"                 cache
add ~/.cache/pip                   "pip cache"                 cache
add ~/Library/Caches/Homebrew      "Homebrew downloads"        cache
add ~/Library/Caches/org.swift.swiftpm "Swift Package Manager cache" cache
add ~/Library/Caches/ccache        "ccache"                    cache
add ~/.cargo/registry              "Rust crate registry"       cache
add ~/.gradle/caches               "Gradle cache"              cache
add ~/.m2/repository               "Maven repository"          cache
add ~/Library/Caches/CocoaPods     "CocoaPods cache"           cache
add ~/.cache/mongodb-binaries      "mongodb-memory-server binaries" cache
add ~/Library/Caches/JetBrains     "JetBrains IDE caches"      cache
add ~/Library/Caches/deno          "Deno cache"                cache
add ~/.bun/install/cache           "Bun install cache"         cache

# ---------- 2. browser binaries: a cache in name only ----------
# These are multi-hundred-MB browser installs. Nothing re-downloads them
# automatically; tooling just breaks until you run the restore command.
add ~/Library/Caches/ms-playwright "Playwright browsers - BREAKS Playwright tools until reinstalled" ask "npx playwright install"
add ~/Library/Caches/ms-playwright-go "Playwright Go browsers" ask "npx playwright install"
add ~/.cache/puppeteer             "Puppeteer Chromium"        ask "npx puppeteer browsers install chrome"
add ~/Library/Caches/Cypress       "Cypress binaries"          ask "npx cypress install"
add ~/.cache/selenium              "Selenium drivers"          ask "-"

# ---------- 3. Xcode ----------
add ~/Library/Developer/Xcode/DerivedData "Xcode build cache" cache
add ~/Library/Developer/Xcode/iOS\ DeviceSupport "debug symbols, re-made when you attach a device" cache
add ~/Library/Developer/Xcode/watchOS\ DeviceSupport "watchOS debug symbols" cache
add ~/Library/Developer/Xcode/tvOS\ DeviceSupport "tvOS debug symbols" cache
# Since macOS Sequoia, simulator runtimes live here as disk images and survive
# Xcode upgrades, so old iOS 15/16 runtimes linger for years.
add ~/Library/Developer/CoreSimulator/Volumes "old simulator runtimes" ask "xcrun simctl runtime delete"
add /Library/Developer/CoreSimulator/Images "system simulator images" ask "xcrun simctl runtime delete"
add ~/Library/Developer/CoreSimulator/Caches "Simulator caches" cache
# Archives hold the exact binaries you shipped, plus dSYMs for symbolicating
# real crash reports. Losing them is permanent.
add ~/Library/Developer/Xcode/Archives "SHIPPED app archives + crash symbols" ask "-"

# ---------- 4. irreplaceable: never auto-check ----------
add ~/Library/Application\ Support/MobileSync/Backup "iPhone/iPad BACKUPS - not recoverable" ask "-"
add ~/Library/iTunes/iPhone\ Software\ Updates "iOS installer files" ask "re-downloads from Apple"

# ---------- 5. shared package stores (deleting breaks existing installs) ----------
# pnpm hard-links node_modules into this store. Removing it leaves every
# existing node_modules pointing at nothing until a fresh install.
add ~/Library/pnpm/store "pnpm store - breaks existing node_modules" ask "pnpm install -r"

# ---------- 6. orphaned app data ----------
for d in ~/Library/Application\ Support/* ~/Library/Caches/*; do
  [ -d "$d" ] || continue
  n=$(basename "$d")
  case "$n" in
    com.apple.*|Apple*|CrashReporter|Caches|Google|Firefox|MobileSync|\
CloudDocs|AddressBook|CallHistory*|Knowledge|SyncServices|icdd|Dock|\
iCloud*|Safari*|Notes|Stickies|Screen*|Homebrew|ms-playwright*|pip|\
CocoaPods|JetBrains|go-build|deno|Cypress|org.swift.swiftpm|ccache|\
Yarn|pnpm|node-gyp|typescript|GeoServices|familycircled|FamilyCircle|\
CloudKit|PassKit|SiriTTS|Metadata|ColorSync|FileProvider|AddressBook) continue ;;
  esac
  ls -d /Applications/"$n"*.app ~/Applications/"$n"*.app >/dev/null 2>&1 && continue
  pgrep -iq "$n" 2>/dev/null && continue
  add "$d" "no matching app installed" orphan
done

# ---------- 7. tools installed by curl, whose app is gone ----------
for d in ~/.lmstudio ~/.grok ~/.feynman ~/.codeium ~/.codex ~/.antigravity \
         ~/.antigravity-ide ~/flutter ~/.nvm ~/.asdf ~/.deno ~/.volta; do
  add "$d" "curl-installed tool" orphan
done

# ---------- 8. VM images, only when the app is actually gone ----------
[ -d /Applications/OrbStack.app ] || add ~/OrbStack "OrbStack VM data" orphan
[ -d /Applications/Docker.app ]   || add ~/Library/Containers/com.docker.docker "Docker Desktop leftover" orphan
[ -d /Applications/Podman\ Desktop.app ] || add ~/.local/share/containers "podman VM image" orphan

# ---------- 9. project build artifacts (the biggest dev win) ----------
# Regenerable output, not source. node_modules is age-gated: an active project
# gets left alone.
CODE=${CODE_DIR:-$HOME/code}
if [ -d "$CODE" ]; then
  for n in .next dist .turbo .nuxt .svelte-kit target __pycache__; do
    while IFS= read -r d; do
      add "$d" "build output, regenerates" cache
    done < <(find "$CODE" -maxdepth 4 -type d -name "$n" -prune 2>/dev/null)
  done
  # Only node_modules nobody has touched in 90 days.
  while IFS= read -r d; do
    add "$d" "node_modules, untouched 90+ days" ask "npm install"
  done < <(find "$CODE" -maxdepth 4 -type d -name node_modules -mtime +90 -prune 2>/dev/null)
fi

# ---------- 10. logs and thumbnails ----------
add ~/Library/Logs "app logs" cache
add ~/Library/Caches/com.apple.QuickLook.thumbnailcache "QuickLook thumbnails" cache

# ---------- 11. bundle-ID leftovers (the Pearcleaner technique) ----------
# macOS files app data by bundle identifier, not display name, so name matching
# misses most of it. These are individually tiny and collectively many, so they
# are offered as ONE row backed by a manifest rather than hundreds of rows.
MANIFEST=/tmp/macos-cleanup-orphan-manifest.txt
OTSV=$(mktemp)
TSV="$OTSV" MINMB=0 bash "$(dirname "$0")/orphans.sh" 2>/dev/null
if [ -s "$OTSV" ]; then
  cut -f2 "$OTSV" > "$MANIFEST"
  n=$(wc -l < "$MANIFEST" | tr -d " ")
  tot=$(awk -F"\t" "{t+=\$1} END{print int(t)}" "$OTSV")
  apps=$(sed "s|.*/||" "$MANIFEST" | cut -d. -f1-3 | sort -u | wc -l | tr -d " ")
  if [ "${tot:-0}" -ge 1 ]; then
    printf "%s\t%s\t%s\t%s\t%s\t%s\n" \
      "$tot" "$MANIFEST" "$n leftover files from $apps uninstalled apps" \
      "manifest" "-" "apps are gone" >> "$TSV"
  fi
fi
rm -f "$OTSV"

# ---------- 12. more package caches ----------
add ~/Library/Caches/Yarn          "Yarn v1 cache"             cache
add ~/Library/Caches/pnpm          "pnpm metadata cache"       cache
add ~/Library/Caches/node-gyp      "node-gyp headers"          cache
add ~/Library/Caches/typescript    "TypeScript type cache"     cache
add ~/.cache/pre-commit            "pre-commit hook envs"      cache
add ~/.gradle/wrapper/dists        "Gradle distributions"      cache
add ~/.android/cache               "Android SDK cache"         cache
add ~/.pnpm-store                  "pnpm store (old location) - breaks existing node_modules" ask "pnpm install -r"

# ---------- 13. Electron/Chromium app caches (Slack, Discord, VS Code...) ----------
# Logins live in Local Storage/Cookies, not here. Skipped while the app runs.
for d in ~/Library/Application\ Support/*/Cache ~/Library/Application\ Support/*/Code\ Cache \
         ~/Library/Application\ Support/*/GPUCache \
         ~/Library/Application\ Support/*/Service\ Worker/CacheStorage; do
  [ -d "$d" ] || continue
  app=${d#"$HOME/Library/Application Support/"}; app=${app%%/*}
  pgrep -iqf "$app" 2>/dev/null && continue
  add "$d" "$app browser cache (app is quit)" cache
done

# ---------- 14. AI models and emulators: big, re-download is slow ----------
add ~/.cache/huggingface           "Hugging Face models/datasets - re-downloads on use" ask "re-downloads on next use"
add ~/.ollama/models               "Ollama models"             ask "ollama pull again for each model"
add ~/.android/avd                 "Android emulators (their data is lost)" ask "recreate in Android Studio"
add ~/Library/Android/sdk/system-images "Android emulator images" ask "sdkmanager in Android Studio"
add ~/.rustup/toolchains           "Rust toolchains (all of them)" ask "rustup toolchain install stable"

# ---------- 15. installers nobody needs once installed ----------
for a in /Applications/Install\ macOS*.app; do
  add "$a" "macOS installer app" ask "re-download from the App Store"
done
# Old .dmg/.pkg/.iso/.zip in Downloads, untouched 90+ days. Trash, not delete.
while IFS= read -r f; do
  add "$f" "old installer/archive in Downloads" ask "-"
done < <(find ~/Downloads -maxdepth 2 -type f \( -name '*.dmg' -o -name '*.pkg' \
           -o -name '*.iso' -o -name '*.zip' -o -name '*.xip' \) -mtime +90 2>/dev/null)

# ---------- 16. unused packages: brew, casks, npm globals, uv, pipx, cargo, mise ----------
TSV="$TSV" bash "$(dirname "$0")/packages.sh" 2>/dev/null

sort -rn -o "$TSV" "$TSV"
