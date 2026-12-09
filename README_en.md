<!-- LANGUAGE_LINKS_START -->
[🇩🇪 German](README_de.md) | <span style="color: grey;">🇬🇧 English</span>
<!-- LANGUAGE_LINKS_END -->

# opkg-upgrade

A robust **opkg** upgrader for Tuxbox/OpenWrt systems with backup, rollback, JSON/JSONL output, and BusyBox compatibility – optimized for embedded devices with limited resources and high security requirements.

---

## Origin & Objectives

**Fork of [tavinus/opkg-upgrade](https://github.com/tavinus/opkg-upgrade)** – extended and adapted for embedded systems.  
This version is based on the excellent original script by *tavinus* and other contributors. Many thanks to the original developers!

**Why this fork?**  
Package management in OpenWrt and Tuxbox systems suffers from **fundamental architectural problems** and **critical failure risks** that regularly lead to system crashes, unusable devices, or data loss during upgrades.  
Official OpenWrt documentation describes `opkg upgrade` as "strongly discouraged" – without additional safety mechanisms, an upgrade is **potentially dangerous**.

---

## Improvements over the Original

- **POSIX/BusyBox compatibility** – no bashisms, 100% `sh`-compliant
- **JSON & JSONL output** – machine-readable for WebUIs and automation
- **Backup & rollback** – automatic configuration backup before upgrades
- **Kernel/kmod protection** – kernel modules are not updated by default
- **Safety checks** – disk space, RAM, network availability, locking
- **Error-resistant** – enhanced handling of dependency and memory errors
- **Optional** – downgrades and kernel updates can be enabled

---

## Critical Problem Areas in Embedded Environments

This version specifically addresses the weaknesses that repeatedly lead to failures in the original script and the opkg upgrade mechanism:

### 1. High System Risks & Kernel Problems
- No runtime checking for **ABI or kernel version compatibility**
- Frequent **total failures after opkg update** (e.g., `Error relocating /bin/opkg: __stat_time64: symbol not found`)
- Kernel/kmod packages require exact version matching – otherwise system errors

### 2. Resource Bottlenecks
- Overlay storage often only **512 KB–3 MB** → upgrade breaks mid-process
- Low RAM (< 32 MB) leads to **"Out of memory"**
- No checks in original script → system often irreparable after failure

### 3. Shell/Tool Compatibility
- BusyBox `ash` doesn't support arrays, `[[ ]]`, or extended parameter expansion
- Limited `sed`, `grep`, and `awk` functions prevent reliable text processing
- Original script fails with `curl | sh` automated startup

### 4. Dependencies & Versions
- No runtime validation of kernel features
- Frequent messages like "Package version has no valid architecture"
- Configuration file conflicts (`-opkg` suffix without merge)

### 5. Network & Repository Errors
- Frequent `wget returned 4/8` errors, unstable mirrors, SSL problems
- No retry or mirror fallback mechanisms
- Snapshot repositories regularly lose old kernel packages

### 6. Storage & Filesystem Limits
- Overlay cannot overwrite original packages → each upgrade process consumes additional storage
- tmpfs often too small for large packages
- Space shortage → package database corruption possible

### 7. User Experience
- No backups or rollback in original script
- No blacklist function
- Error messages often misleading
- No structured output format → poor automation integration

---

## Features

- **Safe** – kernel and kmod packages are skipped by default
- **Compatible** – 100% POSIX-compliant, tested with BusyBox `ash`
- **Backups** – automatic backup of configuration files
- **Rollback** – recovery on failures
- **JSON/JSONL** – machine-readable output for tools and WebUIs
- **Downgrade support** – optionally activatable
- **Flexible** – interactive or fully automatic
- **Robust** – detects and handles storage, network, and dependency problems
- **Clean-up** – `opkg-autoremove` removes dependencies that nothing needs any more

---

## Installation

```bash
# Install script
install -m 755 opkg-upgrade.sh /usr/sbin/opkg-upgrade

# Create symlink (optional)
ln -sf /usr/sbin/opkg-upgrade /usr/sbin/opkg-upgrade.sh

# Remove packages nothing needs (optional; the GUI looks for it here)
install -m 755 opkg-autoremove /usr/bin/opkg-autoremove
```

---

## Quick Start

```bash
# Interactive update
opkg-upgrade

# Automatic without prompts
opkg-upgrade --yes

# Check only
opkg-upgrade --dry-run

# JSON output
opkg-upgrade --yes --json

# Live events as JSONL
opkg-upgrade --jsonl
```

---

## Options

| Option                | Short | Description |
|-----------------------|-------|-------------|
| `--yes`               | `-y`  | Non-interactive |
| `--dry-run`           | `-n`  | Display only |
| `--quiet`             | `-q`  | No console output |
| `--debug`             | `-d`  | Debug output |
| `--json`              | `-j`  | JSON total output |
| `--jsonl`             |       | Live JSON events |
| `--no-backup`         |       | No backups |
| `--keep-backups`      |       | Keep backups |
| `--allow-downgrades`  |       | Allow downgrades |
| `--allow-kmods`       |       | Kernel/kmod updates |
| `--no-recommends`     |       | Do not install recommended packages |
| `--priority "<names>"` |      | Upgrade these packages first, in the given order |
| `--removal-list <FILE>` |     | Remove the installed packages named in FILE |
| `--log-file <FILE>`   |       | Set log file |
| `--backup-dir <DIR>`  |       | Backup directory |
| `--min-disk <KB>`     |       | Minimum overlay storage |
| `--min-mem <KB>`      |       | Minimum RAM |

Kernel and kmod packages (`kernel`, `kernel-*`, `kmod-*`) are skipped
unless `--allow-kmods` is given.

A package named by `opkg list-upgradable` is acted on only when its name
is well-formed (letters, digits, `+`, `-`, `.`, `_`, starting with a
letter or digit); any other line is skipped with a warning in the log.

A package whose feed version is lower than the installed one is skipped
(reason `downgrade_prevented`); with `--allow-downgrades` the upgrader
installs it with `opkg install --force-downgrade` instead. A package that
opkg removed while it upgraded another one (an orphaned dependency) is
not upgraded afterwards (reason `removed_by_opkg`). Only opkg's own line
`Removing <name> (<version>) from <dest>...` of an upgrade that succeeded
counts; text that maintainer scripts print does not.

An image built without recommended packages keeps its package set under
upgrades only if opkg is told so: opkg installs the missing recommendations
of every package it upgrades. With `--no-recommends`, each call that
installs or upgrades a package (also the forced downgrade) gets opkg's
`--no-install-recommends`; the other opkg calls stay as they are. The
installed opkg must know that option.
If opkg's configuration already sets `option no_install_recommends`, the
script leaves the option out: opkg would otherwise report "Duplicate
boolean option" on every call.

---

## Exit status

An upgrade run ends with one of three values:

| Status | Meaning |
|--------|---------|
| `0` | Everything requested was done, or there was nothing to do |
| `1` | The run could not start or was aborted (lock held, not root, too little space, feed list update failed, list of upgradable packages could not be read, file given with `--removal-list` missing, answer was no) |
| `2` | The run finished, but at least one package failed to upgrade, to be removed or to be configured |

`--upgrade-check` keeps its own meaning: `0` if upgrades are available, `1`
if not. `1` also means that the check itself failed (the list of
upgradable packages could not be read); the error is then printed on
standard error.

`--dry-run`, `--list-upgrades` and `--upgrade-check` refresh the package
lists (`opkg update`) unless `--no-opkg-update` is given, and change
nothing else; they ignore `--fallback` and `--fallback-hosts` with a
warning. `--dry-run` lists the packages it would upgrade and remove, also
in the JSON summary (`removed` holds the names that would be removed) and
as JSONL events with the status `dryrun`.

Once a real run is confirmed (with `--yes` as soon as the list of upgrades
is known), it calls `opkg configure`, which finishes packages left
unconfigured by an interrupted run. A run that is declined or not
confirmed does not call it, nor do `--dry-run`, `--list-upgrades` and
`--upgrade-check`. Its output goes to the log only. If it fails, the run
calls it once more after the upgrades and removals; a second failure
counts as a failed package (`opkg-configure`, reason `configure_failed`)
and ends the run with status `2`.

The wrapper `system-update` is meant for the plain call. It runs
`opkg-upgrade.sh -y --no-recommends --priority "systemd busybox coreutils"`
and prints one status line (`[OK]`, `[Warn]` for status `2`, `[Error]`
otherwise), also when arguments are passed through to the upgrader. It
exits with the upgrader's status.

For a status other than `0` the wrapper also prints, after the upgrader's
output and before the status line, the two lines `Collected errors:` and
` * system-update: <text>` (`some packages failed, see <log file>`,
`update aborted, see <log file>`, or `opkg-upgrade.sh not found`), each
on a line of its own, also when the upgrader's last line was unfinished.
The log file named there and in the `[Warn]` line is the one given with
`--log-file`, else `LOG_FILE` or `/tmp/opkg-upgrade.log`. The package
manager of the GUI takes the exit status as the result of the run and
reports every status other than `0` as a failed upgrade. The two lines
put the reason into the output it shows, in the form opkg uses for its
own errors.

---

## Removal list

Packages that are no longer part of the image are removed after the
upgrades. They are named in `/usr/share/tuxbox/removed-packages` (another
file with `--removal-list <FILE>`):

```
# one package name per line
old-package
another-old-package   # trailing comments are fine
```

- `#` starts a comment, blank lines are ignored.
- The list is read again after the upgrades, so names that an upgrade
  writes into it (for example a new image content package) are removed
  in the same run.
- `--list-upgrades` and `--upgrade-check` do not read the list.
- A name that is not installed is skipped silently.
- A name that occurs twice is removed once.
- A package on the list is not upgraded first, even when the feed has a
  newer version; it is skipped (reason `to_be_removed`) and removed.
- Only well-formed names (letters, digits, `+`, `-`, `.`, `_`) are acted on;
  any other line is skipped with a warning in the log.
- A removal that fails is tried again as long as the previous pass
  removed another package, so a package and one that depends on it may be
  listed in any order. A removal that still fails ends the run with
  status `2`.
- A list that exists but cannot be read ends the run with status `2`
  (failure `removal-list`, reason `unreadable`). A file given with
  `--removal-list` that does not exist ends the run with status `1` before
  anything is changed; the default list may be missing.

---

## Removing packages nothing needs

`opkg-autoremove` is a separate script; `opkg-upgrade.sh` does not call
it. It removes the packages that opkg installed only as dependencies and
that nothing needs any more.

opkg marks a package that it installed only because another package
needed it with `Auto-Installed: yes`. In opkg 0.5.0,
`opkg remove --autoremove <name>` takes along such packages that
`<name>` alone needed, but only one step deep: a package that only those
needed stays installed. `opkg-autoremove` removes every auto-installed
package that no installed package depends on (`Depends`, `Pre-Depends`)
or recommends (`Recommends`), and goes on until nothing more can go. Of
alternatives (`a | b`), both count as needed; `Suggests` does not count.

On the box, run it as root, like opkg:

```bash
# list what would be removed, change nothing
opkg-autoremove --dry-run

# remove it, without asking
opkg-autoremove
```

`--dry-run` (`-n`) prints one package name per line, in the order in
which they would be removed, or nothing when there is nothing to remove.
A real run prints one line for each package that it removes or that opkg
keeps; opkg's own output is not shown. For example, after a removal left
two auto-installed libraries behind:

```
$ opkg-autoremove --dry-run
libdw1
libz1
$ opkg-autoremove
opkg-autoremove: removed libdw1
opkg-autoremove: removed libz1
```

Afterwards `opkg-autoremove --dry-run` prints nothing, unless opkg kept a
package.

These packages stay:

- packages installed by name (`opkg install <name>`; opkg marks them
  `user` in its status file),
- held packages (`opkg flag hold <name>`), essential packages and
  packages that are not completely installed,
- every package that a remaining package depends on or recommends, also
  by a name it provides (`Provides`),
- packages that need each other: opkg removes neither while the other is
  installed.

opkg has the last word: the script calls `opkg remove <name>` once for
each package it would remove. A package that opkg does not remove stays,
and so does everything it needs; the script prints
`opkg-autoremove: kept <name>, opkg did not remove it` and goes on with
the rest. To see opkg's reason, run `opkg remove <name>` by hand.

The script exits with `0` when it is done, also when there was nothing
to remove or opkg kept a package, so `0` does not mean that everything
was removed. It exits with `1` when it is called wrongly or the status
file cannot be read. It also exits with `1` when another opkg run holds
opkg's lock; it then prints
`opkg-autoremove: stopped, another opkg run holds the lock`. Run it
again once the other run has ended.

The status file is `/var/lib/opkg/status`; `OPKG_STATUS_FILE` names
another one. Use that only with `--dry-run`: without it, the script
calls the local opkg for the packages it found in that file. With
`--dry-run` it checks a copy of a box's status file on another machine,
which needs only `sh` and `awk`. Copy `/var/lib/opkg/status` from the
box to `status` in the directory of this repository, then:

```bash
OPKG_STATUS_FILE=status sh opkg-autoremove --dry-run
```

In Tuxbox images, the opkg package installs the script as
`/usr/bin/opkg-autoremove`. The package manager of the GUI (Neutrino)
runs it after every removal, regardless of the exit status of
`opkg remove --autoremove <name>`: opkg 0.5.0 ends with status 255 after
a complete removal, for example when the removed package recommends a
package that is not installed. The script's lines appear in the window
that shows the removal. If the file is missing, the GUI removes packages
with `opkg remove --autoremove <name>` alone.

---

## Tests

```bash
sh tests/run-tests.sh
```

The tests use fakes for `opkg` and run each script under `sh`, `dash` and
BusyBox `ash`, as far as they are installed. They need no root and write
only to a temporary directory.

---

## Examples

**Normal update**
```bash
$ opkg-upgrade --yes
Updating package list...
Found 3 upgradeable packages:
- curl: 7.74.0 -> 7.75.0
...
Summary: 3 upgraded, 0 failed, 0 skipped
```

**JSON output**
```bash
$ opkg-upgrade --yes --json
{
  "upgraded": [
    {"name": "curl", "from": "7.74.0", "to": "7.75.0"}
  ],
  "failed": [],
  "skipped": [],
  "meta": {"version": "2.0.2"},
  "removed": []
}
```

**Live events**
```bash
$ opkg-upgrade --jsonl
{"event":"start","package":"curl","old":"7.74.0","new":"7.75.0"}
{"event":"finish","package":"curl","status":"ok"}
```

---

## ⚠ Security Notes

- Kernel/kmod updates only enable with `--allow-kmods`
- Backups only secure configuration files, not complete packages
- In case of disk space errors, free up space before attempting again
- JSON/JSONL outputs are machine-readable – ideal for automation

---

## License

MIT License – see [LICENSE](LICENSE)