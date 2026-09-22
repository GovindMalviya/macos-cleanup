# Safety reference

Read before the first destructive command. These four failure modes will
otherwise waste the user's time or lose their data.

## 1. TCC-protected paths

macOS blocks these even under `sudo`. You get `Operation not permitted`.

```
~/Library/Mail
~/Library/Containers/*
~/Pictures/*.photoslibrary
~/Library/Messages
~/Library/Safari
```

TCC gates by **application**, not by user, so no amount of privilege helps.
Finder is exempt because the user is acting directly.

**Hand it to the user like this:**

> Open Finder, press ⇧⌘G, paste `~/Library/Containers`, drag the folder to Trash.

`du` and `find` also silently skip these. Your totals will not sum to their
parts. Say so instead of presenting a wrong number as fact.

## 2. Root-owned paths

`/opt/*`, `/usr/local/*` and `/Library/*` usually need `sudo`. The Bash tool
cannot answer a password prompt — you get:

```
sudo: a terminal is required to read the password
```

Do not retry. Give the user one command and tell them to run it with the `!`
prefix so its output lands in the conversation:

```
sudo rm -rf /opt/podman /usr/local/podman && sudo pkgutil --forget com.redhat.podman
```

Always pair a `.pkg` removal with `pkgutil --forget`, or the receipt lingers
and the next scan reports it as still installed.

Check first — some of these are writable and need no sudo at all:

```
[ -w /usr/local/bin ] && echo "no sudo needed" || echo "needs sudo"
```

## 3. Data directories

A database data dir, a downloaded model, a `~/Documents` subfolder — these
are **not** regenerable. Never fold them into a bulk removal.

Split the decision: remove the program yourself, then show the data dir's
size and contents and ask separately.

```
du -sh /opt/homebrew/var/postgresql@14
ls /opt/homebrew/var/postgresql@14/base | wc -l
```

> "88 MB, 6 databases. Dump anything you need first. Safe to delete?"

## 4. "It is only a cache" is not always true

Some directories sit under `Caches/` but hold megabytes of downloaded binaries
that nothing re-fetches on its own. Deleting one breaks tooling silently, and
the user finds out later when an unrelated command fails.

Worst offenders: `ms-playwright`, `puppeteer`, `Cypress`, `~/Library/pnpm/store`.

Every candidate therefore carries a `restore` field. If it is not `-`, say the
restore command out loud before removing it, and again in the summary after.

This is not theoretical: deleting `~/Library/Caches/ms-playwright` during this
skill's own development broke gstack `browse` mid-session, and it took an
`npx playwright install` to recover.

## 5. Prefer the Trash over `rm`

`clean.sh` moves anything that is not a pure build cache to the Trash via
Finder, instead of `rm -rf`. Two reasons:

- **Recoverable.** A wrong call costs a drag, not a restore from backup.
- **Finder is exempt from TCC.** It can remove `~/Library/Containers/...`
  paths that refuse `rm` even under `sudo`.

```
osascript -e 'tell application "Finder" to delete POSIX file "/path"'
```

Trashed items still occupy disk, so `df` will not move until the Trash is
emptied. Say so plainly rather than reporting space that was not freed:

```
osascript -e 'tell application "Finder" to empty trash'
```

Pure build caches skip the Trash and are deleted outright, because they rebuild
themselves and the point is to free the space now.

## 6. `rtk` intercepts `find` and `grep`

If `rtk` is installed, it proxies standard commands and changes their behaviour.

`find` rejects compound predicates:

```
rtk: find does not support compound predicates or actions (e.g. -not, -exec).
```

So this **fails**:

```
find /usr/local/bin -type l ! -exec test -e {} \; -delete
```

Use a plain shell loop instead:

```
for f in /usr/local/bin/*; do [ -L "$f" ] && [ ! -e "$f" ] && rm -f "$f"; done
```

`grep` is worse, because it fails quietly. Under `rtk`, `grep -v pattern file`
can print a match report instead of the filtered lines. Piped into a file, that
silently destroys the contents:

```
grep -v "$X" sel.txt > tmp && mv tmp sel.txt    # emptied the file
```

Filter with `awk`, `sed` or python instead, and **always read the file back**
before acting on it.

## 7. Unload a launch agent before deleting its plist

Deleting a `.plist` out from under a loaded job produces system errors and the
job may keep running from the loaded copy. Unload first:

```
launchctl bootout gui/$(id -u) ~/Library/LaunchAgents/com.vendor.app.plist
```

```
sudo launchctl bootout system /Library/LaunchDaemons/com.vendor.helper.plist
```

Only then remove the file. `launchctl unload <plist>` is the older equivalent
and still works on current macOS.

## Removal order

1. **Quit the app** — `osascript -e 'quit app "Cyberduck"'`. A running app
   rewrites its files as you delete them.
2. **Use the package manager.** `brew uninstall --cask --zap NAME` removes the
   app *and* its support files in one step. Always prefer it to `rm -rf`.
3. **`rm -rf` the leftovers** the zap missed.
4. **`brew autoremove && brew cleanup`** — catches orphaned dependencies. This
   often frees more than the thing you removed.
5. **Broken symlinks**, then **dead PATH lines**.

`brew autoremove` may take more than you expect. Anything not installed on
request is fair game to it. Report what it took, by name.

## Editing shell config

Always back up, always syntax-check:

```
cp ~/.zshrc ~/.zshrc.bak
```

```
zsh -n ~/.zshrc && echo "SYNTAX OK"
```

Remove the installer's whole block including its comment, not just the
`export` line. Leave anything the user wrote themselves — functions, aliases,
`eval "$(mise activate zsh)"`, brew shellenv, OrbStack init.

## Verify honestly

`df` before and after. Report what was actually reclaimed.

If a deletion frees far less than the directory's reported size, something is
wrong — the files were hardlinked, already sparse, iCloud-optimized, or the
directory got recreated by a sync daemon. Investigate and say so. Do not
restate the original estimate as though it happened.
