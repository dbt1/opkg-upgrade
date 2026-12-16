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

| Topic                | Original (tavinus/opkg-upgrade)   | This fork (opkg-upgrade)                            | Notes                                    |
| -------------------- | --------------------------------- | --------------------------------------------------- | ---------------------------------------- |
| Shell compatibility  | some bashisms, not strictly POSIX | **100% POSIX/BusyBox compatible** (ash)             | runs on receivers/routers without Bash   |
| JSON/JSONL output    | –                                 | **yes** (`--json`, `--jsonl`)                       | for GUIs and automation                  |
| Config backups       | occasional / manual               | **automatic, per package** (`/etc/*`)               | tar without `-T` (BusyBox-friendly)      |
| Rollback             | –                                 | **configs can be restored**                         | transaction ID, backups can be kept      |
| Kernel/kmod handling | may upgrade them                  | **default: skip** (enable with `--allow-kmods`)     | protects against boot problems           |
| Downgrades           | inconsistent                      | **default: prevented**, option `--allow-downgrades` | catches “Not downgrading …” when parsing |
| Dependency conflicts | parsing partly error-prone        | **robust parsing** (“Not selecting …”) + JSON/JSONL | no fake packages from warning lines      |
| Interactivity        | input via stdin, partly faulty    | **TTY check** + `--yes` for non-interactive use     | does not block in CI/daemons             |
| Resource checks      | –                                 | **space/RAM check** before the start                | clean abort instead of a crash           |
| Network check        | –                                 | **reachability check** (ping, host)                 | prevents pointless runs                  |
| Post-run hints       | –                                 | **`opkg list-changed-conffiles`** after the run     | warning in the log, files on the console |
| Logging              | coloured, verbose output          | **log-friendly, neutral**, RAM log (`/tmp`)         | easy to parse                            |
| Mail/report          | built in                          | **(removed)**, optionally via hook/GUI **planned**  | fewer dependencies                       |
| Hooks/blacklists     | –                                 | **planned**                                         | for fine-grained policies                |
| Documentation        | README (English)                  | **README (de/en)** + examples                       | with several risk notes                  |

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
- **Licence texts** – with `--lic-packages`, the licence packages (`*-lic`) that the installed packages lack are installed, and those of the feed that none of them needs are removed

---

## Installation

In Tuxbox images, the opkg package installs the three scripts of this
repository in `/usr/bin`: `opkg-upgrade.sh`, `system-update` and
`opkg-autoremove`. There is nothing to install by hand.

On another opkg system, install them the same way, as root, from a
checkout of this repository:

```bash
# The upgrader
install -m 755 opkg-upgrade.sh /usr/bin/opkg-upgrade.sh

# The wrapper for the plain call (optional); it looks for
# opkg-upgrade.sh next to itself, then in PATH
install -m 755 system-update /usr/bin/system-update

# Remove packages nothing needs (optional; the GUI looks for it here)
install -m 755 opkg-autoremove /usr/bin/opkg-autoremove
```

`opkg-upgrade.sh --version` then prints the name and version, for
example `opkg-upgrade.sh v0.4.1.21`.

---

## Quick Start

Run these as root:

```bash
# Interactive update
opkg-upgrade.sh

# Automatic without prompts
opkg-upgrade.sh --yes

# Check only
opkg-upgrade.sh --dry-run

# JSON output
opkg-upgrade.sh --yes --json

# Live events as JSONL
opkg-upgrade.sh --jsonl
```

---

## Options

| Option                | Short | Description |
|-----------------------|-------|-------------|
| `--version`           | `-V`  | Show the version and exit |
| `--yes`               | `-y`  | Non-interactive |
| `--dry-run`           | `-n`  | Display only |
| `--upgrade-check`     | `-u`  | Exit with `0` if upgrades are available, else `1` (see [Exit status](#exit-status)) |
| `--list-upgrades`     | `-l`  | List the upgradable packages and exit |
| `--quiet`             | `-q`  | No console output |
| `--debug`             | `-d`  | Debug output |
| `--json`              | `-j`  | JSON total output |
| `--jsonl`             |       | Live JSON events |
| `--no-backup`         |       | No backups |
| `--no-opkg-update`    |       | Do not refresh the feed lists (`opkg update`) first |
| `--keep-backups`      |       | Keep backups |
| `--allow-downgrades`  |       | Allow downgrades |
| `--allow-kmods`       |       | Kernel/kmod updates |
| `--no-recommends`     |       | Do not install recommended packages |
| `--priority "<names>"` |      | Upgrade these packages first, in the given order |
| `--removal-list <FILE>` |     | Remove the installed packages named in FILE |
| `--lic-packages`      |       | Install the licence packages (`*-lic`) the installed packages lack, remove those of the feed none of them needs (see [Licence packages](#licence-packages)) |
| `--log-file <FILE>`   |       | Set log file |
| `--backup-dir <DIR>`  |       | Backup directory |
| `--min-disk <KB>`     |       | Minimum overlay storage |
| `--min-mem <KB>`      |       | Minimum RAM |
| `--fallback`          |       | Look up the address of a feed that does not answer (see below) |
| `--fallback-hosts`    |       | Like `--fallback`, and write that address to `/etc/hosts` |
| `--help`              | `-h`  | Show the help and exit |

Before it changes anything, a run asks every feed that a `src` or
`src/gz` line in `/etc/opkg/*.conf` names by an `http` or `https`
address. If one does not answer, the run ends with status `1`. With
`--fallback`, it first looks up the address of the feed's host
(`getent`, else `ping`), asks the feed at that address and writes the
`/etc/hosts` entry that would help into the log; the run still ends.
`--fallback-hosts` adds that entry to `/etc/hosts`, after saving the
file as `/etc/hosts.opkg-upgrade.bak`, and goes on when every feed
answers then.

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
| `2` | The run finished, but not everything was done: a package failed to upgrade, to be installed, to be removed or to be configured, or the removal list or the licence packages could not be checked |

`--upgrade-check` keeps its own meaning: `0` if upgrades are available, `1`
if not. `1` also means that the check itself failed (the list of
upgradable packages could not be read); the error is then printed on
standard error.

`--dry-run`, `--list-upgrades` and `--upgrade-check` refresh the feed
lists (`opkg update`) unless `--no-opkg-update` is given, and change
nothing else; they ignore `--fallback` and `--fallback-hosts` with a
warning. `--dry-run` lists the packages it would upgrade, remove and
(with `--lic-packages`) install, also in the JSON summary (`removed` and
`installed` hold the names that would be removed and installed) and as
JSONL events with the status `dryrun`.

Once a real run is confirmed (with `--yes` as soon as the list of upgrades
is known), it calls `opkg configure`, which finishes packages left
unconfigured by an interrupted run. A run that is declined or not
confirmed does not call it, nor do `--dry-run`, `--list-upgrades` and
`--upgrade-check`. The output of `opkg configure` goes to the log only.
If it fails, or if the call that installs the licence packages fails,
the run calls it once more after the upgrades, the removals and the
licence packages; a failure of this second call counts as a failed
package (`opkg-configure`, reason `configure_failed`) and ends the run
with status `2`.

The wrapper `system-update` is meant for the plain call. It runs
`opkg-upgrade.sh -y --no-recommends --priority "systemd busybox coreutils" --lic-packages`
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

## Licence packages

With `--lic-packages`, the upgrader installs the licence packages
(`*-lic`) that the installed packages lack and removes those of the feed
that none of them needs, after the upgrades and the removal list. A
licence package holds the licence texts of one recipe (the build
instructions a group of packages comes from) under
`/usr/share/licenses/<recipe>/`, so that a box carries the licence texts
of the software installed on it. `system-update` always passes this
option, and no argument switches it off.

opkg alone does not keep them in line: it installs a package only when
it is named, or when an installed package depends on it or recommends
it, and few packages do that for a licence package. A box kept up to
date with opkg alone lacks the licence texts of the packages it gains
and keeps those of the packages it loses.

The step runs in every real run with the option, also when nothing is
to be upgraded. On a box whose image holds no licence packages, the
first run installs those of all installed packages that have one in the
feed. For a test image of 424 packages, these were 217 licence packages
with 767 files: about 8 MiB unpacked, 1.8 MB to download. The check of
free space at the start of a run (`--min-disk`) does not count them; a
licence package that does not fit is not installed, the run ends with
status `2`, and the next run tries again.

For image builders, the feed has to provide:

- the licence packages: the build creates them only with
  `LICENSE_CREATE_PACKAGE = "1"` in the distro or local configuration,
  and they have to be published in the feeds the boxes use;
- the field `OE:` in each entry of the feed indexes, which OpenEmbedded
  writes; packages from feeds without it only get `<name>-lic`;
- an opkg configuration in the image without
  `option compress_list_files` (see below).

The image feature `lic-pkgs` (in `IMAGE_FEATURES`) puts the licence
packages into the image itself, so that a freshly flashed box carries
them from the start; without it, the first run downloads them. The
image feature and this option are two different things: the option is
for boxes that are kept up to date with opkg.

### Which licence packages are needed

A licence package is usually called `<recipe>-lic`, for example
`busybox-lic`. The licence package of a library recipe can be named
after the library instead; it then lists `<recipe>-lic` under
`Provides`, for example `libc6-lic` for the recipe `glibc`.

The upgrader learns about the feed from the feed lists: the package
indexes that `opkg update` stores, one per feed. Each entry names the
recipe its package was built from in the field `OE:`.

- An installed package needs the licence package `<name>-lic` if the
  feed lists have a package of that name, else the licence package of
  its recipe: the package of that recipe that is named `<recipe>-lic`
  or lists it under `Provides`. The upgrader installs the ones that
  are missing.
- Packages whose names contain `-locale-`, end in `-dev`, `-doc`,
  `-dbg`, `-staticdev` or `-lic`, or start with `locale-base-` or
  `kernel-module-` need no licence package, neither `<name>-lic` nor
  that of their recipe.
- The upgrader removes an installed licence package of a recipe (as
  above) that no installed package needs any more, for example after
  the removal list took the last package of its recipe. Any other
  `*-lic` package stays.
- It never removes a licence package that an installed package names
  under `Pre-Depends`, `Depends` or `Recommends` in its entries of the
  feed lists, by its name or by a name it provides. These fields never
  make the upgrader install a licence package. opkg itself refuses to
  remove a package that the installed version of a package names under
  `Depends` or `Recommends`; it does not record the `Pre-Depends` of
  installed packages. When the upgrader tries to remove a licence
  package that only the installed version of a package names there,
  opkg refuses, and the run ends with status `2`.
- For an installed package that is missing from the feed lists, the
  recipe is unknown: it needs only `<name>-lic`. If the licence package
  of its recipe has another name, that package is removed when the feed
  lists still have it and no other package needs it.
- A licence package removed by hand comes back with the next run as
  long as a package that needs it is installed.
- When the feed lists hold no licence packages, the step installs and
  removes nothing; the checks under "Which feed lists are read" still
  apply.

These are the rules of `lic-pkgs`, applied to the feed lists. One step
is left out, as the lists do not tell which name a package had before
the build renamed it: for such a package (for example `libasound2`,
which the recipe `alsa-lib` builds as `libasound`), `lic-pkgs` tries
the licence package named after the old name before that of the
recipe, and that package can belong to another recipe. For the test
image above, both chose the same 217 licence packages. Unlike
`lic-pkgs`, the upgrader also removes licence packages.

### Which feed lists are read

The upgrader reads the lists of the feeds that `src` and `src/gz` lines
name in `/etc/opkg/*.conf`, the files opkg reads; the environment
variable `OPKG_CONF_DIR` names another directory, and opkg reads it as
well. The lists lie in the directory that the first `option lists_dir`
there names (where `opkg update` stores them), else in
`/var/lib/opkg/lists`. The environment variable `OPKG_LISTS_DIR` sets
the directory for the upgrader alone; opkg does not read it. With
`--no-opkg-update`, the lists of the last refresh are used.

- A configured feed without a list is noted in the log. Packages that
  only this feed has count as missing from the feed lists, and the step
  removes no licence package; the exit status does not change.
- When opkg keeps the lists compressed (`option compress_list_files`),
  the upgrader cannot read them: the step installs and removes nothing,
  and the run ends with status `2` (failure `lic-packages`, reason
  `lists_compressed`). As `system-update` always passes the option,
  every update through it is then reported as failed. Without the
  option, `opkg update` stores the lists uncompressed.
- When a list or a configuration file cannot be read, the step installs
  and removes nothing, and the run ends with status `2` (reason
  `lists_unreadable` or `conf_unreadable`). opkg reads the same files
  earlier in the run, so such a fault usually ends the run before, with
  status `1`.

### Results and failures

All licence packages to install go to one `opkg install` call; each one
to remove gets an `opkg remove` call of its own. The list of installed
packages read afterwards decides what was done. That list also names a
package that opkg unpacked but could not configure, so when the
`opkg install` call fails, the run calls `opkg configure` once more at
its end. Such a package counts as installed, as its licence texts are
in place once opkg has unpacked it; if that second `opkg configure`
fails, the run ends with status `2` and names the failure
`opkg-configure`. The log (`--log-file`, by default
`/tmp/opkg-upgrade.log`) names every licence package installed and
removed and every failure.

- A licence package that is still missing or still installed ends the
  run with status `2` (reason `install_failed` or `remove_failed`).
- When the list of installed packages cannot be read, before or after
  the changes, the run ends with status `2` (failure `lic-packages`,
  reason `list_installed_failed`).
- The JSON summary names the installed licence packages under
  `installed`, the removed ones under `removed`, and each failure under
  `failed` with its name (`lic-packages` for the step as a whole) and
  its reason. `--jsonl` reports them as `install` and `remove` events,
  and a failure of the whole step as a `lic-packages` event.

Each status `2` above makes the GUI report the update as failed, also
when all upgrades succeeded; `system-update` prints
`some packages failed, see <log file>`, and the log names the reason.

Without `--yes`, the run asks before it installs or removes licence
packages, unless it asked already in this run. That earlier question
came before the licence packages were known; the step lists them before
it changes anything (with `--quiet` only in the log). Answering no ends
the run with status `1`; as the question comes only when nothing was
asked before, the run has changed no package then. Without a terminal
to ask on, the run ends with status `1` as well.

`opkg-upgrade.sh --dry-run --lic-packages` lists the licence packages a
real run would install and remove for the packages installed now; the
upgrades and the removal list of a real run can change that. Like every
run with `--dry-run`, it refreshes the feed lists unless
`--no-opkg-update` is given, and changes nothing else. After a run
whose licence step succeeded,
`opkg-upgrade.sh --dry-run --lic-packages --no-opkg-update` lists no
licence package. `--list-upgrades` and `--upgrade-check` ignore the
option.

`opkg-autoremove` keeps the licence packages that the upgrader
installed: they are installed by name (`opkg install <name>`), and
`opkg-autoremove` never removes such packages (see below).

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

The outputs below come from runs with the fake `opkg` of `tests/` in
place of the real one, for a box named `hd51` with three packages to
upgrade.

**Normal update**
```
$ opkg-upgrade.sh --yes
Device......: hd51
System......: Tuxbox-OS
Version.....: 4.0.32
...
+-----+----------+-----------+-----------+
|   # | Package  | Current   | Update    |
+-----+----------+-----------+-----------+
|   1 | curl     | 7.74.0-r0 | 7.75.0-r0 |
|   2 | libcurl4 | 7.74.0-r0 | 7.75.0-r0 |
|   3 | nano     | 5.4-r0    | 5.6-r0    |
+-----+----------+-----------+-----------+
...
```

The first lines name the box (`uname -n`) and its system
(`/etc/os-release`). Where the example shows `...`, opkg prints its own
lines: those of `opkg update` before the table, those of each
`opkg upgrade` after it. The upgrader prints no summary of its own. Its
log (`/tmp/opkg-upgrade.log`, or the file given with `--log-file`)
records every step and holds a line such as:

```
2026-12-16 22:53:18 [opkg-upgrade.sh] [INFO] Done: upgraded=3 failed=0 skipped=0 removed=0 installed=0
```

**JSON output**

`--json` prints a summary at the end of the run, on one line; with
`--quiet`, it is the only output. Formatted for reading:

```
$ opkg-upgrade.sh --yes --quiet --json
{
  "upgraded": [
    {
      "name": "curl",
      "from": "7.74.0-r0",
      "to": "7.75.0-r0"
    },
    {
      "name": "libcurl4",
      "from": "7.74.0-r0",
      "to": "7.75.0-r0"
    },
    {
      "name": "nano",
      "from": "5.4-r0",
      "to": "5.6-r0"
    }
  ],
  "failed": [],
  "skipped": [],
  "summary": {
    "upgraded": 3,
    "failed": 0,
    "skipped": 0
  },
  "transaction": {
    "id": "20261216-225317",
    "backup_dir": "/tmp/opkg-backup"
  },
  "meta": {
    "host": "hd51",
    "script": "opkg-upgrade.sh",
    "version": "0.4.1.21"
  },
  "removed": [],
  "installed": []
}
```

- `upgraded`, `failed` and `skipped` hold one entry per package;
  entries in `failed` also have a `reason`, entries in `skipped` have
  `name`, `to` and `reason`.
- `summary` counts them.
- `transaction` names the run and its backup directory. Only a run that
  upgrades packages with backups has it: it is missing with
  `--no-backup`, with `--dry-run` and when there is nothing to upgrade.
- `meta` names the box (`uname -n`), the script and its version.
- `removed` and `installed` name the packages the run removed and
  installed (see [Removal list](#removal-list) and
  [Licence packages](#licence-packages)).

**Live events**

`--jsonl` prints one event per line while the run goes on. With
`--quiet`, the events are the only output; without it, the table and
opkg's own lines appear as well, those of `opkg upgrade` between the
`start` and the `finish` of each package.

```
$ opkg-upgrade.sh --yes --quiet --jsonl
{"event":"transaction_start","id":"20261216-225317"}
{"event":"start","package":"curl","old":"7.74.0-r0","new":"7.75.0-r0"}
{"event":"finish","package":"curl","status":"ok"}
{"event":"start","package":"libcurl4","old":"7.74.0-r0","new":"7.75.0-r0"}
{"event":"finish","package":"libcurl4","status":"ok"}
{"event":"start","package":"nano","old":"5.4-r0","new":"5.6-r0"}
{"event":"finish","package":"nano","status":"ok"}
{"event":"transaction_commit","id":"20261216-225317"}
```

`finish` reports the status `ok`, `ok_downgrade`, `fail`, `skipped`
or, with `--dry-run`, `dryrun`. Other events are `queue`, `skip`,
`remove`, `install`, `configure`, `lic-packages`, `rollback_start`,
`rollback_complete`, `host_resolved` and `hosts_added`.

---

## ⚠ Security Notes

- Kernel/kmod updates only enable with `--allow-kmods`
- Backups only secure configuration files, not complete packages
- In case of disk space errors, free up space before attempting again
- JSON/JSONL outputs are machine-readable – ideal for automation

---

## License

MIT License – see [LICENSE](LICENSE)