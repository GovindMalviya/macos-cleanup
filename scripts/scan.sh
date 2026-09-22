#!/bin/bash
# macOS cleanup scan — READ ONLY. Deletes nothing.
# Every section is independent; failures are silent so one bad path
# never aborts the pass.

sec() { printf '\n\n======== %s ========\n' "$1"; }
mb()  { du -sm "$1" 2>/dev/null | cut -f1; }
# Print "<size>M  <path>" for a path that exists, "DEAD  <path>" if not.
size_or_dead() {
  if [ -e "$1" ]; then printf '%8sM  %s\n' "$(mb "$1")" "$1"
  else printf '%9s  %s\n' "DEAD" "$1"; fi
}

echo "macOS cleanup scan — $(date '+%Y-%m-%d %H:%M')"
echo "host: $(scutil --get ComputerName 2>/dev/null)  macOS: $(sw_vers -productVersion 2>/dev/null)"

sec "1. BASELINE"
df -H / | tail -1
echo "RAM: $(( $(sysctl -n hw.memsize) / 1073741824 )) GB"
sysctl -n vm.swapusage
echo "APFS local snapshots (a classic hidden space eater):"
tmutil listlocalsnapshots / 2>/dev/null | tail -n +2 | head || echo "  none"

sec "2. ORPHANED PROCESSES (binary deleted, process still running)"
# A deleted binary keeps running and keeps burning CPU. lsof shows the open
# 'txt' handle pointing at a path that no longer exists.
lsof -n 2>/dev/null | awk '$4=="txt" && /\(deleted\)/ {print $1, $2, $NF}' | sort -u | head -20
echo "(top CPU right now:)"
ps -Ao pcpu,pmem,comm -r 2>/dev/null | head -8

sec "3. HOMEBREW"
echo "-- installed on purpose (not dependencies) --"
brew leaves --installed-on-request 2>/dev/null | tr '\n' ' '; echo
echo "-- casks --"
brew list --cask 2>/dev/null | tr '\n' ' '; echo
echo "-- RUNNING SERVICES (these cost RAM, not just disk) --"
brew services list 2>/dev/null | grep -v none
echo "-- size of each leaf --"
for f in $(brew leaves --installed-on-request 2>/dev/null); do
  d="$(brew --cellar 2>/dev/null)/$f"
  [ -d "$d" ] && printf '%6sM  %s\n' "$(mb "$d")" "$f"
done | sort -rn
echo "-- reclaimable by cleanup --"
brew cleanup -n 2>/dev/null | tail -3

sec "4. NPM GLOBALS (check EVERY prefix, not just the active one)"
for p in "$(npm prefix -g 2>/dev/null)" /opt/homebrew /usr/local; do
  [ -d "$p/lib/node_modules" ] || continue
  echo "-- prefix: $p --"
  for d in "$p"/lib/node_modules/* "$p"/lib/node_modules/@*/*; do
    [ -d "$d" ] && [ "$(basename "$d")" != "@*" ] && printf '%6sM  %s\n' "$(mb "$d")" "$(basename "$d")"
  done 2>/dev/null | sort -rn | head -20
done

sec "5. OTHER PACKAGE MANAGERS (invisible to brew and npm)"
for d in ~/.cargo ~/.rustup ~/go/pkg ~/go/bin ~/.gem ~/.rbenv ~/.pyenv \
         ~/.nvm ~/.bun ~/.deno ~/.volta ~/Library/pnpm ~/.yarn \
         ~/.local/share/uv ~/.local/bin ~/.local/pipx /opt/pipx; do
  [ -e "$d" ] && printf '%8sM  %s\n' "$(mb "$d")" "$d"
done | sort -rn
echo "-- uv tools --";  uv tool list 2>/dev/null | grep -v '^-' || echo "  (none)"
echo "-- pipx apps --"; pipx list --short 2>/dev/null || echo "  (none)"

sec "6. .PKG INSTALLERS (this is what brew/npm cannot see)"
echo "Receipts for software installed by Apple installer packages:"
pkgutil --pkgs 2>/dev/null | grep -viE "^com\.apple\." | sort
echo "-- their usual homes --"
for d in /usr/local/go /usr/local/aws-cli /usr/local/podman /opt/podman \
         /Library/Frameworks/Python.framework /Library/Frameworks/Mono.framework; do
  [ -e "$d" ] && printf '%8sM  %s\n' "$(mb "$d")" "$d"
done

sec "7. CURL INSTALLERS (no registry — found by their traces)"
echo "-- PATH lines injected into shell config (highest yield) --"
grep -nE '^\s*export PATH|^\s*PATH=' ~/.zshrc ~/.zprofile ~/.bash_profile ~/.profile 2>/dev/null
echo
echo "-- curl|sh commands in shell history --"
grep -aE 'curl.*\|.*(sh|bash)|wget.*\|.*(sh|bash)' ~/.zsh_history 2>/dev/null \
  | sed 's/^:[0-9]*:[0-9]*;//' | sort -u | head -20
echo
echo "-- do those PATH targets still exist? --"
grep -hoE '(/Users/[^:"]+|\$HOME/[^:"]+)' ~/.zshrc ~/.zprofile ~/.bash_profile 2>/dev/null \
  | sed "s|\$HOME|$HOME|" | sed 's|/bin$||' | sort -u | while read -r d; do
      [ -n "$d" ] && size_or_dead "$d"
    done

sec "8. ORPHANED APP DATA (app is gone, its data is not)"
# The highest-value heuristic in this whole scan.
for d in ~/Library/Application\ Support/*; do
  [ -d "$d" ] || continue
  n=$(basename "$d"); s=$(mb "$d"); [ "${s:-0}" -lt 50 ] && continue
  # Skip Apple's own data and generic shared folders — these are never "orphaned apps".
  case "$n" in
    com.apple.*|Apple*|CrashReporter|Caches|Google|Firefox|MobileSync|CloudDocs|AddressBook|CallHistory*|Knowledge|SyncServices|icdd|Dock|iCloud*|Safari*|Notes|Stickies|Screen*) continue ;;
  esac
  # Consider it orphaned only if no app and no process matches the name.
  if ! ls -d /Applications/"$n"*.app ~/Applications/"$n"*.app >/dev/null 2>&1 \
     && ! pgrep -i -q "$n" 2>/dev/null; then
    printf '%8sM  %s   <-- no matching app\n' "$s" "$n"
  fi
done | sort -rn | head -25

sec "9. CACHES (all regenerable — safe to clear)"
for d in ~/Library/Caches ~/.cache ~/Library/Developer/Xcode/DerivedData \
         ~/Library/Developer/CoreSimulator ~/Library/Containers/com.docker.docker; do
  [ -e "$d" ] && printf '%8sM  %s\n' "$(mb "$d")" "$d"
done
echo "-- biggest individual caches --"
du -sm ~/Library/Caches/* ~/.cache/* 2>/dev/null | sort -rn | head -12

sec "10. BROKEN SYMLINKS IN PATH DIRS"
# NOTE: plain loop, not `find -exec test`. rtk intercepts find and rejects
# compound predicates.
for dir in /usr/local/bin /opt/homebrew/bin ~/.local/bin ~/bin; do
  [ -d "$dir" ] || continue
  for f in "$dir"/*; do
    [ -L "$f" ] && [ ! -e "$f" ] && echo "BROKEN: $f -> $(readlink "$f")"
  done 2>/dev/null
done

sec "11. LAUNCH AGENTS AND DAEMONS (autostart leftovers)"
for d in ~/Library/LaunchAgents /Library/LaunchAgents /Library/LaunchDaemons \
         /Library/PrivilegedHelperTools; do
  [ -d "$d" ] && { echo "-- $d --"; ls "$d" 2>/dev/null | head -20; }
done

sec "12. BIGGEST DIRECTORIES IN HOME"
du -sm ~/* 2>/dev/null | sort -rn | head -15
echo "-- note: du silently skips TCC-protected dirs, so this may not sum --"

sec "DONE"
echo "Read this top to bottom. Nothing was deleted."
echo "Next: classify each candidate, prove usage, then present ONE confirmation table."
