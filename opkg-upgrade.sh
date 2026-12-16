#!/bin/sh
#############################################################################################
# opkg-upgrade (POSIX-compatible, Tuxbox/OpenWrt friendly)
# based up opkg-upgrade by Gustavo Arnosti Neves see: https://github.com/tavinus/opkg-upgrade
# Created: May / 2017
# Updated: Dec / 2018
#
# Adapted for Tuxbox Jan / 2021, 2024, refactored 2025 by Thilo Graf
# Combines:
# - Minimal, efficient core
# - Backup/Rollback of config files (no tar -T; BusyBox-friendly)
# - JSON/JSONL output for GUI integration
# - Safe for embedded systems: low I/O, no bashisms, minimal forks
#
# Tested shell model: BusyBox ash / POSIX sh
#############################################################################################

VERSION_MAJOR=0
VERSION_MINOR=4
VERSION_PATCH=1.21
SCRIPT_VERSION="${VERSION_MAJOR}.${VERSION_MINOR}.${VERSION_PATCH}"
SCRIPT_NAME=$(basename "$0")

# Defaults (prefer RAM for logs on embedded systems)
LOG_FILE=${LOG_FILE:-/tmp/opkg-upgrade.log}
LOCK_FILE=${LOCK_FILE:-/var/lock/opkg-upgrade.lock}
BACKUP_DIR=${BACKUP_DIR:-/tmp/opkg-backup}
# Packages that left the image: one name per line, '#' starts a comment
REMOVAL_LIST=${REMOVAL_LIST:-/usr/share/tuxbox/removed-packages}
# Written only by a real run with --fallback-hosts
HOSTS_FILE=${HOSTS_FILE:-/etc/hosts}
# Read to find the feed URLs; the feeds whose lists --lic-packages reads
# come from the directory alone, as opkg 0.5.0 reads it without -f
OPKG_CONF_DIR=${OPKG_CONF_DIR:-/etc/opkg}
OPKG_CONF=${OPKG_CONF:-/etc/opkg.conf}
# Feed lists written by "opkg update"; empty: opkg's option lists_dir
OPKG_LISTS_DIR=${OPKG_LISTS_DIR:-}

# Thresholds (tune for embedded)
MIN_FREE_SPACE_KB=${MIN_FREE_SPACE_KB:-10240}   # 10 MB
MIN_FREE_MEMORY_KB=${MIN_FREE_MEMORY_KB:-4096}  # 4 MB

# Flags (runtime)
ASSUME_YES=0
DRY_RUN=0
QUIET=0
DEBUG=0
JSON_SUMMARY=0
JSONL_STREAM=0
BACKUP_ENABLED=1
KEEP_BACKUPS=0
ALLOW_DOWNGRADES=0
NO_RECOMMENDS=0          # pass --no-install-recommends to calls that install or upgrade
CONF_NO_RECOMMENDS=0     # opkg's configuration already sets no_install_recommends
SKIP_KMOD=1              # default: skip kernel/kmod auto-upgrades
SKIP_OPKG_UPDATE=0       # skip opkg update at start
LIST_ONLY=0              # list upgradable and exit
CHECK_ONLY=0             # silent check, exit 0=updates 1=none
PRIORITY_PKGS=""         # upgraded first, in this order
LIC_PACKAGES=0           # keep the licence packages (*-lic) as lic-pkgs does
REMOVAL_LIST_GIVEN=0     # --removal-list was given: the file must exist
RM_LIST_UNREADABLE=0     # the unreadable removal list is already recorded
CONFIRMED=0              # the user already agreed to change the system
LOCK_HELD=0              # this instance owns LOCK_FILE
TAKEOVER_HELD=0          # this instance owns LOCK_FILE.takeover
CONFIGURE_STATE=""       # result of opkg configure: "", ok, failed, failed_again

FALLBACK_NET=0            # enable soft network remediation for feeds
FALLBACK_HOSTS=0          # allow writing to HOSTS_FILE when a resolvable IP is found
HOSTS_BACKUP_DONE=0       # internal guard to only backup HOSTS_FILE once

# Collected state
UPGR_LIST=""         # newline-separated "name|old|new"
SKIPPED_LIST=""      # newline-separated "name|new|reason"
UPGRADED_LIST=""     # newline-separated "name|old|new"
FAILED_LIST=""       # newline-separated "name|old|new|reason"
BACKED_UP_LIST=""    # newline-separated "name|backup_path"
REMOVED_LIST=""      # newline-separated "name"
INSTALLED_LIST=""    # newline-separated "name"
RM_WANTED=""         # space-separated names read from REMOVAL_LIST
OPKG_REMOVED=""      # space-separated names opkg removed during upgrades

NL='
'

# Transaction state
TRANSACTION_ID=""
TRANSACTION_ACTIVE=0

###############################################################################
# System info (tuxbox / OpenWrt compatible)
###############################################################################

source_release() {
  for f in /etc/os-release /etc/openwrt_release; do
    if [ -f "$f" ]; then
      . "$f"
      break
    fi
  done
  DEVICE_NAME=$(uname -n 2>/dev/null || echo "unknown")
}

print_sysinfo() {
  printf "Device......: %s\n" "$DEVICE_NAME"
  [ -n "$PRETTY_NAME" ]          && printf "System......: %s\n" "$PRETTY_NAME"
  [ -n "$DISTRIB_DESCRIPTION" ]  && printf "Description.: %s\n" "$DISTRIB_DESCRIPTION"
  [ -n "$DISTRIB_TARGET" ]       && printf "Target......: %s\n" "$DISTRIB_TARGET"
  [ -n "$VERSION_ID" ]           && printf "Version.....: %s\n" "$VERSION_ID"
  [ -n "$DISTRIB_ARCH" ]         && printf "Arch........: %s\n" "$DISTRIB_ARCH"
}

###############################################################################
# Utilities (no bashisms)
###############################################################################

now_ts() {
  date '+%Y-%m-%d %H:%M:%S'
}

log_info() {
  ts=$(now_ts)
  if [ "$QUIET" -eq 0 ]; then
    printf '%s [%s] [INFO] %s\n' "$ts" "$SCRIPT_NAME" "$*" | tee -a "$LOG_FILE" >/dev/null
  else
    printf '%s [%s] [INFO] %s\n' "$ts" "$SCRIPT_NAME" "$*" >>"$LOG_FILE"
  fi
}

log_warn() {
  ts=$(now_ts)
  if [ "$QUIET" -eq 0 ]; then
    printf '%s [%s] [WARN] %s\n' "$ts" "$SCRIPT_NAME" "$*" | tee -a "$LOG_FILE" >&2 >/dev/null
  else
    printf '%s [%s] [WARN] %s\n' "$ts" "$SCRIPT_NAME" "$*" >>"$LOG_FILE"
  fi
}

log_err() {
  ts=$(now_ts)
  printf '%s [%s] [ERROR] %s\n' "$ts" "$SCRIPT_NAME" "$*" | tee -a "$LOG_FILE" >&2 >/dev/null
}

log_dbg() {
  if [ "$DEBUG" -eq 1 ]; then
    ts=$(now_ts)
    if [ "$QUIET" -eq 0 ]; then
      printf '%s [%s] [DEBUG] %s\n' "$ts" "$SCRIPT_NAME" "$*" | tee -a "$LOG_FILE" >/dev/null
    else
      printf '%s [%s] [DEBUG] %s\n' "$ts" "$SCRIPT_NAME" "$*" >>"$LOG_FILE"
    fi
  fi
}

# Error and warning lines that the console should show as well: the log
# functions write to the log file only. --quiet keeps them off the
# console, except for --upgrade-check, whose status alone cannot tell a
# failed check from "no upgrades".
console_err() {
  log_err "$*"
  if [ "$QUIET" -eq 0 ] || [ "$CHECK_ONLY" -eq 1 ]; then
    printf '%s: %s\n' "$SCRIPT_NAME" "$*" >&2
  fi
}

console_warn() {
  log_warn "$*"
  [ "$QUIET" -eq 0 ] && printf '%s: %s\n' "$SCRIPT_NAME" "$*" >&2
  return 0
}

# awk functions that escape a JSON string: backslash, double quote and the
# control characters below 0x20. Call init_esc() in BEGIN.
JSON_ESC_AWK='
function init_esc(   i) {
  for (i = 1; i < 32; i++) ctl[sprintf("%c", i)] = sprintf("\\u%04x", i)
}
function esc(s,   out, i, c) {
  out = ""
  for (i = 1; i <= length(s); i++) {
    c = substr(s, i, 1)
    if (c == "\\") out = out "\\\\"
    else if (c == "\"") out = out "\\\""
    else if (c in ctl) out = out ctl[c]
    else out = out c
  }
  return out
}
'

# json_escape VALUE : VALUE as the inside of a JSON string
json_escape() {
  printf '%s\n' "$1" | awk "$JSON_ESC_AWK"'
    BEGIN { init_esc() }
    { printf "%s%s", (NR > 1 ? "\\n" : ""), esc($0) }'
}

emit_jsonl() {
  # Emits a single JSON line event if --jsonl is active
  if [ "$JSONL_STREAM" -eq 1 ]; then
    printf '{'
    first=1
    for kv in "$@"; do
      key=${kv%%=*}
      val=${kv#*=}
      esc=$(json_escape "$val")
      if [ $first -eq 0 ]; then printf ','; fi
      printf '"%s":"%s"' "$key" "$esc"
      first=0
    done
    printf '}\n'
  fi
}

append_nl() {
  var="$1"
  line="$2"
  case "$var" in
    UPGR_LIST|SKIPPED_LIST|UPGRADED_LIST|FAILED_LIST|BACKED_UP_LIST|REMOVED_LIST|INSTALLED_LIST)
      # Only variable names reach eval; the value is never parsed as code.
      eval "cur=\${$var}"
      if [ -z "$cur" ]; then
        eval "$var=\$line"
      else
        eval "$var=\$cur\$NL\$line"
      fi
      ;;
    *)
      log_err "Invalid variable name in append_nl: $var"
      return 1
      ;;
  esac
}

trim_space() {
  s=$1
  while [ -n "$s" ] && [ "${s# }" != "$s" ]; do s=${s# }; done
  while [ -n "$s" ] && [ "${s% }" != "$s" ]; do s=${s% }; done
  printf '%s' "$s"
}

have_cmd() {
  command -v "$1" >/dev/null 2>&1
}

# A name that may be passed to opkg: letters, digits, '+', '-', '.', '_',
# starting with a letter or digit (so it can never be read as an option).
valid_pkg_name() {
  case "$1" in
    ''|[!A-Za-z0-9]*|*[!A-Za-z0-9+._-]*) return 1 ;;
  esac
  return 0
}

# Pretty-print upgrade list as ASCII table (ported from tavinus)
# Input: pipe-separated lines "name|old|new"
print_table() {
  list=$1
  [ -z "$list" ] && return 0
  printf '%s\n' "$list" | awk -F'|' '
function rep(c, n) { s=sprintf("%" n "s",""); gsub(/ /,c,s); return s }
BEGIN { max[1]=7; max[2]=7; max[3]=7; j=0 }
{
  l[j,0]=$1; l[j,1]=$2; l[j,2]=$3; j++
  for(i=1;i<=3;i++) if(length($i)>max[i]) max[i]=length($i)
}
function div() { printf "+-----+%s+%s+%s+\n", rep("-",max[1]+2), rep("-",max[2]+2), rep("-",max[3]+2) }
function hdr() { printf "| %3s | %-" max[1] "s | %-" max[2] "s | %-" max[3] "s |\n", "#", "Package", "Current", "Update" }
END {
  div(); hdr(); div()
  for(i=0;i<j;i++)
    printf "| %3d | %-" max[1] "s | %-" max[2] "s | %-" max[3] "s |\n", i+1, l[i,0], l[i,1], l[i,2]
  div()
}'
}

###############################################################################
# Locking
###############################################################################

# create_pid_file FILE : creates FILE holding this pid, complete or not
# at all. The pid goes to a temporary file beside it first, which a hard
# link puts in place; ln fails when FILE exists, so of two starters only
# one succeeds, and FILE is never seen empty. The temporary file is
# removed in every case.
create_pid_file() {
  [ -d "$1" ] && return 1
  pid_tmp="$1.$$"
  if ! printf '%s\n' "$$" >"$pid_tmp" 2>/dev/null; then
    rm -f "$pid_tmp" 2>/dev/null
    return 1
  fi
  ln "$pid_tmp" "$1" 2>/dev/null
  pid_rc=$?
  rm -f "$pid_tmp" 2>/dev/null
  return $pid_rc
}

# is_live_pid TEXT : TEXT is a positive decimal number naming a running
# process. "kill -0 0" or "kill -0 -1" would test this process group or
# every process and always succeed, so nothing else reaches kill.
is_live_pid() {
  case "$1" in
    ''|*[!0-9]*|0*) return 1 ;;
  esac
  kill -0 "$1" 2>/dev/null
}

acquire_lock() {
  if have_cmd lock; then
    lock -n "$LOCK_FILE" || { log_err "Another instance is running (lock busy)."; exit 1; }
    LOCK_HELD=1
    return 0
  fi
  if create_pid_file "$LOCK_FILE"; then
    LOCK_HELD=1
    return 0
  fi
  if [ ! -e "$LOCK_FILE" ]; then
    log_err "Cannot create lockfile $LOCK_FILE."
    exit 1
  fi
  pid=$(cat "$LOCK_FILE" 2>/dev/null)
  if is_live_pid "$pid"; then
    log_err "Another instance is running (pid $pid)."
    exit 1
  fi
  take_over_lock "$pid"
}

# take_over_lock SEEN : replaces a stale lock (dead pid, or content that is
# no pid) whose content was SEEN. Only the starter that creates
# LOCK_FILE.takeover may do so, and it removes the lock only if it still
# holds SEEN; two starters that saw the same stale lock can therefore
# not both remove and create it. A takeover file whose owner is dead is
# removed, but that start still ends: the next one may take over.
take_over_lock() {
  seen=$1
  takeover="$LOCK_FILE.takeover"
  if ! create_pid_file "$takeover"; then
    owner=$(cat "$takeover" 2>/dev/null)
    if [ -e "$takeover" ] && ! is_live_pid "$owner"; then
      log_warn "Removing a takeover file left by a dead process (content '$owner')."
      [ "$(cat "$takeover" 2>/dev/null)" = "$owner" ] && rm -f "$takeover"
    fi
    log_err "Another instance is taking over the lock."
    exit 1
  fi
  TAKEOVER_HELD=1
  if [ -e "$LOCK_FILE" ]; then
    if [ "$(cat "$LOCK_FILE" 2>/dev/null)" != "$seen" ]; then
      log_err "Another instance took the lock first."
      exit 1
    fi
    log_warn "Removing stale lock (content '$seen')."
    rm -f "$LOCK_FILE" 2>/dev/null
  fi
  if create_pid_file "$LOCK_FILE"; then
    LOCK_HELD=1
  fi
  rm -f "$takeover" 2>/dev/null
  TAKEOVER_HELD=0
  [ "$LOCK_HELD" -eq 1 ] && return 0
  log_err "Another instance took the lock first."
  exit 1
}

release_lock() {
  # A refused instance must not release the lock of the running one.
  [ "$LOCK_HELD" -eq 1 ] || return 0
  LOCK_HELD=0
  if have_cmd lock; then
    # The lock utility keeps its file; removing it could break the lock
    # of an instance that is waiting for it.
    lock -u "$LOCK_FILE" 2>/dev/null || true
    return 0
  fi
  rm -f "$LOCK_FILE" 2>/dev/null || true
}

###############################################################################
# Backup/Restore Functions (config files only)
###############################################################################

start_transaction() {
  TRANSACTION_ID=$(date +%Y%m%d-%H%M%S)
  TRANSACTION_ACTIVE=1
  mkdir -p "$BACKUP_DIR" || { log_err "Cannot create backup dir"; return 1; }
  opkg list-installed > "$BACKUP_DIR/transaction-${TRANSACTION_ID}.list" 2>/dev/null || true
  log_info "Started transaction $TRANSACTION_ID"
  emit_jsonl event=transaction_start id="$TRANSACTION_ID"
}

commit_transaction() {
  if [ "$TRANSACTION_ACTIVE" -eq 0 ]; then return; fi
  TRANSACTION_ACTIVE=0
  if [ "$KEEP_BACKUPS" -eq 0 ]; then
    rm -rf "$BACKUP_DIR"/backup-${TRANSACTION_ID}-* 2>/dev/null || true
    rm -f "$BACKUP_DIR"/transaction-${TRANSACTION_ID}.list 2>/dev/null || true
  fi
  log_info "Committed transaction $TRANSACTION_ID"
  emit_jsonl event=transaction_commit id="$TRANSACTION_ID"
}

rollback_transaction() {
  if [ "$TRANSACTION_ACTIVE" -eq 0 ]; then return; fi
  log_warn "Rolling back transaction $TRANSACTION_ID (configs only)..."
  emit_jsonl event=rollback_start id="$TRANSACTION_ID"
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    pkg=${line%%|*}
    backup_path=${line#*|}
    if [ -f "$backup_path/configs.tar.gz" ]; then
      log_info "Restoring configs for $pkg..."
      tar -xzf "$backup_path/configs.tar.gz" -C / 2>/dev/null || log_warn "Failed to restore $pkg configs"
    fi
  done <<EOF
$BACKED_UP_LIST
EOF
  TRANSACTION_ACTIVE=0
  log_warn "Rollback completed (configs restored; packages not reverted)"
  emit_jsonl event=rollback_complete id="$TRANSACTION_ID"
}

backup_package() {
  [ "$BACKUP_ENABLED" -eq 0 ] && return 0
  [ "$DRY_RUN" -eq 1 ] && return 0
  pkg=$1
  [ -z "$TRANSACTION_ID" ] && return 0
  backup_path="$BACKUP_DIR/backup-${TRANSACTION_ID}-${pkg}"
  mkdir -p "$backup_path" || return 1
  opkg info "$pkg" > "$backup_path/info.txt" 2>/dev/null || true
  config_files=$(opkg files "$pkg" 2>/dev/null | grep '^/etc/' || true)
  [ -z "$config_files" ] && return 0
  tmpdir="$backup_path/relroot"
  mkdir -p "$tmpdir" || true
  printf '%s\n' "$config_files" | while IFS= read -r f; do
    [ -f "$f" ] || continue
    d="$tmpdir$(dirname "$f")"
    mkdir -p "$d" 2>/dev/null || true
    cp -p "$f" "$d/" 2>/dev/null || true
  done
  ( cd "$tmpdir" && tar -czf "$backup_path/configs.tar.gz" . ) 2>/dev/null || true
  rm -rf "$tmpdir"
  append_nl BACKED_UP_LIST "${pkg}|${backup_path}"
  log_dbg "Backed up configs for $pkg"
  return 0
}

###############################################################################
# System & prereq checks
###############################################################################

ensure_root() {
  uid=$(id -u 2>/dev/null || echo 1)
  if [ "$uid" -ne 0 ]; then
    log_err "Must be run as root."
    exit 1
  fi
}

check_binaries() {
  have_cmd opkg || { log_err "opkg not found."; exit 1; }
  have_cmd df || { log_err "df not found."; exit 1; }
}

check_resources() {
  mount_point="/"
  if [ -d "/overlay" ]; then mount_point="/overlay"; fi
  fs_line=$(df -P "$mount_point" 2>/dev/null | awk 'NR==2{print $4 " " $6}')
  free_kb=$(printf '%s\n' "$fs_line" | awk '{print $1}')
  mp=$(printf '%s\n' "$fs_line" | awk '{print $2}')
  [ -z "$free_kb" ] && free_kb=0
  if [ "$free_kb" -lt "$MIN_FREE_SPACE_KB" ]; then
    log_err "Insufficient disk space on $mp: ${free_kb}KB free (need ${MIN_FREE_SPACE_KB}KB)."
    exit 1
  fi
  log_info "Disk space OK: ${free_kb}KB free on $mp."
  if [ -r /proc/meminfo ]; then
    avail=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo 2>/dev/null)
    [ -z "$avail" ] && avail=$(awk '/^MemFree:/{print $2}' /proc/meminfo 2>/dev/null)
    if [ -n "$avail" ] && [ "$avail" -lt "$MIN_FREE_MEMORY_KB" ]; then
      log_warn "Low memory: ${avail}KB available (recommended >= ${MIN_FREE_MEMORY_KB}KB)."
    else
      log_info "Memory OK: ${avail:-unknown}KB available."
    fi
  fi
}

check_network() {
  if have_cmd ping; then
    ping -c 1 -w 3 downloads.openwrt.org >/dev/null 2>&1 || ping -c 1 -w 3 8.8.8.8 >/dev/null 2>&1 || {
      log_warn "Network check failed (continuing, opkg may fail)."
      return 0
    }
    log_info "Network reachable."
  fi
}



###############################################################################
# opkg configuration
###############################################################################

# opkg_conf_sets_no_recommends : does opkg's configuration switch recommended
# packages off? opkg turns a boolean option on whenever a line names it,
# whatever value follows, and prints "Duplicate boolean option" on every
# call whose command line names it again.
opkg_conf_sets_no_recommends() {
  for conf in "$OPKG_CONF_DIR"/*.conf "$OPKG_CONF"; do
    [ -f "$conf" ] || continue
    awk '
      /^[[:space:]]*#/ { next }
      $1 == "option" && $2 == "no_install_recommends" { found = 1 }
      END { exit found ? 0 : 1 }
    ' "$conf" 2>/dev/null && return 0
  done
  return 1
}

###############################################################################
# Feed URL inspection + DNS/HTTP fallback
###############################################################################


list_feed_urls() {
  files=""
  [ -d "$OPKG_CONF_DIR" ] && files="$files $OPKG_CONF_DIR/*.conf"
  [ -f "$OPKG_CONF" ] && files="$files $OPKG_CONF"
  [ -z "$files" ] && return 0
  # shellcheck disable=SC2086
  awk '
    /^[[:space:]]*#/ { next }
    $1 ~ /^src/ {
      # formats: src <name> <url>  OR  src/gz <name> <url>
      url=$3
      if (url ~ /^https?:\/\//) print url
    }
  ' $files 2>/dev/null | sort -u
}

http_head_ok() {
  u=$1
  if have_cmd curl; then
    CURL_CA_BUNDLE='' curl -Is --connect-timeout 5 --max-time 10 "$u" >/dev/null 2>&1
    return $?
  fi
  if have_cmd wget; then
    wget --spider -T 10 -q "$u" >/dev/null 2>&1
    return $?
  fi
  return 1
}

resolve_host_ip() {
  h=$1
  if have_cmd getent; then
    ip=$(getent ahostsv4 "$h" 2>/dev/null | awk 'NR==1{print $1}')
    [ -n "$ip" ] && { printf '%s
' "$ip"; return 0; }
  fi
  if have_cmd ping; then
    ip=$(ping -n -c1 -w2 "$h" 2>/dev/null | head -n1 | cut -d '(' -f2 | cut -d ')' -f1)
    [ -n "$ip" ] && { printf '%s
' "$ip"; return 0; }
  fi
  return 1
}

# Splits with parameter expansion, so IFS stays as it is for the caller.
validate_ipv4() {
  ip=$1
  case "$ip" in
    ''|*[!0-9.]*|.*|*.|*..*) return 1 ;;
  esac
  octets=0
  rest=$ip.
  while [ -n "$rest" ]; do
    octet=${rest%%.*}
    rest=${rest#*.}
    octets=$((octets + 1))
    [ "$octets" -gt 4 ] && return 1
    [ ${#octet} -gt 3 ] && return 1
    [ "$octet" -gt 255 ] && return 1
  done
  [ "$octets" -eq 4 ]
}

ensure_hosts_entry() {
  ip=$1
  h=$2
  hosts=$HOSTS_FILE

  if ! validate_ipv4 "$ip"; then
    log_warn "Invalid IPv4 address: $ip"
    return 1
  fi

  if [ ! -w "$hosts" ]; then
    log_warn "Cannot write $hosts (no permission)."
    return 1
  fi

  if ! grep -Eq "^[[:space:]]*$ip[[:space:]]+$h([[:space:]]|$)" "$hosts"; then
    if [ $HOSTS_BACKUP_DONE -eq 0 ]; then
      cp -f "$hosts" "${hosts}.opkg-upgrade.bak" 2>/dev/null && HOSTS_BACKUP_DONE=1
      [ $HOSTS_BACKUP_DONE -eq 1 ] && log_info "Backed up $hosts to ${hosts}.opkg-upgrade.bak"
    fi
    printf '%s	%s
' "$ip" "$h" >>"$hosts"
    log_warn "Added hosts entry: $ip $h"
    emit_jsonl event=hosts_added host="$h" ip="$ip"
  fi
  return 0
}

check_feeds_network() {
  feeds=$(list_feed_urls)
  [ -z "$feeds" ] && { log_info "No feed URLs found in /etc/opkg"; return 0; }

  failed=0
  fixed=0

  OLD_IFS=$IFS
  IFS='
'
  for url in $feeds; do
    IFS=$OLD_IFS
    [ -n "$url" ] || continue
    scheme=${url%%://*}
    rest=${url#*://}
    host=${rest%%/*}
    path=${rest#*/}
    [ "$path" = "$rest" ] && path=""

    case "$host" in
      *:*) host_only=${host%%:*}; host_port=${host##*:} ;;
      *)   host_only=$host; host_port="";;
    esac

    log_info "Probing feed: $url"
    if http_head_ok "$url"; then
      log_info "Feed reachable: $host"
      continue
    fi

    log_warn "Feed NOT reachable: $url"
    failed=$((failed+1))

    if [ "$FALLBACK_NET" -ne 1 ]; then
      log_warn "Fallback disabled (--fallback not set); will abort before upgrade."
      continue
    fi

    ip=$(resolve_host_ip "$host_only" || true)
    if [ -n "$ip" ]; then
      log_warn "Host $host_only resolved via ping/getent to $ip"
      emit_jsonl event=host_resolved host="$host_only" ip="$ip" method=fallback

      # Secondary reachability test via IP, same port/path
      if [ -n "$host_port" ]; then
        test_url="$scheme://$ip:$host_port/$path"
      else
        test_url="$scheme://$ip/$path"
      fi
      if http_head_ok "$test_url"; then
        log_info "Feed reachable via IP: $test_url"
      else
        log_warn "IP reachability test failed: $test_url"
      fi

      if [ "$FALLBACK_HOSTS" -eq 1 ]; then
        if ensure_hosts_entry "$ip" "$host_only"; then
          if http_head_ok "$url"; then
            log_info "Success after $HOSTS_FILE remediation for $host_only"
            fixed=$((fixed+1))
          else
            log_warn "Still unreachable after $HOSTS_FILE remediation: $url"
          fi
        else
          log_warn "Could not add $HOSTS_FILE entry for $host_only"
        fi
      else
        log_warn "Skipping $HOSTS_FILE write (enable with --fallback-hosts). Try: echo \"$ip $host_only\" >> $HOSTS_FILE"
      fi
    else
      log_warn "Unable to resolve $host_only via ping/getent (no IP)."
    fi
  done
  IFS=$OLD_IFS

  if [ "$failed" -gt 0 ]; then
    if [ "$FALLBACK_NET" -eq 1 ] && [ "$fixed" -gt 0 ]; then
      log_info "Re-checking feeds after remediation…"
      all_ok=1
      OLD_IFS=$IFS
      IFS='
'
      for url2 in $feeds; do
        IFS=$OLD_IFS
        [ -z "$url2" ] && continue
        if ! http_head_ok "$url2"; then
          all_ok=0
          break
        fi
      done
      IFS=$OLD_IFS
      if [ $all_ok -eq 1 ]; then
        log_info "All feeds reachable after remediation."
        return 0
      fi
    fi

    log_err "One or more feeds remain unreachable. Aborting to avoid a broken state."
    log_warn "Hints: check DNS (resolv.conf/dnsmasq/router), firewall, or add a static hosts entry."
    log_warn "You can allow automatic remediation with: --fallback --fallback-hosts"
    exit 1
  fi

  return 0
}

###############################################################################
# opkg operations
###############################################################################

opkg_update() {
  log_info "Refreshing package lists (opkg update)..."
  out=$(opkg update 2>&1)
  rc=$?
  printf '%s\n' "$out" >>"$LOG_FILE"
  [ "$QUIET" -eq 0 ] && printf '%s\n' "$out"
  if [ $rc -ne 0 ]; then
    log_err "opkg update failed (rc=$rc)."
    exit 1
  fi
}

# Runs "opkg configure"; its output goes to the log only, because the GUI
# reads any "Collected errors:" on stdout as a failed run. Sets rc.
run_configure() {
  out=$(opkg configure 2>&1)
  rc=$?
  [ -n "$out" ] && printf '%s\n' "$out" >>"$LOG_FILE"
  return $rc
}

# Configures packages that an interrupted run left unpacked but not
# configured. Called once the run may change the system, at most once per
# run. A failure is not fatal here: the upgrades may bring what was
# missing, and retry_configure tries again after them.
finish_interrupted() {
  [ -n "$CONFIGURE_STATE" ] && return 0
  log_info "Configuring packages left over by an interrupted run (opkg configure)..."
  if run_configure; then
    CONFIGURE_STATE=ok
  else
    CONFIGURE_STATE=failed
    log_warn "opkg configure failed (rc=$rc); trying again after the upgrades."
  fi
}

# Second "opkg configure" of the run, after the upgrades, the removals and
# the licence packages, when the first one or the call that installed the
# licence packages failed; a failure counts as a failed package.
retry_configure() {
  [ "$CONFIGURE_STATE" = failed ] || return 0
  log_info "Configuring left-over packages again (opkg configure)..."
  if run_configure; then
    CONFIGURE_STATE=ok
    log_info "OK: opkg configure"
    return 0
  fi
  CONFIGURE_STATE=failed_again
  log_err "The second opkg configure failed (rc=$rc)."
  append_nl FAILED_LIST "opkg-configure|||configure_failed"
  emit_jsonl event=configure package=opkg-configure status=fail reason=configure_failed
  return 1
}

parse_list_upgradable() {
  UPGR_LIST=""
  SKIPPED_LIST=""

  out=$(opkg list-upgradable 2>&1)
  rc=$?
  printf '%s\n' "$out" >>"$LOG_FILE"
  # Without the list nothing can be decided; an empty list would end the
  # run as "up to date" (or --upgrade-check as "no upgrades").
  if [ $rc -ne 0 ]; then
    console_err "opkg list-upgradable failed (rc=$rc)."
    exit 1
  fi
  [ "$DEBUG" -eq 1 ] && [ "$QUIET" -eq 0 ] && printf '%s\n' "$out"

  while IFS= read -r line; do
    [ -z "$line" ] && continue
    case "$line" in
      " * "*)
        # Error details of opkg; never a package line.
        log_warn "$line"
        continue
        ;;
      "Not selecting "*)
        # Not selecting <name> <ver> as installing it would break existing dependencies.
        tmp=${line#Not selecting }
        tmp=${tmp%% as *}
        pname=${tmp% *}
        pver=${tmp##* }
        pname=$(trim_space "$pname"); pver=$(trim_space "$pver")
        if ! valid_pkg_name "$pname"; then
          log_warn "Skipping malformed line of opkg list-upgradable: $line"
          continue
        fi
        append_nl SKIPPED_LIST "${pname}|${pver}|dependency_conflict"
        log_warn "Skipping $pname ($pver): would break dependencies."
        emit_jsonl event=skip package="$pname" new="$pver" reason=dependency_conflict
        continue
        ;;
      "Not downgrading "*)
        # Not downgrading package <name> on root from <from_ver> to <to_ver>.
        tmp=${line#Not downgrading package }
        pname=${tmp%% on root*}
        pname=$(trim_space "$pname")
        if ! valid_pkg_name "$pname"; then
          log_warn "Skipping malformed line of opkg list-upgradable: $line"
          continue
        fi
        from_ver="installed"
        to_ver="repository"
        if printf '%s' "$line" | grep -q " from .* to "; then
          from_ver=$(printf '%s' "$line" | sed -n 's/.*from \([^ ]*\) to.*/\1/p')
          to_ver=$(printf '%s' "$line" | sed -n 's/.*to \([^ ]*\)\.$/\1/p')
        fi
        if [ "$ALLOW_DOWNGRADES" -eq 1 ]; then
          append_nl UPGR_LIST "${pname}|${from_ver}|${to_ver}"
          log_info "Allowing downgrade: $pname (${from_ver} -> ${to_ver})"
          emit_jsonl event=queue package="$pname" old="$from_ver" new="$to_ver" mode=downgrade
        else
          append_nl SKIPPED_LIST "${pname}|${to_ver}|downgrade_prevented"
          log_warn "Skipping $pname: downgrade prevented (${from_ver} -> ${to_ver})"
          emit_jsonl event=skip package="$pname" new="$to_ver" reason=downgrade_prevented
        fi
        continue
        ;;
      "Collected errors:"*|"Multiple packages providing "*|"WARNING:"*|"ERROR:"*)
        log_warn "$line"
        continue
        ;;
      *)
        case "$line" in
          *" - "*)
            pkg=${line%% -*}
            rest=${line#* - }
            old=${rest%% -*}
            new=${rest#* - }
            old=$(printf '%s' "$old" | awk '{print $1}')
            new=$(printf '%s' "$new" | awk '{print $1}')
            pkg=$(trim_space "$pkg"); old=$(trim_space "$old"); new=$(trim_space "$new")
            [ -z "$pkg" ] && { log_dbg "Ignoring unparsable line: $line"; continue; }
            if ! valid_pkg_name "$pkg"; then
              log_warn "Skipping malformed line of opkg list-upgradable: $line"
              continue
            fi
            case "$pkg" in
              kernel|kernel-*|kmod-*)
                if [ "$SKIP_KMOD" -eq 1 ]; then
                  append_nl SKIPPED_LIST "${pkg}|${new}|kernel_module"
                  log_warn "Skipping $pkg: kernel/kmod auto-upgrades disabled"
                  emit_jsonl event=skip package="$pkg" new="$new" reason=kernel_module
                  continue
                fi
              ;;
            esac
            append_nl UPGR_LIST "${pkg}|${old}|${new}"
            ;;
          *)
            log_dbg "Ignoring line (no fields): $line"
            ;;
        esac
        ;;
    esac
  done <<EOF
$out
EOF
  return 0
}

# Moves the packages named in PRIORITY_PKGS to the front of UPGR_LIST, in
# the order given there; all others keep the order opkg listed them in.
# Names that are not upgradable are ignored.
order_upgrades() {
  [ -z "$PRIORITY_PKGS" ] && return 0
  [ -z "$UPGR_LIST" ] && return 0
  UPGR_LIST=$(printf '%s\n' "$UPGR_LIST" | awk -F'|' -v prio="$PRIORITY_PKGS" '
    { line[NR] = $0; name[NR] = $1 }
    END {
      n = split(prio, p, " ")
      for (i = 1; i <= n; i++)
        for (j = 1; j <= NR; j++)
          if (!used[j] && name[j] == p[i]) { print line[j]; used[j] = 1 }
      for (j = 1; j <= NR; j++)
        if (!used[j]) print line[j]
    }')
}

# Remembers the packages opkg removed while it upgraded another one (an
# orphaned dependency, a replaced package). Only opkg's own line counts,
# exactly as it prints it at column 0:
# "Removing <name> (<version>) from <dest>...". Maintainer scripts print
# their own text into the same output. Call it only for an upgrade that
# ended with status 0: opkg prints the line before the removal is done.
note_opkg_removals() {
  gone=$(printf '%s\n' "$1" | sed -n 's/^Removing \([^ ]*\) ([^ )]*) from [^ ]*\.\.\.$/\1/p')
  [ -z "$gone" ] && return 0
  while IFS= read -r gone_name; do
    valid_pkg_name "$gone_name" || continue
    case " $OPKG_REMOVED " in
      *" $gone_name "*) continue ;;
    esac
    OPKG_REMOVED="${OPKG_REMOVED:+$OPKG_REMOVED }$gone_name"
    log_info "opkg removed $gone_name during this run"
  done <<EOF
$gone
EOF
}

# skip_upgrade NAME NEW REASON TEXT : records a package of the upgrade list
# that is left out
skip_upgrade() {
  log_info "Skipping $1: $4"
  append_nl SKIPPED_LIST "$1|$2|$3"
  emit_jsonl event=skip package="$1" new="$2" reason="$3"
}

do_upgrade_one() {
  pkg=$1; old=$2; new=$3
  log_info "Upgrading: $pkg ($old -> $new)"
  emit_jsonl event=start package="$pkg" old="$old" new="$new"

  if [ "$DRY_RUN" -eq 1 ]; then
    log_info "[dry-run] Would upgrade $pkg"
    append_nl UPGRADED_LIST "${pkg}|${old}|${new}"
    emit_jsonl event=finish package="$pkg" status=dryrun
    return 0
  fi

  backup_package "$pkg"

  # Unquoted on purpose: empty without the option, so the call is unchanged.
  rec_opt=""
  [ "$NO_RECOMMENDS" -eq 1 ] && [ "$CONF_NO_RECOMMENDS" -eq 0 ] &&
    rec_opt="--no-install-recommends"

  out=$(opkg $rec_opt upgrade "$pkg" 2>&1)
  rc=$?
  printf '%s\n' "$out" >>"$LOG_FILE"
  [ $rc -eq 0 ] && note_opkg_removals "$out"

  # opkg 0.5.0 refuses a downgrade with status 0, so the output decides.
  refused=0
  case "$out" in
    *"Not downgrading "*|*"forbidden downgrade"*) refused=1 ;;
  esac

  if [ $refused -eq 1 ] && [ "$ALLOW_DOWNGRADES" -eq 1 ]; then
    log_warn "Retry with --force-downgrade for $pkg"
    out2=$(opkg $rec_opt install --force-downgrade "$pkg" 2>&1)
    rc2=$?
    printf '%s\n' "$out2" >>"$LOG_FILE"
    [ $rc2 -eq 0 ] && note_opkg_removals "$out2"
    if [ $rc2 -eq 0 ]; then
      # The refused first attempt stays in the log only.
      [ "$QUIET" -eq 0 ] && printf '%s\n' "$out2"
      log_info "OK (forced downgrade): $pkg"
      append_nl UPGRADED_LIST "${pkg}|${old}|${new}"
      emit_jsonl event=finish package="$pkg" status=ok_downgrade
      return 0
    fi
    [ "$QUIET" -eq 0 ] && printf '%s\n%s\n' "$out" "$out2"
    out=$out2; rc=$rc2
  else
    [ "$QUIET" -eq 0 ] && printf '%s\n' "$out"
    if [ $rc -eq 0 ] && [ $refused -eq 1 ]; then
      log_warn "Skipping $pkg: downgrade prevented"
      append_nl SKIPPED_LIST "${pkg}|${new}|downgrade_prevented"
      emit_jsonl event=finish package="$pkg" status=skipped reason=downgrade_prevented
      return 0
    fi
    if [ $rc -eq 0 ]; then
      log_info "OK: $pkg"
      append_nl UPGRADED_LIST "${pkg}|${old}|${new}"
      emit_jsonl event=finish package="$pkg" status=ok
      return 0
    fi
  fi

  reason="failed"
  case "$out" in
    *"Not selecting "*)
      reason="dependency_conflict" ;;
    *"No space left on device"*)
      reason="no_space" ;;
    *"cannot install"*)
      reason="cannot_install" ;;
    *"not installed"*)
      reason="not_installed" ;;
    *"Not downgrading "*|*"forbidden downgrade"*)
      reason="downgrade_prevented" ;;
  esac

  log_err "FAILED: $pkg ($reason)"
  append_nl FAILED_LIST "${pkg}|${old}|${new}|${reason}"
  emit_jsonl event=finish package="$pkg" status=fail reason="$reason"
  return 1
}

perform_upgrades() {
  count=0
  fail_count=0

  if [ "$BACKUP_ENABLED" -eq 1 ] && [ "$DRY_RUN" -eq 0 ]; then
    start_transaction || log_warn "Failed to start transaction"
  fi

  while IFS= read -r line; do
    [ -z "$line" ] && continue
    pkg=${line%%|*}
    rest=${line#*|}
    old=${rest%%|*}
    new=${rest##*|}
    # Upgrading what the removal list removes afterwards, or what opkg
    # already removed during an earlier upgrade, would only fail or waste
    # space.
    case " $RM_WANTED " in
      *" $pkg "*)
        skip_upgrade "$pkg" "$new" to_be_removed "named in the removal list"
        continue
        ;;
    esac
    case " $OPKG_REMOVED " in
      *" $pkg "*)
        skip_upgrade "$pkg" "$new" removed_by_opkg "removed by opkg during this run"
        continue
        ;;
    esac
    if do_upgrade_one "$pkg" "$old" "$new"; then
      :
    else
      fail_count=$((fail_count + 1))
      if [ "$ASSUME_YES" -eq 0 ] && [ -t 0 ]; then
        printf "Package %s failed. Continue? [y/N] " "$pkg"
        read -r a
        case "$a" in
          y|Y|yes|YES) ;;
          *)
            log_info "Aborted by user after failure."
            rollback_transaction
            exit 1
            ;;
        esac
      fi
    fi
    count=$((count + 1))
  done <<EOF
$UPGR_LIST
EOF

  if [ "$fail_count" -eq 0 ]; then
    commit_transaction
  else
    log_warn "Some upgrades failed, keeping backups under $BACKUP_DIR"
  fi

  log_dbg "Processed $count candidate(s), $fail_count failed."
}

# A list given with --removal-list must exist; checked before anything
# else, so a mistyped path ends the run before it changes anything. The
# default list may be missing.
check_removal_list_path() {
  if [ "$REMOVAL_LIST_GIVEN" -eq 1 ] && [ ! -e "$REMOVAL_LIST" ]; then
    console_err "Removal list $REMOVAL_LIST does not exist."
    exit 1
  fi
}

# Reads the names of REMOVAL_LIST into RM_WANTED. Called before the
# upgrades, so that the upgrade loop can leave them out, and again by
# process_removals, because an upgrade may have brought a new list. Only
# well-formed names (letters, digits, '+', '-', '.', '_', starting with a
# letter or digit) are kept; other lines are skipped with a warning. A
# list that exists must be readable; that failure is recorded once.
read_removal_list() {
  RM_WANTED=""
  if [ ! -e "$REMOVAL_LIST" ]; then
    log_dbg "No removal list at $REMOVAL_LIST"
    return 0
  fi
  if [ ! -f "$REMOVAL_LIST" ] || [ ! -r "$REMOVAL_LIST" ]; then
    [ "$RM_LIST_UNREADABLE" -eq 1 ] && return 1
    RM_LIST_UNREADABLE=1
    log_err "Cannot read removal list $REMOVAL_LIST; it is not applied."
    append_nl FAILED_LIST "removal-list|||unreadable"
    emit_jsonl event=remove package=removal-list status=fail reason=unreadable
    return 1
  fi

  rm_wanted=""
  # Strip comments and surrounding whitespace (including CR) per line.
  rm_entries=$(sed -e 's/#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$REMOVAL_LIST")
  while IFS= read -r rm_name; do
    [ -z "$rm_name" ] && continue
    if ! valid_pkg_name "$rm_name"; then
      log_warn "Skipping malformed entry in $REMOVAL_LIST: $rm_name"
      continue
    fi
    case " $rm_wanted " in
      *" $rm_name "*) continue ;;
    esac
    rm_wanted="${rm_wanted:+$rm_wanted }$rm_name"
  done <<EOF
$rm_entries
EOF
  RM_WANTED=$rm_wanted
}

# Removes the installed packages named in REMOVAL_LIST, read anew: the
# upgrades may have replaced the list. Runs after the upgrades, so a
# package an upgrade already replaced is no longer installed and is left
# alone.
process_removals() {
  read_removal_list
  rm_wanted=$RM_WANTED
  [ -z "$rm_wanted" ] && return 0

  # Without the installed list nothing can be decided; treating every name
  # as "not installed" would end the run as successful although the list
  # was never applied.
  rm_out=$(opkg list-installed 2>>"$LOG_FILE")
  rc=$?
  if [ $rc -ne 0 ]; then
    log_err "opkg list-installed failed (rc=$rc); removal list $REMOVAL_LIST not applied."
    append_nl FAILED_LIST "${REMOVAL_LIST}|||list_installed_failed"
    return 1
  fi
  # A line of the list starts with "NAME - VERSION"; the further lines of
  # a description start with a blank and name no package.
  rm_installed=$(printf '%s\n' "$rm_out" | awk '/^[^[:space:]]/ {print $1}')

  rm_todo=""
  for rm_name in $rm_wanted; do
    case "$NL$rm_installed$NL" in
      *"$NL$rm_name$NL"*) rm_todo="${rm_todo:+$rm_todo }$rm_name" ;;
      *) log_dbg "Not installed, nothing to remove: $rm_name" ;;
    esac
  done

  [ -z "$rm_todo" ] && return 0
  log_info "Packages to remove (no longer part of the image): $rm_todo"
  if [ "$QUIET" -eq 0 ]; then
    printf '\nTo be removed (no longer part of the image):\n'
    for rm_name in $rm_todo; do
      printf '  - %s\n' "$rm_name"
    done
  fi

  if [ "$DRY_RUN" -eq 1 ]; then
    for rm_name in $rm_todo; do
      log_info "[dry-run] Would remove $rm_name"
      append_nl REMOVED_LIST "$rm_name"
      emit_jsonl event=remove package="$rm_name" status=dryrun
    done
    return 0
  fi

  confirm_or_exit "Remove these packages?"
  finish_interrupted

  # opkg refuses to remove a package that an installed one depends on, so
  # the order of the list would matter. Failed removals are tried again
  # while the previous pass removed at least one package. Only the output
  # of the last attempts is shown, because the GUI reads any "Collected
  # errors:" on stdout as a failed run.
  rm_left=$rm_todo
  while [ -n "$rm_left" ]; do
    rm_failed=""
    rm_fail_out=""
    rm_progress=0
    for rm_name in $rm_left; do
      out=$(opkg remove "$rm_name" 2>&1)
      rc=$?
      printf '%s\n' "$out" >>"$LOG_FILE"
      if [ $rc -eq 0 ]; then
        [ "$QUIET" -eq 0 ] && printf '%s\n' "$out"
        log_info "Removed: $rm_name"
        append_nl REMOVED_LIST "$rm_name"
        emit_jsonl event=remove package="$rm_name" status=ok
        rm_progress=1
      else
        log_info "Removal of $rm_name failed (rc=$rc)."
        rm_failed="${rm_failed:+$rm_failed }$rm_name"
        rm_fail_out="$rm_fail_out$out$NL"
      fi
    done
    rm_left=$rm_failed
    [ "$rm_progress" -eq 1 ] || break
  done

  [ -z "$rm_left" ] && return 0
  [ "$QUIET" -eq 0 ] && printf '%s' "$rm_fail_out"
  for rm_name in $rm_left; do
    log_err "FAILED to remove: $rm_name"
    append_nl FAILED_LIST "${rm_name}|||remove_failed"
    emit_jsonl event=remove package="$rm_name" status=fail
  done
  return 1
}

###############################################################################
# Licence packages
###############################################################################

# Installed packages that get no licence package: the names
# oe-pkgdata-util glob skips when the image feature lic-pkgs adds the
# licence packages to an image.
LIC_SKIP='-locale-|^locale-base-|-dev$|-doc$|-dbg$|-staticdev$|^kernel-module-'

# lic_feed_conf : what opkg's configuration says about the feed lists,
# read as opkg 0.5.0 reads it without -f: the files $OPKG_CONF_DIR/*.conf
# in order, a value in double quotes without them. Prints "dir PATH" for
# the first "option lists_dir", "gz" when a line names the option
# compress_list_files (opkg turns a boolean on whatever value follows),
# and "src NAME" for each src or src/gz feed, a name given twice once.
lic_feed_conf() {
  set --
  for conf in "$OPKG_CONF_DIR"/*.conf; do
    [ -f "$conf" ] && set -- "$@" "$conf"
  done
  [ $# -eq 0 ] && return 0
  awk '
    /^[[:space:]]*(#|$)/ { next }
    {
      for (i = 1; i <= 3; i++) {
        t[i] = $i
        if (t[i] ~ /^".*"$/) t[i] = substr(t[i], 2, length(t[i]) - 2)
      }
    }
    t[1] == "option" && t[2] == "lists_dir" && t[3] != "" && !dir {
      dir = 1
      print "dir " t[3]
    }
    t[1] == "option" && t[2] == "compress_list_files" && !gz {
      gz = 1
      print "gz"
    }
    (t[1] == "src" || t[1] == "src/gz") && t[2] != "" && !(t[2] in src) {
      src[t[2]] = 1
      print "src " t[2]
    }
  ' "$@"
}

# lic_plan INSTALLED : sets LIC_PLAN to "install NAME" for each licence
# package the installed packages lack and "remove NAME" for each installed
# licence package none of them needs, sorted. INSTALLED is the output of
# "opkg list-installed"; the further lines of a description start with a
# blank and name no package.
#
# A package's licence package follows the rules of the image feature
# lic-pkgs as far as the feed lists show them: NAME-lic when the lists
# have that, else the licence package of the recipe in its "OE:" field,
# which is the package of that recipe named RECIPE-lic or, renamed for a
# library, providing RECIPE-lic. For a renamed package, lic-pkgs tries
# the licence package of its original name before that of the recipe;
# the lists do not tell which name that was. Packages matching LIC_SKIP
# and packages named *-lic need none.
#
# Only the licence package of a recipe in the lists is ever removed. None
# is removed that an entry of an installed package in the lists names in
# Pre-Depends, Depends or Recommends, by its name or a name it provides;
# these fields install nothing. None is removed while the list of a
# configured feed is missing.
#
# The lists are those of the feeds in opkg's configuration, in
# OPKG_LISTS_DIR if set, else in opkg's lists_dir. Returns 1 with LIC_ERR
# and LIC_MSG set when opkg keeps them compressed or one cannot be read.
lic_plan() {
  lic_installed=$1
  LIC_PLAN=""
  LIC_ERR=""
  if ! lic_conf=$(lic_feed_conf); then
    LIC_ERR=conf_unreadable
    LIC_MSG="Reading opkg's configuration in $OPKG_CONF_DIR failed; licence packages not checked."
    return 1
  fi
  lic_dir=$OPKG_LISTS_DIR
  [ -z "$lic_dir" ] && lic_dir=$(printf '%s\n' "$lic_conf" | sed -n 's/^dir //p')
  [ -z "$lic_dir" ] && lic_dir=/var/lib/opkg/lists
  case "$NL$lic_conf$NL" in
    *"${NL}gz$NL"*)
      LIC_ERR=lists_compressed
      LIC_MSG="opkg keeps the feed lists compressed (option compress_list_files); licence packages not checked."
      return 1
      ;;
  esac
  # An awk operand "name=value" would be an assignment, not a file.
  case "$lic_dir" in
    /*) ;;
    *) lic_dir=./$lic_dir ;;
  esac

  set --
  lic_missing=0
  while IFS= read -r lic_line; do
    case "$lic_line" in
      "src "*)
        lic_list=$lic_dir/${lic_line#src }
        if [ -f "$lic_list" ]; then
          set -- "$@" "$lic_list"
        else
          log_warn "No list of the feed ${lic_line#src } in $lic_dir: packages that only this feed has count as missing from the feed lists, and the licence step removes no licence package."
          lic_missing=1
        fi
        ;;
    esac
  done <<EOF
$lic_conf
EOF

  lic_raw=$(printf '%s\n' "$lic_installed" | awk -v skip="$LIC_SKIP" -v keep_all="$lic_missing" '
    function commit(   own, n, i, pv, x) {
      if (pkg != "") {
        avail[pkg] = 1
        if (dep != "") deps[pkg] = (pkg in deps) ? (deps[pkg] "," dep) : dep
        if (oe != "") {
          recipe[pkg] = oe
          if (pkg ~ /-lic$/) {
            own = (pkg == (oe "-lic"))
            n = split(prov, pv, ",")
            for (i = 1; i <= n; i++) {
              x = pv[i]
              sub(/^[[:space:]]+/, "", x)
              sub(/[[:space:](].*$/, "", x)
              pv[i] = x
              if (x == (oe "-lic")) own = 1
            }
            if (own) {
              reclic[oe] = pkg
              islic[pkg] = 1
              licfor[pkg] = licfor[pkg] " " pkg
              for (i = 1; i <= n; i++)
                if (pv[i] != "") licfor[pv[i]] = licfor[pv[i]] " " pkg
            }
          }
        }
      }
      pkg = ""; oe = ""; prov = ""; dep = ""
    }
    function value(field,   v) {
      v = $0
      sub("^" field ":[[:space:]]*", "", v)
      sub(/[[:space:]].*$/, "", v)
      return v
    }
    FNR == 1 { commit() }
    part == "installed" { if ($0 ~ /^[^[:space:]]/) inst[$1] = 1; next }
    /^Package:/ { if (pkg != "") commit(); pkg = value("Package"); next }
    /^OE:/ { oe = value("OE"); next }
    /^Provides:/ { prov = substr($0, 10); next }
    /^(Pre-Depends|Depends|Recommends):/ {
      v = $0
      sub(/^[^:]*:/, "", v)
      dep = (dep == "") ? v : (dep "," v)
      next
    }
    /^[[:space:]]*$/ { commit(); next }
    END {
      for (p in inst) {
        if (p ~ /-lic$/ || p ~ skip) continue
        if ((p "-lic") in avail) want[p "-lic"] = 1
        else if ((p in recipe) && (recipe[p] in reclic))
          want[reclic[recipe[p]]] = 1
      }
      # Every alternative counts, as opkg counts them.
      for (p in inst) {
        n = split(deps[p], dv, "[,|]")
        for (i = 1; i <= n; i++) {
          d = dv[i]
          sub(/^[[:space:]]+/, "", d)
          sub(/[[:space:](].*$/, "", d)
          if (d in licfor) {
            m = split(licfor[d], lv, " ")
            for (j = 1; j <= m; j++) keep[lv[j]] = 1
          }
        }
      }
      for (l in want)
        if (!(l in inst)) print "install " l
      if (!keep_all)
        for (p in inst)
          if ((p in islic) && !(p in want) && !(p in keep)) print "remove " p
    }' "$@" part=installed -)
  rc=$?
  if [ $rc -eq 0 ] && [ -n "$lic_raw" ]; then
    LIC_PLAN=$(printf '%s\n' "$lic_raw" | LC_ALL=C sort)
    rc=$?
  fi
  if [ $rc -ne 0 ]; then
    LIC_ERR=lists_unreadable
    LIC_MSG="Reading the feed lists in $lic_dir failed (rc=$rc); licence packages not checked."
    return 1
  fi
  return 0
}

# lic_fail REASON MESSAGE : records that the licence packages could not be
# checked
lic_fail() {
  log_err "$2"
  append_nl FAILED_LIST "lic-packages|||$1"
  emit_jsonl event=lic-packages package=lic-packages status=fail reason="$1"
}

# process_lic_packages : with --lic-packages, installs the licence
# packages that the installed packages lack and removes those that none
# needs, as lic_plan finds them. Runs after the upgrades and the removal
# list; what opkg did is read back from the installed list.
process_lic_packages() {
  [ "$LIC_PACKAGES" -eq 1 ] || return 0

  lic_out=$(opkg list-installed 2>>"$LOG_FILE")
  rc=$?
  if [ $rc -ne 0 ]; then
    lic_fail list_installed_failed "opkg list-installed failed (rc=$rc); licence packages not checked."
    return 1
  fi
  if ! lic_plan "$lic_out"; then
    lic_fail "$LIC_ERR" "$LIC_MSG"
    return 1
  fi

  lic_add=""
  lic_drop=""
  while read -r lic_act lic_name; do
    [ -z "$lic_name" ] && continue
    if ! valid_pkg_name "$lic_name"; then
      log_warn "Skipping malformed licence package name from the feed lists: $lic_name"
      continue
    fi
    case "$lic_act" in
      install) lic_add="${lic_add:+$lic_add }$lic_name" ;;
      remove) lic_drop="${lic_drop:+$lic_drop }$lic_name" ;;
    esac
  done <<EOF
$LIC_PLAN
EOF
  [ -z "$lic_add$lic_drop" ] && return 0

  if [ -n "$lic_add" ]; then
    log_info "Licence packages to install: $lic_add"
    if [ "$QUIET" -eq 0 ]; then
      printf '\nTo be installed (licence texts of installed packages):\n'
      for lic_name in $lic_add; do
        printf '  - %s\n' "$lic_name"
      done
    fi
  fi
  if [ -n "$lic_drop" ]; then
    log_info "Licence packages to remove: $lic_drop"
    if [ "$QUIET" -eq 0 ]; then
      printf '\nTo be removed (licence texts no installed package needs):\n'
      for lic_name in $lic_drop; do
        printf '  - %s\n' "$lic_name"
      done
    fi
  fi

  if [ "$DRY_RUN" -eq 1 ]; then
    for lic_name in $lic_add; do
      log_info "[dry-run] Would install $lic_name"
      append_nl INSTALLED_LIST "$lic_name"
      emit_jsonl event=install package="$lic_name" status=dryrun
    done
    for lic_name in $lic_drop; do
      log_info "[dry-run] Would remove $lic_name"
      append_nl REMOVED_LIST "$lic_name"
      emit_jsonl event=remove package="$lic_name" status=dryrun
    done
    return 0
  fi

  confirm_or_exit "Change these licence packages?"
  finish_interrupted

  # One opkg call installs them all: licence packages depend on nothing,
  # and opkg goes on after a package it cannot install. An error while
  # opkg removes one package of a call stops the removal of the rest, so
  # each is removed on its own. The installed list read afterwards tells
  # which changes failed.
  if [ -n "$lic_add" ]; then
    rec_opt=""
    [ "$NO_RECOMMENDS" -eq 1 ] && [ "$CONF_NO_RECOMMENDS" -eq 0 ] &&
      rec_opt="--no-install-recommends"
    out=$(opkg $rec_opt install $lic_add 2>&1)
    rc=$?
    printf '%s\n' "$out" >>"$LOG_FILE"
    [ "$QUIET" -eq 0 ] && printf '%s\n' "$out"
    log_dbg "opkg install of the licence packages ended with status $rc"
    # The installed list also names a package opkg unpacked but could not
    # configure, so a failed call gets the second opkg configure.
    if [ $rc -ne 0 ] && [ "$CONFIGURE_STATE" = ok ]; then
      CONFIGURE_STATE=failed
      log_warn "opkg install of the licence packages failed (rc=$rc); opkg configure runs again at the end of the run."
    fi
  fi
  for lic_name in $lic_drop; do
    out=$(opkg remove "$lic_name" 2>&1)
    rc=$?
    printf '%s\n' "$out" >>"$LOG_FILE"
    [ "$QUIET" -eq 0 ] && printf '%s\n' "$out"
    log_dbg "opkg remove $lic_name ended with status $rc"
  done

  lic_after=$(opkg list-installed 2>>"$LOG_FILE")
  rc=$?
  if [ $rc -ne 0 ]; then
    lic_fail list_installed_failed "opkg list-installed failed (rc=$rc); the licence packages could not be checked."
    return 1
  fi
  # A line of the list starts with "NAME - VERSION"; the further lines of
  # a description start with a blank.
  lic_now=$NL$lic_after
  lic_rc=0
  for lic_name in $lic_add; do
    case "$lic_now" in
      *"$NL$lic_name - "*)
        log_info "Installed: $lic_name"
        append_nl INSTALLED_LIST "$lic_name"
        emit_jsonl event=install package="$lic_name" status=ok
        ;;
      *)
        log_err "FAILED to install: $lic_name"
        append_nl FAILED_LIST "${lic_name}|||install_failed"
        emit_jsonl event=install package="$lic_name" status=fail
        lic_rc=1
        ;;
    esac
  done
  for lic_name in $lic_drop; do
    case "$lic_now" in
      *"$NL$lic_name - "*)
        log_err "FAILED to remove: $lic_name"
        append_nl FAILED_LIST "${lic_name}|||remove_failed"
        emit_jsonl event=remove package="$lic_name" status=fail
        lic_rc=1
        ;;
      *)
        log_info "Removed: $lic_name"
        append_nl REMOVED_LIST "$lic_name"
        emit_jsonl event=remove package="$lic_name" status=ok
        ;;
    esac
  done
  return $lic_rc
}

###############################################################################
# JSON summary
###############################################################################

# json_records LIST KEYS : the JSON objects for the '|'-separated lines of
# LIST, one key of KEYS per field. The name (first key) takes the fields
# the other keys leave over, so a '|' in it does not shift the rest.
json_records() {
  [ -z "$1" ] && return 0
  printf '%s\n' "$1" | awk -F'|' -v keys="$2" "$JSON_ESC_AWK"'
    BEGIN { init_esc(); nk = split(keys, k, " ") }
    $0 == "" { next }
    {
      last = NF - nk + 1
      if (last < 1) last = 1
      name = $1
      for (i = 2; i <= last; i++) name = name "|" $i
      printf "%s{\"%s\":\"%s\"", (n++ ? "," : ""), k[1], esc(name)
      for (j = 2; j <= nk; j++) printf ",\"%s\":\"%s\"", k[j], esc($(last + j - 1))
      printf "}"
    }'
}

# json_strings LIST : the lines of LIST as JSON strings, comma-separated
json_strings() {
  [ -z "$1" ] && return 0
  printf '%s\n' "$1" | awk "$JSON_ESC_AWK"'
    BEGIN { init_esc() }
    $0 == "" { next }
    { printf "%s\"%s\"", (n++ ? "," : ""), esc($0) }'
}

print_json_summary() {
  printf '{"upgraded":['
  json_records "$UPGRADED_LIST" "name from to"
  printf '],"failed":['
  json_records "$FAILED_LIST" "name from to reason"
  printf '],"skipped":['
  json_records "$SKIPPED_LIST" "name to reason"
  printf '],'

  ucnt=0; fcnt=0; scnt=0
  [ -n "$UPGRADED_LIST" ] && ucnt=$(printf '%s\n' "$UPGRADED_LIST" | wc -l | awk '{print $1}')
  [ -n "$FAILED_LIST" ]   && fcnt=$(printf '%s\n' "$FAILED_LIST"   | wc -l | awk '{print $1}')
  [ -n "$SKIPPED_LIST" ]  && scnt=$(printf '%s\n' "$SKIPPED_LIST"  | wc -l | awk '{print $1}')
  printf '"summary":{"upgraded":%s,"failed":%s,"skipped":%s},' "$ucnt" "$fcnt" "$scnt"

  if [ -n "$TRANSACTION_ID" ]; then
    printf '"transaction":{"id":"%s","backup_dir":"%s"},' \
      "$(json_escape "$TRANSACTION_ID")" "$(json_escape "$BACKUP_DIR")"
  fi

  host=$(uname -n 2>/dev/null || echo unknown)
  printf '"meta":{"host":"%s","script":"%s","version":"%s"}' \
    "$(json_escape "$host")" "$(json_escape "$SCRIPT_NAME")" "$(json_escape "$SCRIPT_VERSION")"

  printf ',"removed":['
  json_strings "$REMOVED_LIST"
  printf '],"installed":['
  json_strings "$INSTALLED_LIST"
  printf ']}\n'
}

###############################################################################
# CLI
###############################################################################

print_usage() {
  cat <<EOF
$SCRIPT_NAME v$SCRIPT_VERSION - Robust opkg upgrader with backup/rollback

Usage: $SCRIPT_NAME [options]
  -V, --version           Show version and exit
  -y, --yes               Non-interactive (assume yes)
  -n, --dry-run           Show what would be upgraded and removed
  -u, --upgrade-check     Check if upgrades are available (exit 0=yes,
                          1=no or the check failed)
  -l, --list-upgrades     List upgradable packages and exit
                          These three modes refresh the package lists
                          (opkg update) unless --no-opkg-update is given
                          and change nothing else; they ignore --fallback
                          and --fallback-hosts.
  -q, --quiet             Suppress console output (still logs to file)
  -d, --debug             Verbose debug logging
  -j, --json              Print JSON summary at the end
      --jsonl             Print JSON events (one per line) during run
      --no-backup         Disable config backups
      --no-opkg-update    Skip opkg update at the beginning
      --keep-backups      Keep backups after successful upgrade
      --allow-downgrades  Allow package downgrades
      --allow-kmods       Allow kernel/kmod auto-upgrades (dangerous)
      --no-recommends     Do not install recommended packages (needs an
                          opkg that knows --no-install-recommends)
      --priority "P..."   Upgrade these packages first, in this order
      --removal-list F    Remove installed packages named in F
                          (default: $REMOVAL_LIST)
      --lic-packages      Install the licence packages (*-lic) that the
                          installed packages lack and remove those none
                          of them needs, as the feed lists name them
      --log-file F        Use alternate log file (default: $LOG_FILE)
      --backup-dir D      Backup directory (default: $BACKUP_DIR)
      --min-disk KB       Minimum free disk space (default: $MIN_FREE_SPACE_KB)
      --min-mem  KB       Minimum MemAvailable (default: $MIN_FREE_MEMORY_KB)
      --fallback          Enable network remediation (probe feeds, attempt IP resolution)
      --fallback-hosts    Additionally allow adding entries to $HOSTS_FILE (with backup)
  -h, --help              Show this help

Exit status of an upgrade run:
  0  everything requested was done, or nothing was to do
  1  the run could not start or was aborted (also when the list of
     upgradable packages could not be read)
  2  the run finished, but not everything was done: a package failed
     to upgrade, to be installed, to be removed or to be configured, or
     the removal list or the licence packages could not be checked

Examples:
  $SCRIPT_NAME -u && echo 'upgrades available' || echo 'up-to-date'
  $SCRIPT_NAME -l                  # list available upgrades
  $SCRIPT_NAME -y --no-opkg-update # upgrade without refresh, no confirmation
  $SCRIPT_NAME -n -j               # dry-run with JSON summary
EOF
}

parse_args() {
  while [ $# -gt 0 ]; do
    # "shift 2" without a value aborts dash with status 2 and makes
    # BusyBox ash loop forever; refuse such a call as a failed start.
    case "$1" in
      --priority|--removal-list|--log-file|--backup-dir|--min-disk|--min-mem)
        if [ $# -lt 2 ]; then
          log_err "Option $1 needs a value."
          print_usage
          exit 1
        fi
        ;;
    esac
    case "$1" in
      -V|--version) printf '%s v%s\n' "$SCRIPT_NAME" "$SCRIPT_VERSION"; exit 0 ;;
      -y|--yes) ASSUME_YES=1; shift ;;
      -n|--dry-run) DRY_RUN=1; shift ;;
      -u|--upgrade-check) CHECK_ONLY=1; QUIET=1; shift ;;
      -l|--list-upgrades) LIST_ONLY=1; shift ;;
      -q|--quiet) QUIET=1; shift ;;
      -d|--debug) DEBUG=1; shift ;;
      -j|--json) JSON_SUMMARY=1; shift ;;
      --jsonl) JSONL_STREAM=1; shift ;;
      --no-backup) BACKUP_ENABLED=0; shift ;;
      --no-opkg-update) SKIP_OPKG_UPDATE=1; shift ;;
      --keep-backups) KEEP_BACKUPS=1; shift ;;
      --allow-downgrades) ALLOW_DOWNGRADES=1; shift ;;
      --allow-kmods) SKIP_KMOD=0; shift ;;
      --no-recommends) NO_RECOMMENDS=1; shift ;;
      --priority) PRIORITY_PKGS="$2"; shift 2 ;;
      --removal-list) REMOVAL_LIST="$2"; REMOVAL_LIST_GIVEN=1; shift 2 ;;
      --lic-packages) LIC_PACKAGES=1; shift ;;
      --fallback) FALLBACK_NET=1; shift ;;
      --fallback-hosts) FALLBACK_NET=1; FALLBACK_HOSTS=1; shift ;;
      --log-file) LOG_FILE="$2"; shift 2 ;;
      --backup-dir) BACKUP_DIR="$2"; shift 2 ;;
      --min-disk) MIN_FREE_SPACE_KB="$2"; shift 2 ;;
      --min-mem) MIN_FREE_MEMORY_KB="$2"; shift 2 ;;
      -h|--help) print_usage; exit 0 ;;
      *) log_err "Unknown option: $1"; print_usage; exit 1 ;;
    esac
  done
}

# Asks once per run; a later call after a "yes" returns at once.
confirm_or_exit() {
  [ "$ASSUME_YES" -eq 1 ] && return 0
  [ "$CONFIRMED" -eq 1 ] && return 0
  if [ -t 0 ]; then
    printf '%s [y/N] ' "${1:-Proceed with upgrade?}"
    read -r a
    case "$a" in
      y|Y|yes|YES) CONFIRMED=1; return 0 ;;
      *) log_info "Aborted by user."; exit 1 ;;
    esac
  else
    log_err "Non-interactive session without --yes. Aborting."
    exit 1
  fi
}

cleanup() {
  if [ "$TRANSACTION_ACTIVE" -eq 1 ]; then
    log_warn "Script interrupted, transaction not committed"
  fi
  if [ "$TAKEOVER_HELD" -eq 1 ]; then
    TAKEOVER_HELD=0
    rm -f "$LOCK_FILE.takeover" 2>/dev/null || true
  fi
  release_lock
}
trap 'cleanup; exit 1' INT TERM
trap 'cleanup' EXIT

###############################################################################
# Main
###############################################################################

main() {
  parse_args "$@"
  source_release

  log_info "===== $SCRIPT_NAME v$SCRIPT_VERSION start ====="
  [ "$QUIET" -eq 0 ] && print_sysinfo
  [ "$BACKUP_ENABLED" -eq 1 ] && log_info "Backups enabled (dir: $BACKUP_DIR)"
  [ "$ALLOW_DOWNGRADES" -eq 1 ] && log_warn "Downgrades allowed"
  [ "$SKIP_KMOD" -eq 1 ] && log_info "Kernel/kmod auto-upgrades are disabled (use --allow-kmods to enable)"
  [ "$NO_RECOMMENDS" -eq 1 ] && log_info "Recommended packages are not installed (--no-recommends)"
  if [ "$NO_RECOMMENDS" -eq 1 ] && opkg_conf_sets_no_recommends; then
    CONF_NO_RECOMMENDS=1
    log_info "opkg's configuration already says so; the option is not passed again"
  fi
  [ "$LIC_PACKAGES" -eq 1 ] && log_info "Licence packages follow the installed packages (--lic-packages)"
  # Read-only modes must not write the hosts file.
  if [ "$FALLBACK_NET" -eq 1 ] &&
     { [ "$DRY_RUN" -eq 1 ] || [ "$LIST_ONLY" -eq 1 ] || [ "$CHECK_ONLY" -eq 1 ]; }; then
    console_warn "--fallback and --fallback-hosts are ignored in read-only modes."
    FALLBACK_NET=0
    FALLBACK_HOSTS=0
  fi

  # Root first: a non-root caller must not create or remove the lock file.
  ensure_root
  acquire_lock
  check_binaries
  check_resources
  check_removal_list_path
  check_network
  check_feeds_network

  if [ "$SKIP_OPKG_UPDATE" -eq 0 ]; then
    opkg_update
  else
    log_info "Skipping opkg update (--no-opkg-update)"
  fi
  parse_list_upgradable
  order_upgrades

  cand=0; skipcnt=0
  [ -n "$UPGR_LIST" ] && cand=$(printf '%s\n' "$UPGR_LIST" | wc -l | awk '{print $1}')
  [ -n "$SKIPPED_LIST" ] && skipcnt=$(printf '%s\n' "$SKIPPED_LIST" | wc -l | awk '{print $1}')

  # upgrade-check mode: exit 0 if updates, 1 if none
  if [ "$CHECK_ONLY" -eq 1 ]; then
    [ "$cand" -gt 0 ] && exit 0
    exit 1
  fi

  if [ "$cand" -eq 0 ]; then
    log_info "System is up-to-date."
    if [ "$LIST_ONLY" -eq 1 ]; then
      if [ "$JSON_SUMMARY" -eq 1 ]; then print_json_summary; fi
      exit 0
    fi
  else
    log_info "Upgradable packages: $cand (skipped upfront: $skipcnt)"
    if [ "$QUIET" -eq 0 ]; then
      print_table "$UPGR_LIST"
      if [ -n "$SKIPPED_LIST" ]; then
        printf '\nSkipped (pre-check):\n'
        while IFS= read -r line; do
          [ -z "$line" ] && continue
          pkg=${line%%|*}; rest=${line#*|}; new=${rest%%|*}; reason=${rest##*|}
          printf '  - %s: -> %s (%s)\n' "$pkg" "$new" "$reason"
        done <<EOF
$SKIPPED_LIST
EOF
      fi
    fi

    # list-only mode: print and exit
    [ "$LIST_ONLY" -eq 1 ] && exit 0

    # Packages the list removes are not upgraded first.
    read_removal_list

    if [ "$DRY_RUN" -eq 0 ]; then
      confirm_or_exit
      finish_interrupted
    fi
    perform_upgrades
  fi

  process_removals
  process_lic_packages

  # A real run with nothing to upgrade, remove or install still finishes
  # what an interrupted run left behind, but only when it may change the
  # system.
  if [ "$DRY_RUN" -eq 0 ] && { [ "$ASSUME_YES" -eq 1 ] || [ "$CONFIRMED" -eq 1 ]; }; then
    finish_interrupted
  fi
  retry_configure

  if [ "$cand" -eq 0 ] && [ -z "$REMOVED_LIST" ] && [ -z "$INSTALLED_LIST" ] &&
     [ -z "$FAILED_LIST" ]; then
    if [ "$JSON_SUMMARY" -eq 1 ]; then print_json_summary; fi
    exit 0
  fi

  ucnt=0; fcnt=0; rcnt=0; icnt=0; skipcnt=0
  [ -n "$SKIPPED_LIST" ]  && skipcnt=$(printf '%s\n' "$SKIPPED_LIST" | wc -l | awk '{print $1}')
  [ -n "$UPGRADED_LIST" ] && ucnt=$(printf '%s\n' "$UPGRADED_LIST" | wc -l | awk '{print $1}')
  [ -n "$FAILED_LIST" ]   && fcnt=$(printf '%s\n' "$FAILED_LIST"   | wc -l | awk '{print $1}')
  [ -n "$REMOVED_LIST" ]  && rcnt=$(printf '%s\n' "$REMOVED_LIST"  | wc -l | awk '{print $1}')
  [ -n "$INSTALLED_LIST" ] && icnt=$(printf '%s\n' "$INSTALLED_LIST" | wc -l | awk '{print $1}')
  log_info "Done: upgraded=$ucnt failed=$fcnt skipped=$skipcnt removed=$rcnt installed=$icnt"

  changed=$(opkg list-changed-conffiles 2>/dev/null)
  if [ -n "$changed" ]; then
    log_warn "Changed config files detected (manual merge may be required):"
    if [ "$QUIET" -eq 0 ]; then
      printf '%s\n' "$changed"
    fi
  fi

  if [ "$JSON_SUMMARY" -eq 1 ]; then
    print_json_summary
  fi

  log_info "===== $SCRIPT_NAME end ====="
  # Partial failure: the run finished, but not everything was done.
  [ -n "$FAILED_LIST" ] && exit 2
  exit 0
}

main "$@"
