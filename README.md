# macOS Cleanup

**A Claude Code skill that frees disk space on macOS without breaking anything.**

Scan → tick boxes in a native window → done. No typing paths, no guessing, no
`rm -rf` roulette.

Built during a real cleanup that took an 8 GB MacBook Air from **47 GB to 115 GB free**.

```bash
/macos-cleanup
```

---

## Why another cleanup tool

Most cleaners only know about Homebrew and npm. That leaves the biggest piles untouched.

This one finds:

| Surface | How | Typically missed because |
|---|---|---|
| `.pkg` installers | `pkgutil` receipts | AWS CLI, Go, Docker register nowhere else |
| **curl installers** | `export PATH` lines they inject into your shell rc | They leave no registry at all |
| **Bundle-ID leftovers** | `CFBundleIdentifier` matching | macOS files data by bundle ID, not app name |
| Project build output | `.next`, `target`, `dist`, `.turbo` | Nobody thinks to look in their own repos |
| Xcode | DerivedData, DeviceSupport, simulator runtimes | Often 20–60 GB, sometimes 100+ |
| Orphaned processes | `lsof` for `txt` handles at deleted paths | An uninstalled app can still burn 100% CPU |

On a well-used machine the bundle-ID scan alone turns up **100–250 leftover
folders** from apps uninstalled months or years ago.

---

## Safety first

**Nothing is deleted without you ticking a box.** The scan is read-only.

### Everything goes to the Trash

Only pure build caches are deleted outright — they rebuild themselves and the
point is to free space now. Everything else is moved to the Trash via Finder, so
a wrong call costs a drag to undo.

Routing through Finder also gets past **TCC**, which refuses `rm` on
`~/Library/Containers` even under `sudo`.

### "It's only a cache" is not always true

Some directories live under `Caches/` but hold hundreds of megabytes of
downloaded binaries that nothing re-fetches automatically. Delete one and the
tooling silently breaks.

Every candidate carries a **restore cost**. Items needing a manual command get a
`MANUAL REINSTALL` badge and the exact command to recover:

```
~/Library/Caches/ms-playwright   →   npx playwright install
~/.cache/puppeteer               →   npx puppeteer browsers install chrome
~/Library/pnpm/store             →   pnpm install -r
```

> This field exists because deleting `ms-playwright` during development broke
> the author's browser tooling mid-session. The label said "cache". It was true
> and still wrong.

### It refuses to touch

- `node_modules` in any project touched in the last 90 days
- Any `.git` directory
- `~/Library/Application Support/MobileSync/Backup` — iPhone backups, often the only copy
- `~/Library/Developer/Xcode/Archives` — shipped binaries and crash symbols
- `/System`, `/private/var/vm`, `/private/var/db`
- Anything with a non-empty `brew uses --installed`

---

## Install

In Claude Code, add the marketplace, then install the plugin:

```
/plugin marketplace add GovindMalviya/macos-cleanup
```

```
/plugin install macos-cleanup@macos-cleanup
```

Then run it:

```
/macos-cleanup
```

Or just say *"my mac is full"* / *"my mac is slow"*.

<details>
<summary>Install without the plugin system</summary>

```bash
git clone https://github.com/GovindMalviya/macos-cleanup.git /tmp/macos-cleanup \
  && cp -R /tmp/macos-cleanup/skills/macos-cleanup ~/.claude/skills/macos-cleanup
```

</details>

### Standalone, without Claude

```bash
cd skills/macos-cleanup
bash scripts/pick.sh     # native window, tick what to remove
bash scripts/clean.sh    # removes exactly what you ticked
```

---

## Usage

```bash
cd skills/macos-cleanup

bash scripts/pick.sh              # native macOS window (default)
bash scripts/pick.sh --rescan     # force a fresh scan (default reuses one <10 min old)
bash scripts/pick.sh --list       # plain text, for SSH
bash scripts/pick.sh --web        # checkboxes in your browser
bash scripts/pick.sh --native     # AppleScript dialog fallback

bash scripts/clean.sh             # remove what was ticked
bash scripts/clean.sh --dry-run   # show what would happen, touch nothing
bash scripts/clean.sh --permanent # skip the Trash, free space immediately

bash scripts/candidates.sh        # just write the candidate TSV, no window
bash scripts/scan.sh              # full 13-section read-only inventory
```

Every row shows **size**, **last used**, **what it is**, and **where it goes**
(deleted vs Trash).

---

## How it decides

Three classes, and the class picks the removal method:

| Class | Meaning | Removal |
|---|---|---|
| `cache` | Rebuilds itself | Deleted permanently |
| `orphan` | App is gone | Trash |
| `ask` | You may still need it | Trash, never pre-checked |

Nothing is classified by name alone. Usage is proven from shell history, config
directories, project markers (`go.mod`, `wrangler.jsonc`, `yarn.lock`), and
`brew uses --installed`.

The scripts only gather facts. Claude reads the candidate rows itself before the
window opens — checks what kind of machine this is, whether the big piles are
even in the list, and what each item costs to restore — and says which rows it
would leave alone. The window is the confirmation step, not the whole skill.

---

## Files

| File | Purpose |
|---|---|
| `.claude-plugin/marketplace.json` | Plugin manifest, so the repo installs via `/plugin` |
| `skills/macos-cleanup/SKILL.md` | The workflow Claude follows |
| `skills/macos-cleanup/scripts/pick.sh` | GUI picker with text/web/dialog fallbacks |
| `skills/macos-cleanup/scripts/candidates.sh` | Read-only candidate detection |
| `skills/macos-cleanup/scripts/orphans.sh` | Bundle-ID leftover matching |
| `skills/macos-cleanup/scripts/clean.sh` | Removal with Trash routing |
| `skills/macos-cleanup/scripts/Picker.swift` | Native window, compiled on first run |
| `skills/macos-cleanup/scripts/scan.sh` | Full system inventory |
| `skills/macos-cleanup/reference/catalog.md` | Every path worth checking, by restore cost |
| `skills/macos-cleanup/reference/safety.md` | TCC, sudo, data dirs, removal order |
| `skills/macos-cleanup/reference/slowness.md` | Triage when it's slow, not full |

---

## Requirements

macOS. Swift (ships with Xcode Command Line Tools) for the native window —
without it, the browser or text picker is used automatically.

---

## Contributing

Issues and PRs welcome. Useful additions:

- More orphan signatures for apps not yet covered
- Paths for toolchains not represented (Unity, Android Studio, JetBrains variants)
- Localisation

Please keep the safety rules intact: read-only scan, explicit confirmation,
Trash by default.

## License

MIT
