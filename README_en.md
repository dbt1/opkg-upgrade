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

---

## Installation

```bash
# Install script
install -m 755 opkg-upgrade.sh /usr/sbin/opkg-upgrade

# Create symlink (optional)
ln -sf /usr/sbin/opkg-upgrade /usr/sbin/opkg-upgrade.sh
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
| `--log-file <FILE>`   |       | Set log file |
| `--backup-dir <DIR>`  |       | Backup directory |
| `--min-disk <KB>`     |       | Minimum overlay storage |
| `--min-mem <KB>`      |       | Minimum RAM |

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
  "meta": {"version": "2.0.2"}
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