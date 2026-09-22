---
name: macos-cleanup
description: Use when the user wants to free disk space on macOS, find leftover files from uninstalled apps, audit what is installed, or figure out why their Mac is slow or full. Scans every install surface (Homebrew, npm, .pkg installers, curl installers, language toolchains, app support data), proves what is actually used before suggesting anything, then removes only what the user confirms.
---

# macOS Cleanup

Free disk space without breaking anything.

## Step 1 is always the GUI. No exceptions.

**Do NOT print a list of candidates as chat text or a markdown table.**
**Do NOT ask the user to type or paste which items to remove.**

The very first thing you run, before any analysis, before any `du`, is:

```
bash scripts/pick.sh
```

That opens a **native macOS window** with real checkboxes, sizes and reasons.
The user clicks. Selections land in `/tmp/macos-cleanup-selected.txt`.
Nothing is deleted by it.

Then, after they have picked:

```
bash scripts/clean.sh
```

That removes exactly what was ticked and reports the real space reclaimed.

**How things are removed:** pure build caches are deleted outright, because they
rebuild themselves and the point is to free space now. Everything else goes to
the **Trash**, so a wrong call costs a drag to undo. Routing through Finder also
gets past TCC on `~/Library/Containers`, which refuses `rm` even under `sudo`.

Trashed items still take up disk. If anything was trashed, tell the user the
space is not free until they empty it, and give them the command.

**That is the whole default flow: `pick.sh`, then `clean.sh`.** Two commands.
A terminal table is a worse version of the window that already exists — building
one wastes the user's time and forces them to type paths back at you.

### Only fall back to text if the GUI cannot run

- Over SSH, or if `pick.sh` reports the window failed to open:
  `bash scripts/pick.sh --list`
- Browser checkboxes instead of the app window: `bash scripts/pick.sh --web`
- Plain cmd-click dialog, no checkboxes: `bash scripts/pick.sh --native`

### The rule

**Never delete anything the user has not ticked or confirmed.**

`pick.sh` and `scan.sh` are read-only. `clean.sh` touches only the paths in the
selection file, and refuses protected ones.

### 1b. Full scan (when they want the whole picture)

Use this when the user asks *why* the disk is full, when the machine is slow,
or when the picker turned up less than expected.

```
bash scripts/scan.sh > /tmp/cleanup-scan.txt 2>&1; tail -5 /tmp/cleanup-scan.txt
```

Read the file. One read-only pass over every install surface, ~60s. It goes
wider than the picker: Homebrew, npm prefixes, pkg receipts, launch agents,
orphaned processes, broken symlinks.

If the user said the machine is **slow** (not just full), read
`reference/slowness.md` first — a runaway process matters more than disk space.

Findings from the full scan that the picker did not offer (Homebrew formulae,
npm globals, launch daemons) still go through the table-and-confirm flow below.

### 2. Classify every candidate

For each thing the scan found, decide one of three:

| Class | Meaning | Action |
|---|---|---|
| **Orphaned** | The app is gone, only its data remains | Recommend removal |
| **Regenerable** | A cache or store that rebuilds itself | Recommend clearing |
| **In use** | Evidence says they use it | Keep, say why |

**Never classify from the name alone.** Get evidence — see step 3.

### 3. Prove usage before recommending removal

Check all four. One hit means keep it.

```
grep -ac "toolname" ~/.zsh_history
```

```
ls -d ~/.toolname ~/.config/toolname 2>/dev/null
```

Project markers under `~/code` (or wherever they work):
`go.mod` → Go · `wrangler.jsonc` → wrangler · `yarn.lock` → yarn ·
`hugo.toml` → hugo · `*.tf` → terraform · `Package.swift` → Swift

And for Homebrew, always:

```
brew uses --installed FORMULA
```

Empty output means nothing depends on it. Non-empty means **do not remove it**.

### 4. Present one confirmation table

Group by decision, biggest first. Every row needs a size and a reason.

```
## Recommend removing — 8.2 GB

| What | Size | Why it is safe |
|---|---|---|
| ~/.lmstudio | 4.8 GB | LM Studio.app is deleted; orphaned models |
| ~/.yarn/berry | 3.9 GB | cache, rebuilds on next install |

## Keeping — evidence of use

| What | Size | Evidence |
|---|---|---|
| /usr/local/go | 277 MB | 3 projects with go.mod, one edited this week |

## Needs your decision

| What | Size | Question |
|---|---|---|
| /usr/local/aws-cli | 217 MB | No history hits. Do you still use AWS? |
```

Then ask once: **"Remove everything in the first table?"** Let them subtract.

### 5. Execute

Read `reference/safety.md` before the first destructive command. It covers the
four failure modes that will bite you: TCC-protected paths, root-owned paths,
data directories, and `rtk` intercepting `find`.

Order matters:

1. Quit the app first — `osascript -e 'quit app "Name"'`
2. Use the package manager if there is one — `brew uninstall --cask --zap NAME`
3. Then `rm -rf` the leftovers
4. Then `brew autoremove && brew cleanup`
5. Then clean broken symlinks and dead PATH lines

### 6. Verify and report

```
df -H / | tail -1
```

Report actual reclaimed space, not predicted. If a removal freed less than
expected, say so and find out why — do not quietly move on.

End with anything the user must run themselves (sudo, Finder) as one command
per block.

## Before recommending anything, read the catalog

`reference/catalog.md` lists every location worth checking, grouped by what
restoring it costs. Consult it when the user asks what else can go, or when a
candidate is not in the picker.

Highest-yield categories, in order:

1. **Project build output** — `.next`, `target`, `dist`. Usually the single
   largest pile on a developer machine and the one most tools miss entirely.
2. **Xcode** — `DerivedData` and `iOS DeviceSupport`, often 10 GB+.
3. **`~/.gradle/caches`** on Android machines.
4. **Orphaned app data** from uninstalled apps.
5. **`docker system prune -a`** rather than deleting VM images by hand.

## Hard-won rules

- **`brew leaves` and `npm ls -g` see only brew and npm.** AWS CLI, Go, podman and
  Docker install via `.pkg` and are invisible to both. Always run `pkgutil --pkgs`.
- **`npm prefix -g` may not be where packages live.** If a global uninstall says
  "up to date" and does nothing, the package is under a different prefix. Check
  `/opt/homebrew/lib/node_modules` and pass `--prefix /opt/homebrew`.
- **A cache is not "in use" just because it is recent.** Yarn, uv, go modcache and
  Homebrew caches all rebuild on demand. Clearing them is always safe.
- **Deleting a binary does not kill a running process.** It keeps its open handle.
  Check `lsof` for a `txt` entry at a path that no longer exists.
- **`du` silently skips TCC-protected directories.** Totals will not sum to their
  parts. Say so rather than presenting a wrong number as fact.
- **The macOS Storage pane lies.** Its categories are cached Spotlight metadata
  and lag by hours. "Documents" is a catch-all, and iCloud-optimized files are
  counted at full size even when only a thumbnail is local. Trust `df`, not the pane.
- **Do not predict how much a deletion will free.** Measure before, measure after.
- **"It is only a cache" can still break things.** `ms-playwright`, `puppeteer`,
  `Cypress` and `~/Library/pnpm/store` all sit under cache paths but need a manual
  command to restore. Every candidate carries a `restore` field — if it is not `-`,
  say the command out loud before removing and again in the summary.
- **Never delete `node_modules` in a project touched recently.** The picker only
  offers ones untouched for 90+ days.
- **`rtk` rewrites `find` and `grep`.** `grep -v` can emit a match report instead
  of filtered lines, silently emptying a file it is piped into. Use `awk`, `sed`
  or python, and read the file back before acting on it.

## Never touch without asking

- `node_modules` in a project touched in the last 90 days
- `~/Library/Application Support/MobileSync/Backup` — iPhone backups, often the
  only copy of that data
- `~/Library/Developer/Xcode/Archives` — the binaries you shipped, plus the dSYMs
  needed to symbolicate real crash reports
- Any `.git` directory
- A database data directory without asking what is in it
- `/System`, `/private/var/vm`, `/private/var/db` — macOS owns these
- Anything with a non-empty `brew uses --installed`
- `~/Library/Mail`, `~/Pictures/*.photoslibrary` — TCC-protected, and deleting
  a Photos library while iCloud Photos is on just makes it re-download

## Files

- `scripts/pick.sh` — GUI picker (`--list`, `--web`, `--native` fallbacks)
- `scripts/candidates.sh` — read-only candidate detection, writes the TSV
- `scripts/clean.sh` — removes selections (`--dry-run`, `--permanent`)
- `scripts/Picker.swift` — the native window, compiled and cached on first run
- `scripts/scan.sh` — the wider read-only inventory pass
- `reference/catalog.md` — every path worth checking, by restore cost
- `reference/safety.md` — failure modes and how to handle them
- `reference/slowness.md` — triage when the Mac is slow, not just full
