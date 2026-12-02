#!/bin/bash
# Unused-package detection. READ ONLY. Appends rows to $TSV.
# Fields match candidates.sh: size_mb  id  why  class  restore  lastused
#
# Rows use class "pkg". The id is not a path but "<manager>:<name>", and
# clean.sh removes it with the manager's own uninstall command, never rm.
# Package rows are never pre-checked: an uninstall is not in the Trash.
#
# "Unused" needs BOTH signals, so one hit keeps the package:
#   1. none of its commands appear in shell history
#   2. none of its commands were run in the last $DAYS days (file access time)
# Brew formulae another formula needs never show up: only `brew leaves` are
# checked, and `brew autoremove` handles orphaned dependencies as one row.

shopt -s nullglob   # an empty glob must not become a literal "*" binary name
TSV=${TSV:-/tmp/macos-cleanup-candidates.tsv}
DAYS=${DAYS:-90}
NOW=$(date +%s)
HIST=$(mktemp)
# History plus shell config: fzf, zoxide and friends are wired in via rc
# files and never typed, so a hit in either one counts as "used".
cat ~/.zsh_history ~/.bash_history ~/.local/share/fish/fish_history \
    ~/.zshrc ~/.zprofile ~/.zshenv ~/.bashrc ~/.bash_profile ~/.profile \
    ~/.config/fish/config.fish 2>/dev/null > "$HIST"
mb() { du -sm "$1" 2>/dev/null | cut -f1; }

# Newest access time across the given files, as days ago ("" if none).
idle_days() {
  local newest=0 a f
  for f in "$@"; do
    [ -e "$f" ] || continue
    a=$(stat -L -f %a "$f" 2>/dev/null) || continue
    [ "$a" -gt "$newest" ] && newest=$a
  done
  [ "$newest" -gt 0 ] && echo $(( (NOW - newest) / 86400 ))
}

# Decide and emit. Args: id size why restore bin-files...
judge() {
  local id="$1" size="$2" why="$3" res="$4"; shift 4
  local f n hits=0 d
  for f in "$@"; do
    n=$(basename "$f")
    c=$(grep -acwF -- "$n" "$HIST" 2>/dev/null); hits=$((hits + ${c:-0}))
  done
  [ "$hits" -gt 0 ] && return                       # used: in history
  # AGE (days since install) overrides access time where atime is noisy.
  if [ -n "$AGE" ]; then d=$AGE; label="installed ${d}d ago"
  else d=$(idle_days "$@"); label="${d:+not run ${d}d}"; fi
  [ -n "$d" ] && [ "$d" -lt "$DAYS" ] && return     # used, or too new to judge
  [ "${size:-0}" -lt 1 ] && size=1
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$size" "$id" "$why, no history hits" \
    pkg "$res" "${label:-unknown}" >> "$TSV"
}

# ---------- Homebrew ----------
if command -v brew >/dev/null; then
  BP=$(brew --prefix); CELLAR=$(brew --cellar)

  # Orphaned dependencies: nothing installed needs them any more.
  orphans=$(brew autoremove -n 2>/dev/null | awk 'NR>1')
  if [ -n "$orphans" ]; then
    n=$(echo "$orphans" | wc -l | tr -d ' ')
    s=0; for f in $orphans; do s=$((s + $(mb "$CELLAR/$f" || echo 0))); done
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "${s:-1}" "brew:autoremove" \
      "$n brew dependencies nothing needs any more" cache - "orphaned" >> "$TSV"
  fi

  for f in $(brew leaves --installed-on-request 2>/dev/null); do
    case "$f" in mise|git|node|python*|brew) continue ;; esac   # toolchain roots
    bins=("$BP/opt/$f"/bin/* "$BP/opt/$f"/sbin/*)
    [ -e "${bins[0]}" ] || continue   # libraries with no commands: leave alone
    # Brew binaries' access times get bumped by upgrades and bulk scans, so
    # judge by install age instead: history is the real signal here.
    # The Cellar folder's birth time survives `brew upgrade`; receipts do not.
    AGE=$(( (NOW - $(stat -f %B "$CELLAR/$f")) / 86400 )) \
      judge "brew:$f" "$(mb "$CELLAR/$f")" "brew formula" "brew install $f" "${bins[@]}"
  done

  # cask -> its .app in /Applications, read from brew's JSON (one call).
  brew info --cask --installed --json=v2 2>/dev/null | python3 -c '
import json, sys
for c in json.load(sys.stdin).get("casks", []):
    for a in c.get("artifacts", []):
        for x in a.get("app", []):
            if isinstance(x, str): print(c["token"] + "\t/Applications/" + x)
' | while IFS=$'\t' read -r c app; do
    [ -d "$app" ] || continue
    last=$(mdls -raw -name kMDItemLastUsedDate "$app" 2>/dev/null)
    [ "$last" = "(null)" ] && continue                 # no data: keep
    t=$(date -j -f '%Y-%m-%d %H:%M:%S %z' "$last" +%s 2>/dev/null) || continue
    d=$(( (NOW - t) / 86400 )); [ "$d" -lt "$DAYS" ] && continue
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(mb "$app")" "cask:$c" \
      "app not opened in ${d}d" pkg "brew install --cask $c" "not opened ${d}d" >> "$TSV"
  done
fi

# ---------- npm globals, every prefix (brew, mise, nvm, volta) ----------
for nm in "$(npm prefix -g 2>/dev/null)/lib/node_modules" \
          /opt/homebrew/lib/node_modules /usr/local/lib/node_modules \
          ~/.local/share/mise/installs/node/*/lib/node_modules \
          ~/.nvm/versions/node/*/lib/node_modules; do
  [ -d "$nm" ] || continue
  prefix=${nm%/lib/node_modules}
  for p in "$nm"/* "$nm"/@*/*; do
    [ -f "$p/package.json" ] || continue
    name=${p#$nm/}
    case "$name" in npm|corepack) continue ;; esac
    bins=()
    for b in "$prefix"/bin/*; do
      [ "$(readlink "$b" 2>/dev/null)" ] && case "$(readlink "$b")" in *"/node_modules/$name/"*) bins+=("$b") ;; esac
    done
    [ ${#bins[@]} -eq 0 ] && continue
    judge "npm:$prefix:$name" "$(mb "$p")" "npm global" "npm i -g $name" "${bins[@]}"
  done
done

# ---------- uv tools / pipx ----------
for t in $(uv tool list 2>/dev/null | awk '/^[a-zA-Z]/{print $1}'); do
  d=~/.local/share/uv/tools/$t
  judge "uv:$t" "$(mb "$d")" "uv tool" "uv tool install $t" "$d"/bin/*
done
for t in $(pipx list --short 2>/dev/null | awk '{print $1}'); do
  d=~/.local/pipx/venvs/$t
  judge "pipx:$t" "$(mb "$d")" "pipx app" "pipx install $t" "$d"/bin/*
done

# ---------- cargo install ----------
cargo install --list 2>/dev/null | awk '/^[^ ]/{sub(/ .*/,""); n=$0; next} {print n, $1}' |
while read -r name bin; do echo "$name ~/.cargo/bin/$bin"; done |
awk '{a[$1]=a[$1]" "$2} END{for(k in a) print k a[k]}' |
while read -r name files; do
  files=$(eval echo "$files")
  s=0; for f in $files; do s=$((s + $(mb "$f" || echo 0))); done
  judge "cargo:$name" "$s" "cargo install" "cargo install $name" $files
done

# ---------- mise: installed runtime versions no config asks for ----------
if command -v mise >/dev/null; then
  mise ls 2>/dev/null | awk 'NF==2 {print $1"@"$2}' | while read -r tv; do
    d=~/.local/share/mise/installs/${tv%@*}/${tv#*@}
    [ -d "$d" ] || continue
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$(mb "$d")" "mise:$tv" \
      "mise runtime no config uses" pkg "mise install $tv" "unused" >> "$TSV"
  done
fi

rm -f "$HIST"
