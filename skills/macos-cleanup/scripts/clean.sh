#!/bin/bash
# Removes exactly what was selected. Nothing else.
#
# How each item goes depends on its class:
#   cache  -> deleted permanently. It rebuilds itself, and the space is freed now.
#   others -> moved to the Trash via Finder, so you can put it back.
#
# Routing through Finder also gets past TCC on ~/Library/Containers and friends,
# which refuse rm even under sudo.
#
#   --permanent   delete everything outright (frees space immediately)
#   --dry-run     print what would happen, touch nothing

SEL=${SEL:-/tmp/macos-cleanup-selected.txt}
TSV=${TSV:-/tmp/macos-cleanup-candidates.tsv}
MODE=normal
for a in "$@"; do
  case "$a" in
    --permanent) MODE=permanent ;;
    --dry-run)   MODE=dry ;;
    /*)          SEL="$a" ;;
  esac
done

[ -s "$SEL" ] || { echo "Nothing selected. Run pick.sh first."; exit 0; }

classof() { awk -F'\t' -v p="$1" '$2==p{print $4; exit}' "$TSV" 2>/dev/null; }
restoreof() { awk -F'\t' -v p="$1" '$2==p{print $5; exit}' "$TSV" 2>/dev/null; }

trash() { # move to Trash via Finder; Finder is exempt from TCC
  osascript -e "tell application \"Finder\" to delete POSIX file \"$1\"" >/dev/null 2>&1
}

before=$(df -m / | awk 'NR==2{print $4}')
echo "Before: $(df -H / | awk 'NR==2{print $4}') free"
[ "$MODE" = dry ] && echo "(dry run - nothing will be touched)"
echo

trashed=0; deleted=0; trashed_mb=0; freed_mb=0
declare -a blocked=(); declare -a restores=()

while IFS= read -r p; do
  [ -z "$p" ] && continue

  # Package rows ("manager:name") go through the manager's own uninstall,
  # never rm. Not recoverable from the Trash, so the restore line is kept.
  if [[ "$p" =~ ^(brew|cask|npm|uv|pipx|cargo|mise): ]]; then
    kind=${p%%:*}; name=${p#*:}
    case "$kind" in
      brew)  [ "$name" = autoremove ] && cmd=(brew autoremove) \
                                      || cmd=(brew uninstall "$name") ;;
      cask)  cmd=(brew uninstall --cask "$name") ;;
      npm)   cmd=(npm rm -g --prefix "${name%%:*}" "${name#*:}") ;;
      uv)    cmd=(uv tool uninstall "$name") ;;
      pipx)  cmd=(pipx uninstall "$name") ;;
      cargo) cmd=(cargo uninstall "$name") ;;
      mise)  cmd=(mise uninstall "$name") ;;
    esac
    res=$(restoreof "$p")
    if [ "$MODE" = dry ]; then echo "would RUN      ${cmd[*]}"; continue; fi
    if "${cmd[@]}" >/dev/null 2>&1; then
      echo "removed  $p   (${cmd[*]})"; deleted=$((deleted+1))
      [ -n "$res" ] && [ "$res" != "-" ] && restores+=("$res")
    else
      echo "FAILED   $p   (${cmd[*]})"; blocked+=("$p")
    fi
    continue
  fi

  [ -e "$p" ] || { echo "skip (gone):  ${p/#$HOME/~}"; continue; }

  case "$p" in
    /|/System*|/usr*|/bin*|/sbin*|/Library|"$HOME"|"$HOME"/Documents|"$HOME"/Desktop|"$HOME"/Downloads)
      echo "REFUSED (protected): $p"; continue ;;
    *.git|*/.git/*) echo "REFUSED (git): $p"; continue ;;
  esac

  sz=$(du -sm "$p" 2>/dev/null | cut -f1); sz=${sz:-0}
  cls=$(classof "$p"); cls=${cls:-orphan}

  # A "manifest" row stands for many small paths listed inside a file. Trash
  # each one, then the manifest itself is not deleted (it is just a list).
  if [ "$cls" = manifest ]; then
    mn=0; mmb=0
    while IFS= read -r q; do
      [ -e "$q" ] || continue
      case "$q" in "$HOME"/Library/*) ;; *) continue ;; esac   # scope guard
      qs=$(du -sm "$q" 2>/dev/null | cut -f1); qs=${qs:-0}
      if [ "$MODE" = dry ]; then mn=$((mn+1)); mmb=$((mmb+qs)); continue; fi
      if trash "$q"; then mn=$((mn+1)); mmb=$((mmb+qs)); fi
    done < "$p"
    if [ "$MODE" = dry ]; then
      echo "would TRASH    ${mmb}M  $mn leftover files from uninstalled apps"
    else
      echo "trashed  ${mmb}M  $mn leftover files from uninstalled apps  (recoverable)"
      trashed=$((trashed+mn)); trashed_mb=$((trashed_mb+mmb))
    fi
    continue
  fi
  res=$(restoreof "$p")
  [ -n "$res" ] && [ "$res" != "-" ] && restores+=("$res  # restores ${p/#$HOME/~}")

  if [ "$MODE" = dry ]; then
    if [ "$cls" = cache ] || [ "$MODE" = permanent ]; then
      echo "would DELETE   ${sz}M  ${p/#$HOME/~}"
    else
      echo "would TRASH    ${sz}M  ${p/#$HOME/~}"
    fi
    continue
  fi

  if [ "$cls" = cache ] || [ "$MODE" = permanent ]; then
    if rm -rf "$p" 2>/dev/null && [ ! -e "$p" ]; then
      echo "deleted  ${sz}M  ${p/#$HOME/~}"
      deleted=$((deleted+1)); freed_mb=$((freed_mb+sz))
    elif trash "$p" && [ ! -e "$p" ]; then
      echo "trashed  ${sz}M  ${p/#$HOME/~}  (rm was blocked, Finder worked)"
      trashed=$((trashed+1)); trashed_mb=$((trashed_mb+sz))
    else
      echo "BLOCKED  ${sz}M  ${p/#$HOME/~}"; blocked+=("$p")
    fi
  else
    if trash "$p" && [ ! -e "$p" ]; then
      echo "trashed  ${sz}M  ${p/#$HOME/~}  (recoverable)"
      trashed=$((trashed+1)); trashed_mb=$((trashed_mb+sz))
    else
      echo "BLOCKED  ${sz}M  ${p/#$HOME/~}"; blocked+=("$p")
    fi
  fi
done < "$SEL"

[ "$MODE" = dry ] && exit 0

after=$(df -m / | awk 'NR==2{print $4}')
echo
echo "Deleted $deleted permanently, moved $trashed to Trash."
printf 'Reclaimed now: %.1f GB   (After: %s free)\n' \
  "$(awk -v a=$after -v b=$before 'BEGIN{print (a-b)/1024}')" \
  "$(df -H / | awk 'NR==2{print $4}')"

if [ "$trashed" -gt 0 ]; then
  printf '\n%.1f GB is in the Trash - still on disk, and recoverable.\n' \
    "$(awk -v m=$trashed_mb 'BEGIN{print m/1024}')"
  echo "Check it, then free that space with:"
  echo "  osascript -e 'tell application \"Finder\" to empty trash'"
fi

if [ ${#restores[@]} -gt 0 ]; then
  echo
  echo "=== These do NOT come back on their own ==="
  printf '  %s\n' "${restores[@]}"
fi

if [ ${#blocked[@]} -gt 0 ]; then
  echo
  echo "=== These need you ==="
  for b in "${blocked[@]}"; do
    case "$b" in
      brew:*|cask:*|npm:*|uv:*|pipx:*|cargo:*|mise:*)
        echo "  $b — uninstall failed; run it by hand to see the error" ;;
      /opt/*|/usr/local/*|/Library/*)
        echo "  sudo rm -rf \"$b\"      # run with a ! prefix" ;;
      *)
        echo "  Finder: Shift-Cmd-G -> $(dirname "$b") -> drag '$(basename "$b")' to Trash" ;;
    esac
  done
fi
