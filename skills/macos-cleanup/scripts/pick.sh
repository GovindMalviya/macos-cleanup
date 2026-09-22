#!/bin/bash
# Native macOS multi-select picker for cleanup candidates.
# Finds candidates, shows a real GUI list, writes chosen paths to a file.
# Deletes NOTHING. Output: /tmp/macos-cleanup-selected.txt

OUT=/tmp/macos-cleanup-selected.txt
TSV=/tmp/macos-cleanup-candidates.tsv
DIR="$(cd "$(dirname "$0")" && pwd)"

# Reuse a scan from the last 10 minutes. Claude runs candidates.sh itself to read
# and reason over the rows before opening the window; without this the du pass
# would run twice for one cleanup. --rescan forces a fresh pass.
if [ "$1" = "--rescan" ] || [ -z "$(find "$TSV" -mmin -10 2>/dev/null)" ]; then
  echo "Scanning for candidates..." >&2
  TSV="$TSV" bash "$DIR/candidates.sh"
  [ "$1" = "--rescan" ] && shift
else
  echo "Reusing scan from the last 10 minutes ($TSV). --rescan to force." >&2
fi

[ ! -s "$TSV" ] && { echo "Nothing found over 20 MB." >&2; exit 0; }

# --list prints candidates and exits (for SSH, or to preview without the GUI)
if [ "$1" = "--list" ]; then
  awk -F'\t' -v home="$HOME" '{
    p=$2; sub(home,"~",p);
    printf "%6s MB  [%-6s] %-50s %s\n", $1, $4, substr(p,1,50), $3
  }' "$TSV"
  awk -F'\t' '{t+=$1} END {printf "\ntotal: %.1f GB across %d items\n", t/1024, NR}' "$TSV"
  exit 0
fi

# --- native macOS app window (default) ---
# Real checkboxes in a real Cocoa window. Compiled once, then cached.
DIR="$(cd "$(dirname "$0")" && pwd)"
BIN="$DIR/.build/picker"
if [ "$1" != "--web" ] && [ "$1" != "--native" ] && command -v swiftc >/dev/null 2>&1; then
  if [ ! -x "$BIN" ] || [ "$DIR/Picker.swift" -nt "$BIN" ]; then
    echo "Building the picker (one time, ~15s)..." >&2
    mkdir -p "$DIR/.build"
    swiftc -O -o "$BIN" "$DIR/Picker.swift" 2>&1 | head -20 >&2
  fi
  if [ -x "$BIN" ]; then
    "$BIN"
    [ -s "$OUT" ] && { echo "Selected $(wc -l < "$OUT" | tr -d ' ') item(s) -> $OUT" >&2; cat "$OUT"; } \
                  || echo "Cancelled - nothing selected." >&2
    exit 0
  fi
  echo "Swift build failed; falling back to the browser picker." >&2
fi

# --- browser checkbox GUI (--web, or no swiftc) ---
if [ "$1" != "--native" ]; then
  exec python3 "$DIR/pick-web.py"
fi

# --- native dialog (--native): cmd-click multi-select, no checkboxes ---
# --- build the GUI list, biggest first ---
LIST=""
while IFS=$'\t' read -r s p why; do
  if [ "$s" -ge 1024 ]; then human="$(echo "scale=1; $s/1024" | bc) GB"
  else human="${s} MB"; fi
  short="${p/#$HOME/~}"
  row="$(printf '%-9s  %s  —  %s' "$human" "$short" "$why")"
  LIST="$LIST, \"$row\""
done < <(sort -rn "$TSV")
LIST="${LIST#, }"

TOTAL=$(awk -F'\t' '{t+=$1} END {printf "%.1f", t/1024}' "$TSV")
COUNT=$(wc -l < "$TSV" | tr -d ' ')

# --- native multi-select dialog ---
# Built to a temp file so no apostrophe or quote confuses bash parsing.
AS=$(mktemp /tmp/cleanup-XXXXXX.applescript)
{
  echo "set theList to {$LIST}"
  echo 'set chosen to choose from list theList with title "macOS Cleanup" with prompt "Select what to remove. Cmd-click for multiple, Shift-click for a range." OK button name "Remove selected" cancel button name "Cancel" with multiple selections allowed and empty selection allowed'
  echo 'if chosen is false then'
  echo '  return "CANCELLED"'
  echo 'end if'
  echo 'set out to ""'
  echo 'repeat with c in chosen'
  echo '  set out to out & (c as text) & linefeed'
  echo 'end repeat'
  echo 'return out'
} > "$AS"
SEL=$(osascript "$AS"); rm -f "$AS"

if [ "$SEL" = "CANCELLED" ] || [ -z "$SEL" ]; then
  echo "Cancelled — nothing selected." >&2
  : > "$OUT"; exit 0
fi

# --- map the chosen rows back to real paths ---
: > "$OUT"
while IFS= read -r row; do
  [ -z "$row" ] && continue
  # second column of the row is the ~-shortened path
  # strip the size prefix and the trailing reason; trim spaces WITHOUT xargs,
  # which would mangle paths containing spaces.
  short=$(echo "$row" | awk -F'  —  ' '{print $1}' \
            | sed -e 's/^[0-9.]* [MG]B *//' -e 's/[[:space:]]*$//')
  echo "${short/#\~/$HOME}" >> "$OUT"
done <<< "$SEL"

echo "Selected $(wc -l < "$OUT" | tr -d ' ') item(s) -> $OUT" >&2
cat "$OUT"
