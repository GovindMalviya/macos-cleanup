#!/bin/bash
# Bundle-ID leftover detection — the technique Pearcleaner uses.
# READ ONLY. Appends orphan rows to $TSV.
#
# Folder-name matching misses most leftovers, because macOS files app data by
# bundle identifier (com.vendor.App), not by the app's display name. This reads
# every installed app's CFBundleIdentifier, then flags bundle-ID-shaped entries
# across the Library paths whose owning app is gone.

TSV=${TSV:-/tmp/macos-cleanup-candidates.tsv}
MINMB=${MINMB:-5}
IDS=$(mktemp)

# 1. every bundle ID currently installed
for a in /Applications/*.app /Applications/*/*.app /System/Applications/*.app \
         /System/Applications/Utilities/*.app "$HOME"/Applications/*.app; do
  [ -d "$a" ] || continue
  defaults read "$a/Contents/Info" CFBundleIdentifier 2>/dev/null
done | sort -u > "$IDS"

# Running processes count as installed too (menu-bar agents, helpers with no
# .app bundle of their own).
installed() {
  local id="$1"
  grep -qxF "$id" "$IDS" && return 0
  # a helper like com.foo.App.Helper belongs to com.foo.App
  local base
  while [ "${base:-$id}" != "${base:-$id}%.*" ]; do
    base="${id%.*}"; [ "$base" = "$id" ] && break
    grep -qxF "$base" "$IDS" && return 0
    id="$base"
  done
  return 1
}

for dir in "$HOME/Library/Containers" "$HOME/Library/Group Containers" \
           "$HOME/Library/HTTPStorages" "$HOME/Library/Saved Application State" \
           "$HOME/Library/Application Scripts" "$HOME/Library/Caches" \
           "$HOME/Library/Application Support" "$HOME/Library/Logs" \
           "$HOME/Library/WebKit" "$HOME/Library/Preferences"; do
  [ -d "$dir" ] || continue
  for e in "$dir"/*; do
    [ -e "$e" ] || continue
    n=$(basename "$e")
    # bundle-ID shaped only: at least vendor.tld.Name
    case "$n" in
      *.*.*) ;; *) continue ;;
    esac
    # Apple's own data is never an orphan
    case "$n" in com.apple.*|group.com.apple.*|.*) continue ;; esac
    # strip the suffixes macOS appends to these folders
    id="${n%.savedState}"; id="${id%.plist}"; id="${id#group.}"; id="${id#*.}"
    id="${n%.savedState}"; id="${id%.plist}"; id="${id#group.}"
    installed "$id" && continue
    pgrep -qf "$id" 2>/dev/null && continue
    s=$(du -sm "$e" 2>/dev/null | cut -f1); s=${s:-0}
    [ "$s" -lt "$MINMB" ] && continue
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
      "$s" "$e" "no app owns bundle ID $id" "orphan" "-" "$(
        m=$(stat -f %m "$e" 2>/dev/null); now=$(date +%s)
        [ -n "$m" ] && d=$(( (now-m)/86400 )) || d=0
        if [ "$d" -lt 60 ]; then echo "used ${d}d ago"
        elif [ "$d" -lt 365 ]; then echo "not used ${d}d"
        else echo "not used $((d/365))y+"; fi)" >> "$TSV"
  done
done
rm -f "$IDS"
