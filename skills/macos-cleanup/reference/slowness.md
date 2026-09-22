# When the Mac is slow, not just full

Disk space rarely makes a Mac slow. A runaway process does. Triage this first.

## 1. Memory pressure

```
memory_pressure | tail -5
```

```
sysctl vm.swapusage
```

On an 8 GB machine, swap above ~5 GB in use means constant disk thrashing.
Everything feels slow because every app switch pages in from the SSD.

macOS **does** shrink swap files again, but lazily on a background timer. If
the number does not drop right after you kill the culprit, that is expected —
do not conclude the fix failed. Re-measure a few minutes later.

## 2. Find the culprit

```
ps -Ao pcpu,pmem,rss,comm -r | head -15
```

## 3. Orphaned processes from uninstalled apps

**This is the one people miss.** Deleting an app does not kill its running
processes. On Unix, unlinking a binary does not stop a process that already
has it open — it keeps its file handle to the now-nameless inode and runs
forever, often pinned at 100% CPU.

Symptom: the user says "but I already uninstalled that app."

```
lsof -n | awk '$4=="txt" && /\(deleted\)/ {print $1, $2, $NF}' | sort -u
```

A `txt` handle at a path that no longer exists is proof. Cross-check:

```
launchctl list | grep -i APPNAME
```

Kill the whole tree, parent included, or launchd may respawn it:

```
kill -9 PID1 PID2 PID3
```

Then remove what would restart it:

```
ls ~/Library/LaunchAgents /Library/LaunchDaemons /Library/PrivilegedHelperTools
```

```
sudo launchctl bootout system/LABEL
```

A real case: Docker Desktop was uninstalled months earlier, but three
`com.docker.backend` processes were still running from a deleted 217 MB
binary, one at 96.7% CPU, driving 19.9 GB of swap on an 8 GB machine. Killing
them took free memory from 32% to 67% and load from 5.46 to 2.44.

## 4. Background services nobody needs

```
brew services list | grep -v none
```

A database started at login costs RAM every day for occasional use. Stopping
it keeps the install:

```
brew services stop postgresql@14
```

A local Postgres also squats ports 5432/5433 and will silently shadow the
ports a Docker container tries to publish — tests then connect to the wrong
database and fail confusingly.

## 5. Login items

```
osascript -e 'tell application "System Events" to get the name of every login item'
```

## Then, and only then, worry about disk

A disk under ~90% full is not the reason a Mac is slow. Fix the process
first, measure again, and only move on to space if the user actually wants it.
