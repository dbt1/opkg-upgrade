#!/bin/sh
# Test suite for opkg-upgrade.sh, the system-update wrapper and
# opkg-autoremove.
#
# Every test runs the scripts once per available shell (sh, dash,
# busybox ash) with the fakes from tests/fake-bin first on PATH, so no
# test calls the real opkg, needs root or touches the network. All state
# goes to a temporary directory that is removed at the end
# (KEEP_TMP=1 keeps it for inspection).
#
# Usage: sh tests/run-tests.sh [test_name ...]

TESTS_DIR=$(cd "$(dirname "$0")" && pwd) || exit 1
ROOT=$(dirname "$TESTS_DIR")
UPGRADER="$ROOT/opkg-upgrade.sh"
WRAPPER="$ROOT/system-update"
AUTOREMOVE="$ROOT/opkg-autoremove"

# The fake opkg edits the status file this names; never a real one.
unset OPKG_STATUS_FILE
FAKE_BIN="$TESTS_DIR/fake-bin"

BASE_TMP=$(mktemp -d "${TMPDIR:-/tmp}/opkg-upgrade-tests.XXXXXX") || exit 1
if [ "${KEEP_TMP:-0}" = 1 ]; then
  trap 'echo "kept: $BASE_TMP"' EXIT
else
  trap 'rm -rf "$BASE_TMP"' EXIT
fi
trap 'exit 130' INT TERM

ALL_TESTS="
test_priority_order
test_partial_failure_exits_2
test_priority_failure_does_not_stop
test_all_ok_exits_0
test_nothing_to_do_exits_0
test_configure_runs_after_the_list
test_configure_failure_is_not_fatal
test_configure_failing_twice_exits_2
test_configure_needs_confirmation
test_configure_when_nothing_to_do
test_no_changes_in_readonly_modes
test_removal_list
test_removal_failure_exits_2
test_removal_list_is_sanitised
test_removal_list_comment_and_duplicate
test_removal_list_ignores_description_lines
test_removal_order_does_not_matter
test_unreadable_removal_list_exits_2
test_removal_list_from_the_upgrades_is_applied
test_readonly_modes_do_not_read_the_removal_list
test_missing_given_removal_list_exits_1
test_readonly_modes_leave_hosts_alone
test_validate_ipv4_keeps_word_splitting
test_fallback_hosts_run_removes_dotted_names
test_dry_run_reports_removals
test_json_strings_are_escaped
test_no_recommends_mode_is_logged
test_installed_list_failure_exits_2
test_comment_only_list_needs_no_installed_list
test_removals_also_without_upgrades
test_removal_needs_confirmation
test_second_instance_is_refused
test_non_root_never_touches_the_lock
test_invalid_lock_content_is_stale
test_two_instances_make_one_run
test_empty_lock_goes_through_the_takeover
test_two_starters_against_a_stale_lock
test_dead_takeover_file_is_cleared
test_missing_option_value_exits_1
test_feed_update_failure_exits_1
test_list_upgradable_failure_exits_1
test_upgrade_check_reports_failed_list
test_error_detail_lines_are_not_packages
test_malformed_names_are_skipped
test_kernel_names_are_skipped
test_json_summary_has_removed
test_no_recommends_flag
test_recommends_default_unchanged
test_no_recommends_on_forced_downgrade
test_no_recommends_left_to_opkg_conf_dir
test_no_recommends_ignores_a_file_opkg_does_not_read
test_feed_check_ignores_a_file_opkg_does_not_read
test_no_recommends_ignores_a_commented_option
test_downgrade_retry_after_status_0
test_refused_downgrade_is_skipped
test_package_removed_by_opkg_is_not_upgraded
test_script_output_is_not_a_removal
test_failed_upgrade_records_no_removal
test_package_to_be_removed_is_not_upgraded
test_no_recommends_only_on_installing_calls
test_lic_packages_installed
test_lic_packages_off_by_default
test_lic_packages_skip_what_lic_pkgs_skips
test_lic_package_of_the_own_name_comes_first
test_orphaned_lic_package_is_removed
test_unknown_lic_packages_are_kept
test_lic_packages_without_any_in_the_feed
test_lic_renamed_licence_package_of_the_recipe
test_orphaned_renamed_lic_package_is_removed
test_lic_package_an_installed_package_depends_on_is_kept
test_lic_dependencies_install_no_licence_package
test_lic_package_any_relation_names_is_kept
test_lic_nothing_is_removed_while_a_feed_list_is_missing
test_lic_lists_of_unconfigured_feeds_are_ignored
test_lic_feed_stanza_spellings
test_lic_description_lines_are_not_packages
test_lic_packages_after_upgrades_and_removal_list
test_lic_install_failure_exits_2
test_lic_failed_install_call_configures_again
test_lic_unconfigured_licence_package_exits_2
test_lic_removal_goes_on_after_a_failure
test_lic_removal_refused_by_the_installed_version_exits_2
test_lic_packages_change_nothing_in_readonly_modes
test_lic_packages_need_confirmation
test_lic_lists_dir_from_opkg_conf
test_lic_compressed_lists_are_refused
test_lic_unreadable_list_exits_2
test_lic_list_installed_failure_exits_2
test_lic_list_installed_failure_after_the_changes_exits_2
test_malformed_lic_names_are_skipped
test_wrapper_passes_no_recommends
test_wrapper_passes_priority
test_wrapper_passes_arguments
test_wrapper_status_ok
test_wrapper_status_partial
test_wrapper_status_error
test_wrapper_makes_no_opkg_call_itself
test_wrapper_installs_lic_packages
test_wrapper_without_upgrader
test_wrapper_tells_gui_about_abort
test_wrapper_tells_gui_about_partial_failure
test_wrapper_tells_gui_about_failed_list
test_wrapper_names_the_given_log_file
test_wrapper_gui_lines_start_on_their_own_line
test_wrapper_keeps_the_terminal_for_the_upgrader
test_wrapper_ok_adds_no_error_lines
test_wrapper_error_lines_come_before_status_line
test_autoremove_takes_the_whole_chain
test_autoremove_keeps_what_others_need
test_autoremove_leaves_named_held_and_unfinished_packages
test_autoremove_counts_dependents_still_present
test_autoremove_dry_run_changes_nothing
test_autoremove_kept_package_keeps_its_needs
test_autoremove_nothing_to_do
test_autoremove_reads_all_record_shapes
test_autoremove_unreadable_status_exits_1
test_autoremove_usage_error_exits_1
test_autoremove_stops_while_opkg_is_locked
test_autoremove_configuration_left_counts_as_removed
test_autoremove_own_virtual_name_does_not_keep_a_package
"

###############################################################################
# Helpers (run inside the subshell of one test)
###############################################################################

setup() {
  T=$(mktemp -d "$BASE_TMP/t.XXXXXX") || exit 1
  mkdir -p "$T/opkg"
  FAKE_OPKG_DIR=$T/opkg
  LOG_FILE=$T/log
  LOCK_FILE=$T/lock
  BACKUP_DIR=$T/backup
  REMOVAL_LIST=$T/removed-packages
  HOSTS_FILE=$T/hosts
  OPKG_CONF_DIR=$T/opkg-conf
  # Where /etc/opkg.conf would lie; the upgrader must not read it.
  OPKG_CONF=$T/opkg.conf
  OPKG_LISTS_DIR=$T/lists
  export FAKE_OPKG_DIR LOG_FILE LOCK_FILE BACKUP_DIR REMOVAL_LIST
  export HOSTS_FILE OPKG_CONF_DIR OPKG_CONF OPKG_LISTS_DIR
  FAILED=0
}

# upgradable NAME... : opkg list-upgradable reports NAME 1.0 -> 1.1
upgradable() {
  for p in "$@"; do
    printf '%s - 1.0 - 1.1\n' "$p"
  done >>"$T/opkg/upgradable"
}

installed()    { printf '%s\n' "$@" >>"$T/opkg/installed"; }
fail_upgrade() { printf '%s\n' "$@" >>"$T/opkg/fail-upgrade"; }
fail_remove()  { printf '%s\n' "$@" >>"$T/opkg/fail-remove"; }
fail_install() { printf '%s\n' "$@" >>"$T/opkg/fail-install"; }
refuse_downgrade() { printf '%s\n' "$@" >>"$T/opkg/downgrade-upgrade"; }
removal_list() { printf '%s\n' "$@" >>"$REMOVAL_LIST"; }

# list_pkg NAME RECIPE LIST [FIELD...] : the feed list LIST in
# $OPKG_LISTS_DIR has a stanza for NAME, built from RECIPE, in the field
# order of an OE feed, with the FIELDs (whole lines such as "Provides: x")
# after its "OE:" line; its description has an indented line that looks
# like a field
list_pkg() {
  lp_name=$1 lp_recipe=$2 lp_list=$3
  shift 3
  mkdir -p "$OPKG_LISTS_DIR"
  {
    printf 'Package: %s\nVersion: 1.0-r0\nArchitecture: all\nFilename: %s_1.0-r0_all.ipk\nSource: %s_1.0.bb\nDescription: test package\n OE: not-a-field\nOE: %s\n' \
      "$lp_name" "$lp_name" "$lp_recipe" "$lp_recipe"
    for lp_field in "$@"; do printf '%s\n' "$lp_field"; done
    printf 'License: MIT\n\n'
  } >>"$OPKG_LISTS_DIR/$lp_list"
}

# feed_pkg NAME RECIPE [LIST [FIELD...]] : list_pkg into LIST (default
# base), and opkg's configuration names LIST as a feed
feed_pkg() {
  fp_name=$1 fp_recipe=$2 fp_list=${3:-base}
  shift 2
  [ $# -gt 0 ] && shift
  list_pkg "$fp_name" "$fp_recipe" "$fp_list" "$@"
  mkdir -p "$OPKG_CONF_DIR"
  grep -Fqx "src/gz $fp_list http://feed.example/$fp_list" "$OPKG_CONF_DIR/feeds.conf" 2>/dev/null ||
    printf 'src/gz %s http://feed.example/%s\n' "$fp_list" "$fp_list" >>"$OPKG_CONF_DIR/feeds.conf"
}

# feed_down HOST : an opkg feed at http://HOST/base that answers only once
# the hosts file has an entry for HOST
feed_down() {
  mkdir -p "$OPKG_CONF_DIR"
  printf 'src/gz base http://%s/base\n' "$1" >>"$OPKG_CONF_DIR/base.conf"
  printf '%s\n' "$1" >>"$T/opkg/feeds-down"
  printf '127.0.0.1\tlocalhost\n' >"$HOSTS_FILE"
}

# A hanging upgrader ends after TEST_TIMEOUT seconds (default 60) with
# status 124 instead of stalling the suite (when the host has timeout).
TIMEOUT=""
command -v timeout >/dev/null 2>&1 && TIMEOUT="timeout ${TEST_TIMEOUT:-60}"

run_upgrader() {
  PATH="$RUN_PATH" $TIMEOUT $SHELL_CMD "$UPGRADER" "$@" </dev/null >"$T/out" 2>"$T/err"
  RC=$?
}

# run_wrapper [ARG...] : system-update next to the real upgrader
run_wrapper() {
  PATH="$RUN_PATH" $TIMEOUT $SHELL_CMD "$WRAPPER" "$@" </dev/null >"$T/out" 2>"$T/err"
  RC=$?
}

# stub_wrapper_dir RC : a copy of system-update next to an upgrader stub that
# records its arguments, one per line, in $T/stub-args and exits with RC.
# Prints the directory.
stub_wrapper_dir() {
  mkdir -p "$T/stub" || return 1
  cp "$WRAPPER" "$T/stub/system-update" || return 1
  cat >"$T/stub/opkg-upgrade.sh" <<STUB
#!/bin/sh
printf '%s\\n' "\$@" >"$T/stub-args"
echo "stub upgrader output"
exit $1
STUB
  chmod +x "$T/stub/opkg-upgrade.sh"
  printf '%s\n' "$T/stub"
}

# calls_for CMD : package arguments of every "opkg CMD" call, in order
# (global options in front of CMD are ignored)
calls_for() {
  [ -f "$T/opkg/calls" ] || return 0
  awk -v c="$1" '{ s = 1; while (s < NF && $s ~ /^-/) s++ }
                 $s == c { for (i = s + 1; i <= NF; i++) { printf "%s%s", sep, $i; sep = " " } }
                 END { printf "\n" }' "$T/opkg/calls"
}

# count_calls CMD : number of "opkg CMD" calls
count_calls() {
  [ -f "$T/opkg/calls" ] || { echo 0; return 0; }
  awk -v c="$1" '{ s = 1; while (s < NF && $s ~ /^-/) s++ }
                 $s == c { n++ } END { print n + 0 }' "$T/opkg/calls"
}

# first_call_line CMD : line number of the first "opkg CMD" call, 0 if none
first_call_line() {
  [ -f "$T/opkg/calls" ] || { echo 0; return 0; }
  awk -v c="$1" '{ s = 1; while (s < NF && $s ~ /^-/) s++ }
                 $s == c { print NR; found = 1; exit } END { if (!found) print 0 }' "$T/opkg/calls"
}

# pkg NAME STATUS [FIELD...] : appends a record to the status file of
# opkg-autoremove; STATUS is the part after "Status: install ", FIELDs
# are whole lines such as "Depends: a" or "Auto-Installed: yes"
pkg() {
  n=$1 st=$2
  shift 2
  {
    printf 'Package: %s\nVersion: 1.0\n' "$n"
    for f in "$@"; do printf '%s\n' "$f"; done
    printf 'Status: install %s\nArchitecture: all\n\n' "$st"
  } >>"$T/status"
}

# run_autoremove [ARG...] : opkg-autoremove on $T/status
run_autoremove() {
  [ -f "$T/status" ] || : >"$T/status"
  OPKG_STATUS_FILE=$T/status PATH="$RUN_PATH" $TIMEOUT $SHELL_CMD "$AUTOREMOVE" "$@" \
    </dev/null >"$T/out" 2>"$T/err"
  RC=$?
}

# left : the package names still in $T/status, space-separated
left() {
  awk '/^Package:/ { printf "%s%s", sep, $2; sep = " " } END { printf "\n" }' "$T/status"
}

json_line() {
  grep '^{"upgraded":' "$T/out" | tail -n 1
}

fail() {
  echo "    $*"
  FAILED=1
}

expect_rc() {
  [ "$RC" -eq "$1" ] || fail "exit status $RC, expected $1"
}

expect_eq() {
  [ "$2" = "$3" ] || fail "$1: got '$3', expected '$2'"
}

expect_contains() {
  case "$3" in
    *"$2"*) ;;
    *) fail "$1: '$2' not found in '$3'" ;;
  esac
}

expect_no_changing_calls() {
  if [ -f "$T/opkg/calls" ] && awk '{ i = 1; while (i < NF && $i ~ /^-/) i++ }
                                   $i == "configure" || $i == "upgrade" || $i == "install" || $i == "remove" { bad = 1 }
                                   END { exit !bad }' "$T/opkg/calls"; then
    fail "$1: changing opkg call found: $(tr '\n' ';' <"$T/opkg/calls")"
  fi
}

# expect_gui_error TEXT : the output has the line "Collected errors:" directly
# followed by the line " * system-update: TEXT", both without any other byte
expect_gui_error() {
  awk -v want=" * system-update: $1" '
    prev == "Collected errors:" && $0 == want { found = 1 }
    { prev = $0 }
    END { exit !found }' "$T/out" ||
    fail "no 'Collected errors:' line followed by '* system-update: $1' in: $(tr '\r\033\n' '??|' <"$T/out")"
}

expect_log_warning() {
  grep -F '[WARN]' "$LOG_FILE" 2>/dev/null | grep -Fq -- "$2" || fail "$1: no warning containing '$2' in the log"
}

###############################################################################
# Tests
###############################################################################

test_priority_order() {
  upgradable a b systemd c busybox
  run_upgrader -y --priority "systemd busybox coreutils"
  expect_rc 0
  expect_eq "upgrade order" "systemd busybox a b c" "$(calls_for upgrade)"
}

test_partial_failure_exits_2() {
  upgradable a b c
  fail_upgrade b
  run_upgrader -y
  expect_rc 2
  expect_eq "upgrade calls" "a b c" "$(calls_for upgrade)"
}

test_priority_failure_does_not_stop() {
  upgradable a b systemd c busybox
  fail_upgrade systemd
  run_upgrader -y --priority "systemd busybox coreutils"
  expect_rc 2
  expect_eq "upgrade calls" "systemd busybox a b c" "$(calls_for upgrade)"
}

test_all_ok_exits_0() {
  upgradable a b c
  run_upgrader -y
  expect_rc 0
  expect_eq "upgrade calls" "a b c" "$(calls_for upgrade)"
}

test_nothing_to_do_exits_0() {
  run_upgrader -y
  expect_rc 0
  expect_eq "upgrade calls" "" "$(calls_for upgrade)"
  expect_eq "remove calls" "" "$(calls_for remove)"
}

test_configure_runs_after_the_list() {
  upgradable a
  run_upgrader -y
  expect_rc 0
  expect_eq "configure calls" "1" "$(count_calls configure)"
  u=$(first_call_line update)
  l=$(first_call_line list-upgradable)
  c=$(first_call_line configure)
  g=$(first_call_line upgrade)
  [ "$u" -gt 0 ] && [ "$l" -gt "$u" ] && [ "$c" -gt "$l" ] && [ "$g" -gt "$c" ] ||
    fail "order update ($u), list-upgradable ($l), configure ($c), upgrade ($g)"
}

test_configure_failure_is_not_fatal() {
  upgradable a
  : >"$T/opkg/fail-configure-once"
  run_upgrader -y
  expect_rc 0
  expect_eq "upgrade calls" "a" "$(calls_for upgrade)"
  expect_eq "configure calls" "2" "$(count_calls configure)"
  [ "$(first_call_line upgrade)" -lt "$(awk '$1 == "configure" { n = NR } END { print n + 0 }' "$T/opkg/calls")" ] ||
    fail "the second configure must come after the upgrade: $(calls_lines)"
  expect_log_warning "configure" "opkg configure"
  grep -q 'Collected errors:' "$T/out" && fail "configure output on stdout: $(cat "$T/out")"
  grep -Fq 'postinst failed' "$LOG_FILE" || fail "configure output not in the log"
}

test_configure_failing_twice_exits_2() {
  upgradable a
  : >"$T/opkg/fail-configure"
  run_upgrader -y --json --jsonl
  expect_rc 2
  expect_eq "upgrade calls" "a" "$(calls_for upgrade)"
  expect_eq "configure calls" "2" "$(count_calls configure)"
  j=$(json_line)
  expect_contains "json" '"failed":[{"name":"opkg-configure","from":"","to":"","reason":"configure_failed"}]' "$j"
  grep -Fq '"package":"opkg-configure","status":"fail","reason":"configure_failed"}' "$T/out" ||
    fail "no jsonl fail event for opkg configure"
  # Also when there is nothing to upgrade.
  rm -f "$T/opkg/calls" "$T/opkg/upgradable"
  run_upgrader -y
  expect_rc 2
}

# run_upgrader_tty ANSWER [ARG...] : runs the upgrader on a terminal that
# answers ANSWER; returns 1 without running it when script(1) is missing
run_upgrader_tty() {
  command -v script >/dev/null 2>&1 || return 1
  answer=$1; shift
  printf '%s\n' "$answer" |
    PATH="$RUN_PATH" $TIMEOUT script -qec "$SHELL_CMD $UPGRADER $*" /dev/null >"$T/out" 2>"$T/err"
  RC=$?
}

test_configure_needs_confirmation() {
  upgradable a
  run_upgrader
  expect_rc 1
  expect_eq "configure calls (no -y, upgrades)" "0" "$(count_calls configure)"
  rm -f "$T/opkg/calls" "$T/opkg/upgradable"
  installed old-a
  removal_list old-a
  run_upgrader
  expect_rc 1
  expect_eq "configure calls (no -y, removals)" "0" "$(count_calls configure)"
  expect_eq "remove calls (no -y)" "" "$(calls_for remove)"
  upgradable a
  rm -f "$T/opkg/calls"
  if run_upgrader_tty n; then
    expect_rc 1
    expect_eq "upgrade calls (declined)" "" "$(calls_for upgrade)"
    expect_eq "configure calls (declined)" "0" "$(count_calls configure)"
    [ -s "$T/opkg/calls" ] || fail "the declined run did not reach opkg"
  fi
}

test_configure_when_nothing_to_do() {
  run_upgrader -y
  expect_rc 0
  expect_eq "configure calls" "1" "$(count_calls configure)"
  rm -f "$T/opkg/calls"
  run_upgrader -y --dry-run
  expect_rc 0
  expect_no_changing_calls "--dry-run"
}

test_no_changes_in_readonly_modes() {
  upgradable a
  installed old-a
  removal_list old-a
  for mode in --dry-run --list-upgrades --upgrade-check; do
    rm -f "$T/opkg/calls"
    run_upgrader "$mode"
    expect_rc 0
    expect_no_changing_calls "$mode"
  done
  rm -f "$T/opkg/calls"
  run_upgrader -y --dry-run
  expect_rc 0
  expect_no_changing_calls "-y --dry-run"
  grep -Fq 'Would remove old-a' "$LOG_FILE" || fail "dry-run does not log the removal of old-a"
}

test_removal_list() {
  upgradable a
  installed old-a old-b
  removal_list old-a "# comment" "" old-b not-installed
  run_upgrader -y
  expect_rc 0
  expect_eq "remove calls" "old-a old-b" "$(calls_for remove)"
  [ "$(first_call_line remove)" -gt "$(first_call_line upgrade)" ] || fail "removals must come after the upgrades"
}

test_removal_failure_exits_2() {
  installed old-a old-b
  removal_list old-a old-b
  fail_remove old-b
  run_upgrader -y --json --jsonl
  expect_rc 2
  # old-a was removed, so old-b gets a second attempt.
  expect_eq "remove calls" "old-a old-b old-b" "$(calls_for remove)"
  expect_eq "jsonl fail events for old-b" "1" \
    "$(grep -Fcx '{"event":"remove","package":"old-b","status":"fail"}' "$T/out")"
  j=$(json_line)
  expect_contains "json" '"removed":["old-a"]' "$j"
  expect_contains "json" '{"name":"old-b","from":"","to":"","reason":"remove_failed"}' "$j"
  grep -Fqx '{"event":"remove","package":"old-a","status":"ok"}' "$T/out" || fail "no jsonl ok event for old-a"
  grep -Fqx '{"event":"remove","package":"old-b","status":"fail"}' "$T/out" || fail "no jsonl fail event for old-b"
}

test_removal_list_is_sanitised() {
  installed old-a old-b
  printf 'old-a\r\nold-b   \nx; touch %s/pwned\n$(touch %s/pwned)\n`touch %s/pwned`\n--force-depends\n' \
    "$T" "$T" "$T" >"$REMOVAL_LIST"
  run_upgrader -y
  expect_rc 0
  expect_eq "remove calls" "old-a old-b" "$(calls_for remove)"
  [ -e "$T/pwned" ] && fail "a line of the removal list was executed"
  expect_log_warning "semicolon line" "x; touch"
  expect_log_warning "command substitution line" '$(touch'
  expect_log_warning "backquote line" '`touch'
  expect_log_warning "option-like line" "--force-depends"
}

test_removal_list_comment_and_duplicate() {
  installed old-a old-b
  removal_list "old-a   # left the image" "old-b#no blank before the comment" "old-a"
  run_upgrader -y
  expect_rc 0
  expect_eq "remove calls" "old-a old-b" "$(calls_for remove)"
}

# With verbose_status_file, opkg list-installed prints the further lines
# of a description indented; their first word is no installed package.
test_removal_list_ignores_description_lines() {
  installed old-a
  printf ' old-b - 1.0 in a description\n' >"$T/opkg/list-installed-extra"
  removal_list old-a old-b
  run_upgrader -y
  expect_rc 0
  expect_eq "remove calls" "old-a" "$(calls_for remove)"
}

test_removal_order_does_not_matter() {
  installed old-lib old-app
  # old-app depends on old-lib, but old-lib comes first.
  removal_list old-lib old-app
  printf 'old-lib old-app\n' >"$T/opkg/remove-blocked-by"
  run_upgrader -y --json
  expect_rc 0
  expect_eq "remove calls" "old-lib old-app old-lib" "$(calls_for remove)"
  j=$(json_line)
  expect_contains "json" '"failed":[],' "$j"
  expect_contains "json" '"removed":["old-app","old-lib"]' "$j"
  grep -q 'Collected errors:' "$T/out" && fail "output of the failed first attempt on stdout"
  grep -Fq 'depended upon' "$LOG_FILE" || fail "output of the failed first attempt not in the log"
}

test_unreadable_removal_list_exits_2() {
  upgradable a
  installed old-a
  removal_list old-a
  chmod 000 "$REMOVAL_LIST"
  # root reads every file; the case cannot be made there.
  [ -r "$REMOVAL_LIST" ] && return 0
  run_upgrader -y --json
  expect_rc 2
  expect_eq "upgrade calls" "a" "$(calls_for upgrade)"
  expect_eq "remove calls" "" "$(calls_for remove)"
  expect_contains "json" '{"name":"removal-list","from":"","to":"","reason":"unreadable"}' "$(json_line)"
  expect_eq "removal-list failures" "1" "$(json_line | grep -o '"name":"removal-list"' | wc -l | tr -d ' ')"
  rm -f "$T/opkg/calls"
  run_upgrader --dry-run --json
  expect_rc 2
  expect_eq "removal-list failures (dry run)" "1" "$(json_line | grep -o '"name":"removal-list"' | wc -l | tr -d ' ')"
  expect_no_changing_calls "--dry-run"
}

test_removal_list_from_the_upgrades_is_applied() {
  # The list does not exist before the run; the upgrade writes it.
  upgradable image-content a
  installed image-content a old-pkg
  printf 'image-content old-pkg\n' >"$T/opkg/upgrade-adds-removal"
  run_upgrader -y --json
  expect_rc 0
  expect_eq "upgrade calls" "image-content a" "$(calls_for upgrade)"
  expect_eq "remove calls" "old-pkg" "$(calls_for remove)"
  expect_contains "json" '"removed":["old-pkg"]' "$(json_line)"
  # A list that existed before keeps its names and gains the new one.
  rm -f "$T/opkg/calls" "$REMOVAL_LIST"
  installed old-pkg old-x
  removal_list old-x
  run_upgrader -y
  expect_rc 0
  expect_eq "remove calls (existing list)" "old-x old-pkg" "$(calls_for remove)"
}

test_readonly_modes_do_not_read_the_removal_list() {
  upgradable a
  installed old-a
  removal_list old-a
  chmod 000 "$REMOVAL_LIST"
  [ -r "$REMOVAL_LIST" ] && return 0
  for mode in --list-upgrades --upgrade-check; do
    run_upgrader "$mode" --json --jsonl
    expect_rc 0
    grep -q 'removal-list' "$T/out" "$T/err" && fail "$mode: removal list in the output: $(cat "$T/out" "$T/err")"
  done
  rm -f "$T/opkg/upgradable"
  run_upgrader --list-upgrades --json --jsonl
  expect_rc 0
  grep -q 'removal-list' "$T/out" "$T/err" && fail "--list-upgrades without upgrades: removal list in the output"
  expect_no_changing_calls "read-only modes"
}

test_missing_given_removal_list_exits_1() {
  upgradable a
  run_upgrader -y --removal-list "$T/no-such-list"
  expect_rc 1
  [ -s "$T/opkg/calls" ] && fail "opkg was called: $(calls_lines)"
  expect_contains "stderr" "$T/no-such-list" "$(cat "$T/err")"
  # The default path may be missing.
  run_upgrader -y
  expect_rc 0
}

test_readonly_modes_leave_hosts_alone() {
  upgradable a
  feed_down feed.example
  for mode in --dry-run --list-upgrades --upgrade-check; do
    run_upgrader "$mode" --fallback-hosts
    expect_rc 1
    expect_eq "$mode: hosts file" "$(printf '127.0.0.1\tlocalhost')" "$(cat "$HOSTS_FILE")"
    [ -e "$HOSTS_FILE.opkg-upgrade.bak" ] && fail "$mode: hosts backup written"
    expect_log_warning "$mode" "ignored"
    expect_no_changing_calls "$mode"
  done
}

test_validate_ipv4_keeps_word_splitting() {
  sed -n '/^validate_ipv4() {/,/^}/p' "$UPGRADER" >"$T/fn.sh"
  [ -s "$T/fn.sh" ] || { fail "validate_ipv4 not found"; return; }
  cat >>"$T/fn.sh" <<'FN'
check_split() {
  set -- $list
  [ "$#|${1:-}|${2:-}" = "2|pkg-a|libssl1.1" ] || echo "words after the $where address: '$*'"
}
list="pkg-a libssl1.1"
validate_ipv4 192.0.2.10 || echo "192.0.2.10 refused"
where=valid; check_split
validate_ipv4 256.1.1.1 && echo "256.1.1.1 accepted"
where=invalid; check_split
for ip in 1.2.3 1.2.3.4.5 1..2.3 1.2.3. .1.2.3 1.2.3.a 1234.1.1.1 ""; do
  validate_ipv4 "$ip" && echo "'$ip' accepted"
done
validate_ipv4 0.0.0.0 || echo "0.0.0.0 refused"
validate_ipv4 255.255.255.255 || echo "255.255.255.255 refused"
where=last; check_split
FN
  expect_eq "validate_ipv4" "" "$($SHELL_CMD "$T/fn.sh" 2>&1)"
}

test_fallback_hosts_run_removes_dotted_names() {
  installed pkg-a libssl1.1
  removal_list pkg-a libssl1.1
  feed_down feed.example
  run_upgrader -y --fallback --fallback-hosts
  expect_rc 0
  expect_eq "remove calls" "pkg-a libssl1.1" "$(calls_for remove)"
  grep -q 'feed.example' "$HOSTS_FILE" || fail "no hosts entry written"
  [ -e "$HOSTS_FILE.opkg-upgrade.bak" ] || fail "no backup of the hosts file"
}

test_dry_run_reports_removals() {
  upgradable a
  installed old-a old-b
  removal_list old-a old-b
  run_upgrader --dry-run --json --jsonl
  expect_rc 0
  expect_no_changing_calls "--dry-run"
  grep -Fqx '  - old-a' "$T/out" || fail "old-a not listed on the console: $(cat "$T/out")"
  grep -Fqx '  - old-b' "$T/out" || fail "old-b not listed on the console"
  expect_contains "json" '"removed":["old-a","old-b"]' "$(json_line)"
  grep -Fqx '{"event":"remove","package":"old-a","status":"dryrun"}' "$T/out" || fail "no jsonl dryrun event for old-a"
  grep -Fqx '{"event":"remove","package":"old-b","status":"dryrun"}' "$T/out" || fail "no jsonl dryrun event for old-b"
}

test_json_strings_are_escaped() {
  tab=$(printf '\t')
  REMOVAL_LIST="$T/we\"ird\\|na${tab}me"
  BACKUP_DIR="$T/back\"up"
  export REMOVAL_LIST BACKUP_DIR
  upgradable a
  installed old-a
  removal_list old-a
  : >"$T/opkg/fail-list-installed"
  run_upgrader -y --json
  expect_rc 2
  j=$(json_line)
  expect_contains "json" "{\"name\":\"$T"'/we\"ird\\|na\u0009me","from":"","to":"","reason":"list_installed_failed"}' "$j"
  expect_contains "json" "\"backup_dir\":\"$T"'/back\"up"}' "$j"
  if command -v python3 >/dev/null 2>&1; then
    printf '%s' "$j" | python3 -c '
import json, os, sys
j = json.load(sys.stdin)
assert j["failed"][0]["name"] == os.environ["REMOVAL_LIST"]
assert j["transaction"]["backup_dir"] == os.environ["BACKUP_DIR"]
' 2>/dev/null || fail "json summary is not valid JSON or a string differs: '$j'"
  fi
}

test_no_recommends_mode_is_logged() {
  run_upgrader -y
  grep -Fq -- '--no-recommends' "$LOG_FILE" && fail "mode line without the option"
  run_upgrader -y --no-recommends
  expect_eq "mode lines" "1" "$(grep -Fc -- '--no-recommends' "$LOG_FILE")"
}

test_installed_list_failure_exits_2() {
  installed old-a
  removal_list old-a
  : >"$T/opkg/fail-list-installed"
  run_upgrader -y --json
  expect_rc 2
  expect_eq "remove calls" "" "$(calls_for remove)"
  j=$(json_line)
  expect_contains "json" "{\"name\":\"$REMOVAL_LIST\",\"from\":\"\",\"to\":\"\",\"reason\":\"list_installed_failed\"}" "$j"
  if command -v python3 >/dev/null 2>&1; then
    printf '%s' "$j" | python3 -c 'import json, sys; json.load(sys.stdin)' 2>/dev/null ||
      fail "json summary is not valid JSON: '$j'"
  fi
  grep -F '[ERROR]' "$LOG_FILE" 2>/dev/null | grep -Fq 'list-installed' ||
    fail "no error about opkg list-installed in the log"
}

test_comment_only_list_needs_no_installed_list() {
  removal_list "# nothing to remove" ""
  : >"$T/opkg/fail-list-installed"
  run_upgrader -y
  expect_rc 0
  expect_eq "list-installed calls" "" "$(awk '$1 == "list-installed"' "$T/opkg/calls")"
}

test_removals_also_without_upgrades() {
  installed old-a
  removal_list old-a
  run_upgrader -y
  expect_rc 0
  expect_eq "upgrade calls" "" "$(calls_for upgrade)"
  expect_eq "remove calls" "old-a" "$(calls_for remove)"
}

test_removal_needs_confirmation() {
  installed old-a
  removal_list old-a
  run_upgrader
  expect_rc 1
  expect_eq "remove calls" "" "$(calls_for remove)"
}

test_second_instance_is_refused() {
  upgradable a
  installed old-a
  removal_list old-a
  echo $$ >"$LOCK_FILE"
  run_upgrader -y
  expect_rc 1
  [ -s "$T/opkg/calls" ] && fail "opkg was called: $(tr '\n' ';' <"$T/opkg/calls")"
  expect_eq "lock file of the first instance" "$$" "$(cat "$LOCK_FILE" 2>/dev/null)"
}

test_non_root_never_touches_the_lock() {
  upgradable a
  FAKE_UID=1000
  export FAKE_UID
  run_upgrader -y
  expect_rc 1
  [ -e "$LOCK_FILE" ] && fail "a non-root run created the lock file"
  grep -F '[ERROR]' "$LOG_FILE" 2>/dev/null | grep -Fq 'Must be run as root' ||
    fail "no 'Must be run as root' in the log"
  for content in 0 "$$"; do
    echo "$content" >"$LOCK_FILE"
    : >"$LOG_FILE"
    run_upgrader -y
    expect_rc 1
    expect_eq "lock file with '$content'" "$content" "$(cat "$LOCK_FILE" 2>/dev/null)"
    grep -Fq 'Must be run as root' "$LOG_FILE" || fail "lock '$content': no 'Must be run as root' in the log"
  done
  [ -s "$T/opkg/calls" ] && fail "opkg was called: $(calls_lines)"
}

test_invalid_lock_content_is_stale() {
  upgradable a
  for content in 0 -1 00 abc "1 2" ""; do
    printf '%s\n' "$content" >"$LOCK_FILE"
    rm -f "$T/opkg/calls"
    run_upgrader -y
    expect_rc 0
    expect_eq "upgrade calls with lock '$content'" "a" "$(calls_for upgrade)"
    [ -e "$LOCK_FILE" ] && fail "lock '$content': lock file left behind"
    expect_no_lock_leftovers "lock '$content'"
  done
}

# dead_pid : prints the pid of a process that has ended
dead_pid() {
  sh -c 'exit 0' &
  p=$!
  wait "$p"
  echo "$p"
}

# expect_no_lock_leftovers WHAT : no temporary or takeover file beside the lock
expect_no_lock_leftovers() {
  left=$(ls -a "$(dirname "$LOCK_FILE")" | grep -F "$(basename "$LOCK_FILE")." | tr '\n' ' ')
  [ -z "$left" ] || fail "$1: files left beside the lock: $left"
}

test_empty_lock_goes_through_the_takeover() {
  upgradable a
  # An empty lock file, as a starter that has not written its pid yet
  # would leave it, while another live starter holds the takeover.
  : >"$LOCK_FILE"
  echo "$$" >"$LOCK_FILE.takeover"
  run_upgrader -y
  expect_rc 1
  [ -e "$LOCK_FILE" ] || fail "the empty lock file was removed"
  expect_eq "takeover file" "$$" "$(cat "$LOCK_FILE.takeover" 2>/dev/null)"
  expect_eq "upgrade calls" "" "$(calls_for upgrade)"
  # Without a takeover in progress the empty lock is taken over.
  rm -f "$LOCK_FILE.takeover" "$T/opkg/calls"
  run_upgrader -y
  expect_rc 0
  expect_eq "upgrade calls" "a" "$(calls_for upgrade)"
  [ -e "$LOCK_FILE" ] && fail "lock file left behind"
  expect_no_lock_leftovers "empty lock"
}

test_two_starters_against_a_stale_lock() {
  upgradable a
  echo 0.3 >"$T/opkg/delay-update"
  rounds=${LOCK_RACE_ROUNDS:-30}
  i=0
  while [ "$i" -lt "$rounds" ]; do
    i=$((i + 1))
    dead_pid >"$LOCK_FILE"
    rm -f "$T/opkg/calls"
    PATH="$RUN_PATH" $TIMEOUT $SHELL_CMD "$UPGRADER" -y </dev/null >"$T/out1" 2>&1 &
    p1=$!
    PATH="$RUN_PATH" $TIMEOUT $SHELL_CMD "$UPGRADER" -y </dev/null >"$T/out2" 2>&1 &
    p2=$!
    wait "$p1"; r1=$?
    wait "$p2"; r2=$?
    st=$(printf '%s\n' "$r1" "$r2" | sort | tr '\n' ' ' | sed 's/ $//')
    if [ "$st" != "0 1" ] || [ "$(calls_for upgrade)" != "a" ]; then
      fail "round $i: exit statuses '$st', upgrade calls '$(calls_for upgrade)'"
      break
    fi
    [ -e "$LOCK_FILE" ] && { fail "round $i: lock file left behind"; break; }
    expect_no_lock_leftovers "round $i"
  done
}

test_dead_takeover_file_is_cleared() {
  upgradable a
  dead_pid >"$LOCK_FILE"
  dead_pid >"$LOCK_FILE.takeover"
  run_upgrader -y
  expect_rc 1
  expect_eq "upgrade calls (first start)" "" "$(calls_for upgrade)"
  [ -e "$LOCK_FILE.takeover" ] && fail "the dead takeover file is still there"
  rm -f "$T/opkg/calls"
  run_upgrader -y
  expect_rc 0
  expect_eq "upgrade calls (next start)" "a" "$(calls_for upgrade)"
  [ -e "$LOCK_FILE" ] && fail "lock file left behind"
  expect_no_lock_leftovers "dead takeover"
}

test_two_instances_make_one_run() {
  upgradable a
  echo 1 >"$T/opkg/delay-update"
  PATH="$RUN_PATH" $TIMEOUT $SHELL_CMD "$UPGRADER" -y </dev/null >"$T/out1" 2>&1 &
  p1=$!
  PATH="$RUN_PATH" $TIMEOUT $SHELL_CMD "$UPGRADER" -y </dev/null >"$T/out2" 2>&1 &
  p2=$!
  wait "$p1"; r1=$?
  wait "$p2"; r2=$?
  expect_eq "exit statuses" "0 1" "$(printf '%s\n' "$r1" "$r2" | sort | tr '\n' ' ' | sed 's/ $//')"
  expect_eq "upgrade calls" "a" "$(calls_for upgrade)"
  [ -e "$LOCK_FILE" ] && fail "lock file left behind"
}

test_missing_option_value_exits_1() {
  upgradable a
  for opt in --priority --removal-list --log-file --backup-dir --min-disk --min-mem; do
    rm -f "$T/opkg/calls"
    run_upgrader -y "$opt"
    expect_rc 1
    [ -s "$T/opkg/calls" ] && fail "$opt without value: opkg was called"
  done
}

test_feed_update_failure_exits_1() {
  upgradable a
  : >"$T/opkg/fail-update"
  run_upgrader -y
  expect_rc 1
  expect_eq "upgrade calls" "" "$(calls_for upgrade)"
}

test_list_upgradable_failure_exits_1() {
  upgradable a
  installed old-a
  removal_list old-a
  : >"$T/opkg/fail-list-upgradable"
  run_upgrader -y
  expect_rc 1
  expect_no_changing_calls "-y"
  grep -F '[ERROR]' "$LOG_FILE" 2>/dev/null | grep -Fq 'opkg list-upgradable failed (rc=255).' ||
    fail "no error about opkg list-upgradable in the log"
  grep -Fq 'Could not lock /run/opkg.lock' "$LOG_FILE" || fail "the output of opkg is not in the log"
  for mode in --dry-run --list-upgrades; do
    rm -f "$T/opkg/calls"
    run_upgrader "$mode"
    expect_rc 1
    expect_no_changing_calls "$mode"
  done
}

test_upgrade_check_reports_failed_list() {
  # Nothing to upgrade: 1 without an error message.
  run_upgrader --upgrade-check
  expect_rc 1
  expect_eq "stderr without upgrades" "" "$(cat "$T/err")"
  # The list cannot be read: 1 and the error on stderr.
  upgradable a
  : >"$T/opkg/fail-list-upgradable"
  run_upgrader --upgrade-check
  expect_rc 1
  expect_contains "stderr" "opkg list-upgradable failed (rc=255)." "$(cat "$T/err")"
  expect_no_changing_calls "--upgrade-check"
}

test_error_detail_lines_are_not_packages() {
  {
    echo "Collected errors:"
    echo " * pkg_hash_check_unresolved: cannot find dependency libx - 1.0 for b"
    echo " * opkg_solver_install: Cannot install package c - 2.0."
  } >"$T/opkg/upgradable"
  upgradable a
  run_upgrader -y
  expect_rc 0
  expect_eq "upgrade calls" "a" "$(calls_for upgrade)"
}

test_malformed_names_are_skipped() {
  {
    echo "-force-depends - 1.0 - 1.1"
    echo "a b - 1.0 - 1.1"
    echo "x|y - 1.0 - 1.1"
    echo "p/q - 1.0 - 1.1"
    echo "r;s - 1.0 - 1.1"
    echo "Not selecting ba;d 1.2 as installing it would break existing dependencies."
    echo "Not downgrading package -evil on root from 2.0 to 1.0."
    echo "Not downgrading package e/vil on root from 2.0 to 1.0."
  } >"$T/opkg/upgradable"
  upgradable good
  run_upgrader -y --allow-downgrades --json
  expect_rc 0
  expect_eq "upgrade calls" "good" "$(calls_for upgrade)"
  expect_eq "install calls" "" "$(calls_for install)"
  for bad in "-force-depends" "a b" "x|y" "p/q" "r;s" "ba;d" "-evil" "e/vil"; do
    expect_log_warning "line with '$bad'" "$bad"
  done
  j=$(json_line)
  expect_contains "json" '"skipped":[],' "$j"
}

test_kernel_names_are_skipped() {
  upgradable kernel-image-4.10.12 kernel-module-x-4.10.12 kmod-y kernel a
  run_upgrader -y
  expect_rc 0
  expect_eq "upgrade calls" "a" "$(calls_for upgrade)"
  rm -f "$T/opkg/calls"
  run_upgrader -y --allow-kmods
  expect_rc 0
  expect_eq "upgrade calls with --allow-kmods" \
    "kernel-image-4.10.12 kernel-module-x-4.10.12 kmod-y kernel a" "$(calls_for upgrade)"
}

test_json_summary_has_removed() {
  upgradable a
  installed old-a
  removal_list old-a
  run_upgrader -y --json
  expect_rc 0
  j=$(json_line)
  expect_contains "json" '"upgraded":[{"name":"a","from":"1.0","to":"1.1"}],' "$j"
  expect_contains "json" '"failed":[],' "$j"
  expect_contains "json" '"skipped":[],' "$j"
  expect_contains "json" '"summary":{"upgraded":1,"failed":0,"skipped":0},' "$j"
  expect_contains "json" '"transaction":{"id":"' "$j"
  expect_contains "json" '"meta":{"host":"' "$j"
  case "$j" in
    *'},"removed":["old-a"],"installed":[]}') ;;
    *) fail "json does not end with the removed and installed keys: '$j'" ;;
  esac
  if command -v python3 >/dev/null 2>&1; then
    printf '%s' "$j" | python3 -c 'import json, sys; json.load(sys.stdin)' 2>/dev/null ||
      fail "json summary is not valid JSON: '$j'"
  fi
}

# calls_lines : every recorded opkg call, one per line, joined with ";"
calls_lines() {
  [ -f "$T/opkg/calls" ] || return 0
  tr '\n' ';' <"$T/opkg/calls"
}

test_no_recommends_flag() {
  upgradable a b
  run_upgrader -y --no-recommends
  expect_rc 0
  calls=";$(calls_lines)"
  expect_contains "calls" ";--no-install-recommends upgrade a;" "$calls"
  expect_contains "calls" ";--no-install-recommends upgrade b;" "$calls"
  grep -q '^upgrade ' "$T/opkg/calls" && fail "upgrade call without the option: $(calls_lines)"
}

test_recommends_default_unchanged() {
  upgradable a b
  run_upgrader -y
  expect_rc 0
  grep -q -- '--no-install-recommends' "$T/opkg/calls" && fail "option in a default run: $(calls_lines)"
  grep '^upgrade ' "$T/opkg/calls" | tr '\n' ';' >"$T/upgrade-lines"
  expect_eq "upgrade lines" "upgrade a;upgrade b;" "$(cat "$T/upgrade-lines")"
}

test_no_recommends_on_forced_downgrade() {
  upgradable a
  refuse_downgrade a
  run_upgrader -y --allow-downgrades --no-recommends
  expect_rc 0
  calls=";$(calls_lines)"
  expect_contains "calls" ";--no-install-recommends upgrade a;" "$calls"
  expect_contains "calls" ";--no-install-recommends install --force-downgrade a;" "$calls"
  grep -q '^install ' "$T/opkg/calls" && fail "retry without the option: $(calls_lines)"
  # Without the option the retry stays as it is.
  : >"$T/opkg/calls"
  run_upgrader -y --allow-downgrades
  expect_rc 0
  calls=";$(calls_lines)"
  expect_contains "calls" ";install --force-downgrade a;" "$calls"
  grep -q -- '--no-install-recommends' "$T/opkg/calls" && fail "option in a default run: $(calls_lines)"
}

# opkg turns a boolean option on whenever a configuration line names it and
# reports "Duplicate boolean option" on every call that names it again.
test_no_recommends_left_to_opkg_conf_dir() {
  mkdir -p "$OPKG_CONF_DIR"
  printf 'dest root /\noption no_install_recommends 1\n' >"$OPKG_CONF_DIR/opkg.conf"
  upgradable a b
  refuse_downgrade a
  run_upgrader -y --allow-downgrades --no-recommends
  expect_rc 0
  grep -q -- '--no-install-recommends' "$T/opkg/calls" && fail "option although the configuration sets it: $(calls_lines)"
  calls=";$(calls_lines)"
  expect_contains "calls" ";upgrade a;" "$calls"
  expect_contains "calls" ";install --force-downgrade a;" "$calls"
  expect_contains "calls" ";upgrade b;" "$calls"
  expect_eq "note in the log" "1" "$(grep -Fc "opkg's configuration" "$LOG_FILE")"
}

# opkg 0.5.0 reads only the files in its configuration directory unless
# -f names another; an option in $OPKG_CONF, where /etc/opkg.conf would
# lie, sets nothing.
test_no_recommends_ignores_a_file_opkg_does_not_read() {
  printf '  option   no_install_recommends\n' >"$OPKG_CONF"
  upgradable a
  run_upgrader -y --no-recommends
  expect_rc 0
  expect_contains "calls" ";--no-install-recommends upgrade a;" ";$(calls_lines)"
}

test_feed_check_ignores_a_file_opkg_does_not_read() {
  mkdir -p "$OPKG_CONF_DIR"
  printf 'src/gz base http://feed.example/base\n' >"$OPKG_CONF_DIR/base.conf"
  printf 'src/gz stray http://stray.example/stray\n' >"$OPKG_CONF"
  run_upgrader -y
  expect_rc 0
  grep -q 'Probing feed: http://feed.example/base' "$LOG_FILE" || fail "configured feed not probed: $(cat "$LOG_FILE")"
  grep -q 'stray.example' "$LOG_FILE" && fail "feed of a file opkg does not read probed"
}

test_no_recommends_ignores_a_commented_option() {
  mkdir -p "$OPKG_CONF_DIR"
  printf '# option no_install_recommends 1\noption no_install_recommends_x 1\noption autoremove 1\n' >"$OPKG_CONF_DIR/opkg.conf"
  upgradable a
  run_upgrader -y --no-recommends
  expect_rc 0
  expect_contains "calls" ";--no-install-recommends upgrade a;" ";$(calls_lines)"
  grep -Fq "opkg's configuration" "$LOG_FILE" && fail "note without the option in the configuration"
}

test_downgrade_retry_after_status_0() {
  # opkg 0.5.0 refuses a downgrade with status 0.
  upgradable a b
  refuse_downgrade a
  run_upgrader -y --allow-downgrades --json
  expect_rc 0
  expect_eq "install calls" "--force-downgrade a" "$(calls_for install)"
  j=$(json_line)
  expect_contains "json" '"upgraded":[{"name":"a","from":"1.0","to":"1.1"},{"name":"b","from":"1.0","to":"1.1"}],' "$j"
  # The refused first attempt is not shown when the retry succeeded.
  grep -q 'Not downgrading' "$T/out" && fail "output of the refused attempt on stdout"
  grep -q 'Not downgrading package a' "$LOG_FILE" || fail "output of the refused attempt not in the log"
}

test_refused_downgrade_is_skipped() {
  upgradable a b
  refuse_downgrade a
  run_upgrader -y --json
  expect_rc 0
  expect_eq "install calls" "" "$(calls_for install)"
  j=$(json_line)
  expect_contains "json" '"upgraded":[{"name":"b","from":"1.0","to":"1.1"}],' "$j"
  expect_contains "json" '"failed":[],' "$j"
  expect_contains "json" '"skipped":[{"name":"a","to":"1.1","reason":"downgrade_prevented"}],' "$j"
}

test_package_removed_by_opkg_is_not_upgraded() {
  upgradable image-content old-dep c
  installed image-content old-dep c
  printf 'image-content old-dep\n' >"$T/opkg/upgrade-removes"
  run_upgrader -y --json --jsonl
  expect_rc 0
  expect_eq "upgrade calls" "image-content c" "$(calls_for upgrade)"
  j=$(json_line)
  expect_contains "json" '"failed":[],' "$j"
  expect_contains "json" '{"name":"old-dep","to":"1.1","reason":"removed_by_opkg"}' "$j"
  grep -Fqx '{"event":"skip","package":"old-dep","new":"1.1","reason":"removed_by_opkg"}' "$T/out" ||
    fail "no jsonl skip event for old-dep"
}

test_script_output_is_not_a_removal() {
  upgradable a cron foo bar
  installed a cron foo bar
  {
    printf 'a\t  Removing cron (old job)\n'
    printf 'a\tRemoving foo (old config)\n'
    printf 'a\t  Removing bar (1.0) from root...\n'
    printf 'a\tRemoving bar (old config) from root...\n'
  } >"$T/opkg/upgrade-prints"
  run_upgrader -y --json
  expect_rc 0
  expect_eq "upgrade calls" "a cron foo bar" "$(calls_for upgrade)"
  case "$(json_line)" in
    *removed_by_opkg*) fail "a script line counted as a removal: $(json_line)" ;;
  esac
}

test_failed_upgrade_records_no_removal() {
  upgradable a dep
  installed a dep
  fail_upgrade a
  printf 'a dep\n' >"$T/opkg/upgrade-removes"
  run_upgrader -y --json
  expect_rc 2
  expect_eq "upgrade calls" "a dep" "$(calls_for upgrade)"
  case "$(json_line)" in
    *removed_by_opkg*) fail "a failed upgrade recorded a removal: $(json_line)" ;;
  esac
}

test_package_to_be_removed_is_not_upgraded() {
  upgradable a old-a b
  installed a old-a b
  removal_list old-a
  run_upgrader -y --json
  expect_rc 0
  expect_eq "upgrade calls" "a b" "$(calls_for upgrade)"
  expect_eq "remove calls" "old-a" "$(calls_for remove)"
  j=$(json_line)
  expect_contains "json" '{"name":"old-a","to":"1.1","reason":"to_be_removed"}' "$j"
  expect_contains "json" '"removed":["old-a"]' "$j"
}

test_no_recommends_only_on_installing_calls() {
  upgradable a
  installed old-a keep
  removal_list old-a
  run_upgrader -y --no-recommends
  expect_rc 0
  expect_contains "calls" "remove old-a" "$(calls_lines)"
  for c in configure update list-upgradable list-installed remove; do
    grep -q "^$c" "$T/opkg/calls" || fail "no plain '$c' call: $(calls_lines)"
  done
  grep -- '--no-install-recommends' "$T/opkg/calls" | grep -v '^--no-install-recommends upgrade ' &&
    fail "option on a call that installs nothing: $(calls_lines)"
}

test_lic_packages_installed() {
  installed busybox busybox-syslog neutrino
  feed_pkg busybox busybox
  feed_pkg busybox-syslog busybox
  feed_pkg busybox-lic busybox
  feed_pkg neutrino neutrino
  feed_pkg neutrino-lic neutrino other
  feed_pkg unused-lic unused
  run_upgrader -y --lic-packages --json --jsonl
  expect_rc 0
  expect_eq "install calls" "busybox-lic neutrino-lic" "$(calls_for install)"
  expect_eq "number of install calls" "1" "$(count_calls install)"
  expect_eq "remove calls" "" "$(calls_for remove)"
  expect_contains "json" '"installed":["busybox-lic","neutrino-lic"]' "$(json_line)"
  grep -Fqx '{"event":"install","package":"busybox-lic","status":"ok"}' "$T/out" ||
    fail "no jsonl ok event for busybox-lic"
  grep -Fq 'Done: upgraded=0 failed=0 skipped=0 removed=0 installed=2' "$LOG_FILE" ||
    fail "the Done line does not count the licence packages"
}

test_lic_packages_off_by_default() {
  installed busybox old-lic
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  feed_pkg old-lic old
  run_upgrader -y
  expect_rc 0
  expect_eq "install calls" "" "$(calls_for install)"
  expect_eq "remove calls" "" "$(calls_for remove)"
  expect_eq "list-installed calls" "0" "$(count_calls list-installed)"
}

# The packages oe-pkgdata-util glob skips get no licence package.
test_lic_packages_skip_what_lic_pkgs_skips() {
  installed foo-dev foo-dbg foo-doc foo-staticdev bar-locale-de locale-base-de kernel-module-x
  for p in foo-dev foo-dbg foo-doc foo-staticdev; do
    feed_pkg "$p" foo
  done
  feed_pkg foo-lic foo
  feed_pkg bar-locale-de bar
  feed_pkg bar-lic bar
  feed_pkg locale-base-de glibc-locale
  feed_pkg glibc-locale-lic glibc-locale
  feed_pkg kernel-module-x linux
  feed_pkg linux-lic linux
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "install calls" "" "$(calls_for install)"
}

# As oe-pkgdata-util glob: NAME-lic when the feed has it, otherwise the
# licence package of NAME's recipe.
test_lic_package_of_the_own_name_comes_first() {
  installed libfoo
  feed_pkg libfoo foo
  feed_pkg libfoo-lic libfoo
  feed_pkg foo-lic foo
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "install calls" "libfoo-lic" "$(calls_for install)"
}

test_orphaned_lic_package_is_removed() {
  installed busybox busybox-lic old-lic
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  feed_pkg old-lic old
  run_upgrader -y --lic-packages --json --jsonl
  expect_rc 0
  expect_eq "install calls" "" "$(calls_for install)"
  expect_eq "remove calls" "old-lic" "$(calls_for remove)"
  expect_contains "json" '"removed":["old-lic"]' "$(json_line)"
  grep -Fqx '{"event":"remove","package":"old-lic","status":"ok"}' "$T/out" ||
    fail "no jsonl ok event for old-lic"
}

# A -lic package the lists do not name as the licence package of a
# recipe of that name is not the updater's to remove.
test_unknown_lic_packages_are_kept() {
  installed local-lic other-lic
  feed_pkg other-lic something
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "remove calls" "" "$(calls_for remove)"
  expect_eq "install calls" "" "$(calls_for install)"
}

# A feed without licence packages: the option changes nothing, also for
# licence packages an image brought along.
test_lic_packages_without_any_in_the_feed() {
  installed busybox neutrino busybox-lic
  feed_pkg busybox busybox
  feed_pkg neutrino neutrino
  run_upgrader -y --lic-packages --json
  expect_rc 0
  expect_eq "install calls" "" "$(calls_for install)"
  expect_eq "remove calls" "" "$(calls_for remove)"
  expect_contains "json" '"installed":[]' "$(json_line)"
}

# Debian renaming gives the licence package of a library recipe the
# library's name; the renamed package provides RECIPE-lic.
test_lic_renamed_licence_package_of_the_recipe() {
  installed libasound2
  feed_pkg libasound2 alsa-lib
  feed_pkg libasound-lic alsa-lib base 'Provides: alsa-lib-lic'
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "install calls" "libasound-lic" "$(calls_for install)"
}

test_orphaned_renamed_lic_package_is_removed() {
  installed busybox libasound-lic
  feed_pkg busybox busybox
  feed_pkg libasound2 alsa-lib
  feed_pkg libasound-lic alsa-lib base 'Provides: libasound-license, alsa-lib-lic (= 1.2.6)'
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "remove calls" "libasound-lic" "$(calls_for remove)"
}

# opkg refuses to remove a package an installed one depends on, also
# when the dependency names the licence package by what it provides.
test_lic_package_an_installed_package_depends_on_is_kept() {
  installed app other-lic libasound-lic
  feed_pkg app app base 'Depends: other-lic (>= 1.0), alsa-lib-lic'
  feed_pkg other-lic other
  feed_pkg libasound-lic alsa-lib base 'Provides: alsa-lib-lic'
  printf 'other-lic app\nlibasound-lic app\n' >"$T/opkg/remove-blocked-by"
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "remove calls" "" "$(calls_for remove)"
}

# A dependency only keeps a licence package; opkg installs what a package
# depends on together with it, and of alternatives one installed is enough.
test_lic_dependencies_install_no_licence_package() {
  installed app x-lic y-lic
  feed_pkg app app base 'Depends: x-lic | y-lic, z-lic'
  feed_pkg x-lic x
  feed_pkg y-lic y
  feed_pkg z-lic z
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "install calls" "" "$(calls_for install)"
  expect_eq "remove calls" "" "$(calls_for remove)"
}

# opkg refuses to remove a package that an installed package pre-depends
# on, depends on or recommends, also by a name it provides, in any of the
# feed's entries of that package.
test_lic_package_any_relation_names_is_kept() {
  installed app p-lic qq-lic r-lic
  feed_pkg app app base 'Pre-Depends: p-lic' 'Depends: q-licence'
  feed_pkg app app extra 'Recommends: r-lic'
  feed_pkg p-lic p
  feed_pkg qq-lic q base 'Provides: q-lic, q-licence'
  feed_pkg r-lic r
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "remove calls" "" "$(calls_for remove)"
}

# Without the list of a configured feed, a licence package that the
# packages of that feed need could look unneeded.
test_lic_nothing_is_removed_while_a_feed_list_is_missing() {
  installed busybox old-lic
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  feed_pkg old-lic old
  printf 'src/gz missing http://feed.example/missing\n' >>"$OPKG_CONF_DIR/feeds.conf"
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "install calls" "busybox-lic" "$(calls_for install)"
  expect_eq "remove calls" "" "$(calls_for remove)"
  expect_log_warning "missing list" "missing"
}

# opkg reads only the lists of the feeds its configuration directory
# names. Neither a list left behind by a feed that is gone nor one of a
# feed named only in $OPKG_CONF (a file opkg 0.5.0 does not read without
# -f) changes the plan.
test_lic_lists_of_unconfigured_feeds_are_ignored() {
  installed busybox old-lic other-lic
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  list_pkg old-lic old gone
  list_pkg other-lic other extra
  printf 'src/gz extra http://feed.example/extra\n' >"$OPKG_CONF"
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "install calls" "busybox-lic" "$(calls_for install)"
  expect_eq "remove calls" "" "$(calls_for remove)"
}

# opkg also reads "Package:NAME" without a blank, and the fields of a
# stanza in any order; the last stanza of a list needs no blank line.
test_lic_feed_stanza_spellings() {
  installed libx
  mkdir -p "$OPKG_LISTS_DIR" "$OPKG_CONF_DIR"
  printf 'src/gz base http://feed.example/base\n' >"$OPKG_CONF_DIR/feeds.conf"
  printf 'OE: x\nPackage:libx\nVersion: 1.0\n\nPackage: x-lic\nOE: x' >"$OPKG_LISTS_DIR/base"
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "install calls" "x-lic" "$(calls_for install)"
}

# With verbose_status_file, opkg list-installed prints the further lines
# of a description indented; they name no package, neither when the
# plan is made nor when the result is read back.
test_lic_description_lines_are_not_packages() {
  installed busybox
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  feed_pkg old-lic old
  printf ' old-lic - 1.0 and\n busybox-lic - 1.0 in a description\n' >"$T/opkg/list-installed-extra"
  fail_install busybox-lic
  run_upgrader -y --lic-packages --json
  expect_rc 2
  expect_eq "install calls" "busybox-lic" "$(calls_for install)"
  expect_eq "remove calls" "" "$(calls_for remove)"
  expect_contains "json" '{"name":"busybox-lic","from":"","to":"","reason":"install_failed"}' "$(json_line)"
}

test_lic_packages_after_upgrades_and_removal_list() {
  upgradable busybox
  installed old-app old-lic busybox
  feed_pkg old-app old
  feed_pkg old-lic old
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  removal_list old-app
  : >"$T/opkg/fail-configure-once"
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "remove calls" "old-app old-lic" "$(calls_for remove)"
  expect_eq "install calls" "busybox-lic" "$(calls_for install)"
  [ "$(first_call_line install)" -gt "$(first_call_line upgrade)" ] ||
    fail "licence packages must come after the upgrades"
  [ "$(first_call_line install)" -gt "$(first_call_line remove)" ] ||
    fail "licence packages must come after the removal list"
  expect_eq "configure calls" "2" "$(count_calls configure)"
  [ "$(awk '$1 == "configure" { n = NR } END { print n + 0 }' "$T/opkg/calls")" -gt "$(first_call_line install)" ] ||
    fail "the second opkg configure must come after the licence packages: $(calls_lines)"
  [ "$(awk '$1 == "configure" { n = NR } END { print n + 0 }' "$T/opkg/calls")" -gt "$(awk '$1 == "remove" { n = NR } END { print n + 0 }' "$T/opkg/calls")" ] ||
    fail "the second opkg configure must come after the last licence removal: $(calls_lines)"
}

test_lic_install_failure_exits_2() {
  installed busybox neutrino
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  feed_pkg neutrino neutrino
  feed_pkg neutrino-lic neutrino
  fail_install busybox-lic
  run_upgrader -y --lic-packages --json --jsonl
  expect_rc 2
  j=$(json_line)
  expect_contains "json" '"installed":["neutrino-lic"]' "$j"
  expect_contains "json" '{"name":"busybox-lic","from":"","to":"","reason":"install_failed"}' "$j"
  grep -Fqx '{"event":"install","package":"busybox-lic","status":"fail"}' "$T/out" ||
    fail "no jsonl fail event for busybox-lic"
}

test_lic_failed_install_call_configures_again() {
  installed busybox
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  printf '%s\n' busybox-lic >"$T/opkg/install-unconfigured"
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "install calls" "busybox-lic" "$(calls_for install)"
  expect_eq "configure calls" "2" "$(count_calls configure)"
  [ "$(awk '$1 == "configure" { n = NR } END { print n + 0 }' "$T/opkg/calls")" -gt "$(first_call_line install)" ] ||
    fail "opkg configure must run again after the failed install call: $(calls_lines)"
  expect_log_warning "install call" "opkg configure runs again"
}

test_lic_unconfigured_licence_package_exits_2() {
  installed busybox
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  printf '%s\n' busybox-lic >"$T/opkg/install-unconfigured"
  printf '1\n' >"$T/opkg/fail-configure-after"
  run_upgrader -y --lic-packages --json
  expect_rc 2
  expect_eq "configure calls" "2" "$(count_calls configure)"
  expect_contains "json" '{"name":"opkg-configure","from":"","to":"","reason":"configure_failed"}' "$(json_line)"
}

# opkg 0.5.0 stops a removal of several packages at the first one it
# fails to remove; the licence packages after it are removed all the same.
test_lic_removal_goes_on_after_a_failure() {
  installed busybox a-lic b-lic
  feed_pkg busybox busybox
  feed_pkg a-lic a
  feed_pkg b-lic b
  fail_remove a-lic
  run_upgrader -y --lic-packages --json --jsonl
  expect_rc 2
  j=$(json_line)
  expect_contains "json" '"removed":["b-lic"]' "$j"
  expect_contains "json" '{"name":"a-lic","from":"","to":"","reason":"remove_failed"}' "$j"
  grep -Fqx '{"event":"remove","package":"a-lic","status":"fail"}' "$T/out" ||
    fail "no jsonl fail event for a-lic"
}

# Only the installed version of app depends on old-lic; its feed entry
# does not, so the upgrader tries the removal and opkg refuses it.
test_lic_removal_refused_by_the_installed_version_exits_2() {
  installed app old-lic
  feed_pkg app app
  feed_pkg old-lic old
  printf 'old-lic app\n' >"$T/opkg/remove-blocked-by"
  run_upgrader -y --lic-packages --json
  expect_rc 2
  expect_eq "remove calls" "old-lic" "$(calls_for remove)"
  expect_contains "json" '{"name":"old-lic","from":"","to":"","reason":"remove_failed"}' "$(json_line)"
}

test_lic_packages_change_nothing_in_readonly_modes() {
  installed busybox old-lic
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  feed_pkg old-lic old
  for cand in none a; do
    [ "$cand" = a ] && upgradable a
    for mode in --dry-run --list-upgrades --upgrade-check; do
      rm -f "$T/opkg/calls"
      run_upgrader "$mode" --lic-packages
      want=0
      [ "$mode" = --upgrade-check ] && [ "$cand" = none ] && want=1
      expect_rc "$want"
      expect_no_changing_calls "$mode"
      [ "$mode" = --dry-run ] && continue
      expect_eq "list-installed calls ($mode, candidates: $cand)" "0" "$(count_calls list-installed)"
    done
  done
  rm -f "$T/opkg/calls"
  run_upgrader -y --dry-run --lic-packages --json --jsonl
  expect_rc 0
  expect_no_changing_calls "-y --dry-run"
  grep -Fq 'Would install busybox-lic' "$LOG_FILE" || fail "dry-run does not log the installation of busybox-lic"
  grep -Fq 'Would remove old-lic' "$LOG_FILE" || fail "dry-run does not log the removal of old-lic"
  j=$(json_line)
  expect_contains "json" '"installed":["busybox-lic"]' "$j"
  expect_contains "json" '"removed":["old-lic"]' "$j"
  grep -Fqx '{"event":"install","package":"busybox-lic","status":"dryrun"}' "$T/out" ||
    fail "no jsonl dryrun event for busybox-lic"
  grep -Fqx '{"event":"remove","package":"old-lic","status":"dryrun"}' "$T/out" ||
    fail "no jsonl dryrun event for old-lic"
}

test_lic_packages_need_confirmation() {
  installed busybox
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  run_upgrader --lic-packages
  expect_rc 1
  expect_eq "install calls" "" "$(calls_for install)"
  grep -Fq 'Non-interactive session without --yes' "$LOG_FILE" ||
    fail "the run did not stop at the confirmation"
}

# opkg takes the first "option lists_dir" it reads, with or without
# double quotes around the value.
test_lic_lists_dir_from_opkg_conf() {
  installed busybox
  OPKG_LISTS_DIR=$T/conf-lists
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  unset OPKG_LISTS_DIR
  mkdir -p "$OPKG_CONF_DIR"
  printf '#option lists_dir %s\noption lists_dir   "%s"\noption lists_dir %s\n' \
    "$T/lists" "$T/conf-lists" "$T/lists" >"$OPKG_CONF_DIR/opkg.conf"
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "install calls" "busybox-lic" "$(calls_for install)"
}

# opkg keeps the lists compressed when its configuration names
# compress_list_files, whatever value follows. The updater does not read
# them and says so.
test_lic_compressed_lists_are_refused() {
  installed busybox
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  printf 'option compress_list_files 0\n' >"$OPKG_CONF_DIR/opkg.conf"
  run_upgrader -y --lic-packages --json --jsonl
  expect_rc 2
  expect_eq "install calls" "" "$(calls_for install)"
  expect_contains "json" '{"name":"lic-packages","from":"","to":"","reason":"lists_compressed"}' "$(json_line)"
  grep -Fqx '{"event":"lic-packages","package":"lic-packages","status":"fail","reason":"lists_compressed"}' "$T/out" ||
    fail "no jsonl fail event for the compressed lists"
}

# A list that cannot be read stops the licence step instead of making a
# plan from the lists that are left.
test_lic_unreadable_list_exits_2() {
  installed busybox old-lic
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  feed_pkg old-lic old other
  chmod 000 "$OPKG_LISTS_DIR/other"
  if [ -r "$OPKG_LISTS_DIR/other" ]; then
    chmod 644 "$OPKG_LISTS_DIR/other"
    fail "cannot make a feed list unreadable; run the tests as a normal user"
    return
  fi
  run_upgrader -y --lic-packages --json --jsonl
  chmod 644 "$OPKG_LISTS_DIR/other"
  expect_rc 2
  expect_eq "install calls" "" "$(calls_for install)"
  expect_eq "remove calls" "" "$(calls_for remove)"
  expect_contains "json" '{"name":"lic-packages","from":"","to":"","reason":"lists_unreadable"}' "$(json_line)"
  grep -Fqx '{"event":"lic-packages","package":"lic-packages","status":"fail","reason":"lists_unreadable"}' "$T/out" ||
    fail "no jsonl fail event for the unreadable list"
}

test_lic_list_installed_failure_exits_2() {
  installed busybox
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  : >"$T/opkg/fail-list-installed"
  run_upgrader -y --lic-packages --json --jsonl
  expect_rc 2
  expect_contains "json" '{"name":"lic-packages","from":"","to":"","reason":"list_installed_failed"}' "$(json_line)"
  expect_eq "install calls" "" "$(calls_for install)"
  grep -Fqx '{"event":"lic-packages","package":"lic-packages","status":"fail","reason":"list_installed_failed"}' "$T/out" ||
    fail "no jsonl fail event for the installed list"
}

test_lic_list_installed_failure_after_the_changes_exits_2() {
  installed busybox
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  echo 1 >"$T/opkg/fail-list-installed-after"
  run_upgrader -y --lic-packages --json --jsonl
  expect_rc 2
  expect_eq "install calls" "busybox-lic" "$(calls_for install)"
  expect_contains "json" '{"name":"lic-packages","from":"","to":"","reason":"list_installed_failed"}' "$(json_line)"
  grep -Fqx '{"event":"lic-packages","package":"lic-packages","status":"fail","reason":"list_installed_failed"}' "$T/out" ||
    fail "no jsonl fail event for the installed list"
}

test_malformed_lic_names_are_skipped() {
  installed weird
  feed_pkg weird 'we*rd'
  feed_pkg 'we*rd-lic' 'we*rd'
  run_upgrader -y --lic-packages
  expect_rc 0
  expect_eq "install calls" "" "$(calls_for install)"
  expect_log_warning "malformed name" 'we*rd-lic'
}

test_wrapper_passes_no_recommends() {
  d=$(stub_wrapper_dir 0)
  PATH="$RUN_PATH" $SHELL_CMD "$d/system-update" </dev/null >"$T/out" 2>"$T/err"
  RC=$?
  expect_rc 0
  case "$(tr '\n' ' ' <"$T/stub-args")" in
    "-y --no-recommends --priority "*) ;;
    *) fail "arguments of the upgrader: $(tr '\n' ' ' <"$T/stub-args")" ;;
  esac
}

test_wrapper_passes_priority() {
  upgradable a b systemd c busybox
  run_wrapper
  expect_rc 0
  expect_eq "upgrade order" "systemd busybox a b c" "$(calls_for upgrade)"
}

test_wrapper_passes_arguments() {
  d=$(stub_wrapper_dir 0)
  PATH="$RUN_PATH" $SHELL_CMD "$d/system-update" --dry-run --json </dev/null >"$T/out" 2>"$T/err"
  RC=$?
  expect_rc 0
  expect_eq "arguments of the upgrader" "-y --no-recommends --priority systemd busybox coreutils --lic-packages --dry-run --json" \
    "$(tr '\n' ' ' <"$T/stub-args" | sed 's/ $//')"
  expect_contains "stdout" "stub upgrader output" "$(cat "$T/out")"
}

test_wrapper_status_ok() {
  upgradable a
  run_wrapper
  expect_rc 0
  last=$(tail -n 1 "$T/out")
  expect_contains "status line" "OK" "$last"
  expect_contains "status line" "System update" "$last"
}

test_wrapper_status_partial() {
  upgradable a b
  fail_upgrade b
  run_wrapper
  expect_rc 2
  last=$(tail -n 1 "$T/out")
  expect_contains "status line" "Warn" "$last"
  expect_contains "status line" "System update finished, but some packages failed (see $LOG_FILE)" "$last"
  # The line names the default log file when LOG_FILE is not set.
  d=$(stub_wrapper_dir 2)
  env -u LOG_FILE PATH="$RUN_PATH" $SHELL_CMD "$d/system-update" </dev/null >"$T/out" 2>"$T/err"
  expect_contains "default log file" "(see /tmp/opkg-upgrade.log)" "$(tail -n 1 "$T/out")"
}

test_wrapper_status_error() {
  upgradable a
  echo $$ >"$LOCK_FILE"
  run_wrapper
  expect_rc 1
  last=$(tail -n 1 "$T/out")
  expect_contains "status line" "Error" "$last"
  expect_contains "status line" "System update ...failed" "$last"
  [ -s "$T/opkg/calls" ] && fail "opkg was called: $(tr '\n' ';' <"$T/opkg/calls")"
}

test_wrapper_makes_no_opkg_call_itself() {
  d=$(stub_wrapper_dir 0)
  PATH="$RUN_PATH" $SHELL_CMD "$d/system-update" </dev/null >"$T/out" 2>"$T/err"
  RC=$?
  expect_rc 0
  [ -s "$T/opkg/calls" ] && fail "the wrapper called opkg: $(tr '\n' ';' <"$T/opkg/calls")"
  expect_eq "arguments of the upgrader" "-y --no-recommends --priority systemd busybox coreutils --lic-packages" \
    "$(tr '\n' ' ' <"$T/stub-args" | sed 's/ $//')"
}

test_wrapper_installs_lic_packages() {
  installed busybox
  feed_pkg busybox busybox
  feed_pkg busybox-lic busybox
  run_wrapper
  expect_rc 0
  expect_eq "install calls" "busybox-lic" "$(calls_for install)"
}

test_wrapper_without_upgrader() {
  mkdir -p "$T/lone"
  cp "$WRAPPER" "$T/lone/system-update"
  PATH="$RUN_PATH" $SHELL_CMD "$T/lone/system-update" </dev/null >"$T/out" 2>"$T/err"
  RC=$?
  expect_rc 1
  expect_contains "status line" "Error" "$(tail -n 1 "$T/out")"
  [ -s "$T/opkg/calls" ] && fail "opkg was called: $(tr '\n' ';' <"$T/opkg/calls")"
  expect_gui_error "opkg-upgrade.sh not found"
}

test_wrapper_tells_gui_about_abort() {
  upgradable a
  echo $$ >"$LOCK_FILE"
  run_wrapper
  expect_rc 1
  expect_gui_error "update aborted, see $LOG_FILE"
  # Without LOG_FILE the default log file is named.
  d=$(stub_wrapper_dir 1)
  env -u LOG_FILE PATH="$RUN_PATH" $SHELL_CMD "$d/system-update" </dev/null >"$T/out" 2>"$T/err"
  expect_gui_error "update aborted, see /tmp/opkg-upgrade.log"
}

test_wrapper_tells_gui_about_partial_failure() {
  upgradable a b
  fail_upgrade b
  run_wrapper
  expect_rc 2
  expect_gui_error "some packages failed, see $LOG_FILE"
  d=$(stub_wrapper_dir 2)
  env -u LOG_FILE PATH="$RUN_PATH" $SHELL_CMD "$d/system-update" </dev/null >"$T/out" 2>"$T/err"
  expect_gui_error "some packages failed, see /tmp/opkg-upgrade.log"
}

test_wrapper_tells_gui_about_failed_list() {
  upgradable a
  : >"$T/opkg/fail-list-upgradable"
  run_wrapper
  expect_rc 1
  expect_gui_error "update aborted, see $LOG_FILE"
  expect_contains "status line" "Error" "$(tail -n 1 "$T/out")"
  expect_eq "upgrade calls" "" "$(calls_for upgrade)"
}

test_wrapper_names_the_given_log_file() {
  upgradable a b
  fail_upgrade b
  run_wrapper --log-file "$T/chosen.log"
  expect_rc 2
  expect_gui_error "some packages failed, see $T/chosen.log"
  expect_contains "status line" "(see $T/chosen.log)" "$(tail -n 1 "$T/out")"
  [ -s "$T/chosen.log" ] || fail "the upgrader did not write the chosen log file"
  # A value of another option is not taken for the log file.
  d=$(stub_wrapper_dir 1)
  PATH="$RUN_PATH" $SHELL_CMD "$d/system-update" --priority --log-file --log-file "$T/x.log" \
    </dev/null >"$T/out" 2>"$T/err"
  expect_gui_error "update aborted, see $T/x.log"
}

test_wrapper_gui_lines_start_on_their_own_line() {
  d=$(stub_wrapper_dir 1)
  printf '#!/bin/sh\nprintf "half a line"\nexit 1\n' >"$d/opkg-upgrade.sh"
  PATH="$RUN_PATH" $SHELL_CMD "$d/system-update" </dev/null >"$T/out" 2>"$T/err"
  RC=$?
  expect_rc 1
  expect_eq "first two lines" "half a line|Collected errors:|" "$(sed -n '1,2p' "$T/out" | tr '\n' '|')"
  expect_gui_error "update aborted, see $LOG_FILE"
  # A last line with a newline gets no blank line after it.
  d=$(stub_wrapper_dir 2)
  PATH="$RUN_PATH" $SHELL_CMD "$d/system-update" </dev/null >"$T/out" 2>"$T/err"
  RC=$?
  expect_rc 2
  expect_eq "first two lines" "stub upgrader output|Collected errors:|" "$(sed -n '1,2p' "$T/out" | tr '\n' '|')"
}

test_wrapper_keeps_the_terminal_for_the_upgrader() {
  command -v script >/dev/null 2>&1 || return 0
  d=$(stub_wrapper_dir 0)
  printf '#!/bin/sh\n[ -t 0 ] && echo "stdin is a terminal"\nexit 0\n' >"$d/opkg-upgrade.sh"
  printf '\n' | PATH="$RUN_PATH" $TIMEOUT script -qec "$SHELL_CMD $d/system-update" /dev/null >"$T/out" 2>"$T/err"
  grep -q 'stdin is a terminal' "$T/out" || fail "the upgrader lost the terminal: $(cat "$T/out")"
}

test_wrapper_ok_adds_no_error_lines() {
  upgradable a b
  run_wrapper
  expect_rc 0
  grep -q 'Collected errors:' "$T/out" && fail "error lines on a successful run: $(cat "$T/out")"
  grep -q 'system-update:' "$T/out" && fail "wrapper text besides the status line on a successful run"
}

test_wrapper_error_lines_come_before_status_line() {
  upgradable a b
  fail_upgrade b
  run_wrapper
  expect_rc 2
  expect_contains "status line last" "Warn" "$(tail -n 1 "$T/out")"
  expect_eq "line before status" " * system-update: some packages failed, see $LOG_FILE" "$(tail -n 2 "$T/out" | head -n 1)"
  expect_eq "two lines before status" "Collected errors:" "$(tail -n 3 "$T/out" | head -n 1)"
  # The upgrader's own output stays in front of both lines.
  d=$(stub_wrapper_dir 1)
  PATH="$RUN_PATH" $SHELL_CMD "$d/system-update" </dev/null >"$T/out" 2>"$T/err"
  expect_eq "output order" "stub upgrader output|Collected errors:| * system-update: update aborted, see $LOG_FILE|" \
    "$(sed -n '1,3p' "$T/out" | tr '\n' '|')"
  expect_contains "status line last" "Error" "$(tail -n 1 "$T/out")"
}

test_autoremove_takes_the_whole_chain() {
  # lib1 needs virt, which lib2 provides; lib2 needs lib3
  pkg lib3 "ok installed" "Auto-Installed: yes"
  pkg lib2 "ok installed" "Provides: virt (= 1.0)" "Depends: lib3 (>= 1.0)" "Auto-Installed: yes"
  pkg lib1 "ok installed" "Depends: virt" "Auto-Installed: yes"
  pkg base "user installed"
  run_autoremove
  expect_rc 0
  expect_eq "removals in order" "lib1 lib2 lib3" "$(calls_for remove)"
  expect_eq "output" "opkg-autoremove: removed lib1|opkg-autoremove: removed lib2|opkg-autoremove: removed lib3|" \
    "$(tr '\n' '|' <"$T/out")"
  expect_eq "left" "base" "$(left)"
}

test_autoremove_keeps_what_others_need() {
  pkg shared "ok installed" "Auto-Installed: yes"
  pkg rec "ok installed" "Auto-Installed: yes"
  pkg alt1 "ok installed" "Auto-Installed: yes"
  pkg alt2 "ok installed" "Auto-Installed: yes"
  pkg pre "ok installed" "Auto-Installed: yes"
  pkg other "user installed" "Depends: shared, alt1 | alt2" "Recommends: rec" "Pre-Depends: pre"
  pkg orphan "ok installed" "Auto-Installed: yes"
  run_autoremove
  expect_rc 0
  expect_eq "removals" "orphan" "$(calls_for remove)"
  expect_eq "left" "shared rec alt1 alt2 pre other" "$(left)"
}

test_autoremove_leaves_named_held_and_unfinished_packages() {
  pkg named "user installed"
  pkg unfinished "ok unpacked" "Auto-Installed: yes"
  pkg essential "ok installed" "Essential: yes" "Auto-Installed: yes"
  # opkg writes a held package as "install hold installed"
  pkg held "hold installed" "Auto-Installed: yes"
  run_autoremove
  expect_rc 0
  expect_eq "opkg remove calls" 0 "$(count_calls remove)"
  expect_eq "output" "" "$(cat "$T/out")"
}

test_autoremove_counts_dependents_still_present() {
  # an unpacked package still needs its dependency; a package that is
  # gone with only its configuration files left needs nothing
  pkg needed "ok installed" "Auto-Installed: yes"
  pkg freed "ok installed" "Auto-Installed: yes"
  pkg half "ok unpacked" "Depends: needed"
  printf 'Package: old\nDepends: freed\nStatus: deinstall ok config-files\n\n' >>"$T/status"
  run_autoremove
  expect_rc 0
  expect_eq "removals" "freed" "$(calls_for remove)"
}

test_autoremove_dry_run_changes_nothing() {
  pkg lib2 "ok installed" "Auto-Installed: yes"
  pkg lib1 "ok installed" "Depends: lib2" "Auto-Installed: yes"
  cp "$T/status" "$T/status.before"
  run_autoremove --dry-run
  expect_rc 0
  expect_eq "listed" "lib1|lib2|" "$(tr '\n' '|' <"$T/out")"
  expect_eq "opkg calls" 0 "$(count_calls remove)"
  cmp -s "$T/status" "$T/status.before" || fail "status file changed"
  run_autoremove -n
  expect_eq "short option" "lib1|lib2|" "$(tr '\n' '|' <"$T/out")"
}

test_autoremove_kept_package_keeps_its_needs() {
  # opkg keeps lib1, so lib2, which only lib1 needs, is not tried
  pkg lib2 "ok installed" "Auto-Installed: yes"
  pkg lib1 "ok installed" "Depends: lib2" "Auto-Installed: yes"
  pkg orphan "ok installed" "Auto-Installed: yes"
  fail_remove lib1
  run_autoremove
  expect_rc 0
  expect_eq "removals tried" "lib1 orphan" "$(calls_for remove)"
  expect_contains "kept line" "opkg-autoremove: kept lib1, opkg did not remove it" "$(cat "$T/out")"
  expect_contains "removed line" "opkg-autoremove: removed orphan" "$(cat "$T/out")"
  # in the window of the GUI's package manager this line reads as a
  # failed removal
  grep -q 'Collected errors' "$T/out" && fail "opkg error lines in the output"
  expect_eq "left" "lib2 lib1" "$(left)"
}

test_autoremove_nothing_to_do() {
  pkg base "user installed" "Depends: lib"
  pkg lib "ok installed" "Auto-Installed: yes"
  run_autoremove
  expect_rc 0
  expect_eq "output" "" "$(cat "$T/out")$(cat "$T/err")"
  expect_eq "opkg calls" 0 "$(count_calls remove)"
  : >"$T/status"
  run_autoremove
  expect_rc 0
  expect_eq "empty status file" "" "$(cat "$T/out")$(cat "$T/err")"
}

test_autoremove_reads_all_record_shapes() {
  # conffile lines (one of them looks like a field), fields in another
  # order, no blank line at the end
  pkg other "ok installed" "Auto-Installed: yes"
  printf 'Package: conf\nAuto-Installed: yes\nStatus: install ok installed\nConffiles:\n /etc/conf.cfg 0123\n Depends: other\n\n' >>"$T/status"
  printf 'Package: last\nStatus: install ok installed\nAuto-Installed: yes' >>"$T/status"
  run_autoremove --dry-run
  expect_rc 0
  expect_eq "listed" "other|conf|last|" "$(tr '\n' '|' <"$T/out")"
}

test_autoremove_unreadable_status_exits_1() {
  OPKG_STATUS_FILE=$T/missing PATH="$RUN_PATH" $SHELL_CMD "$AUTOREMOVE" </dev/null >"$T/out" 2>"$T/err"
  RC=$?
  expect_rc 1
  expect_contains "message" "cannot read $T/missing" "$(cat "$T/err")"
  expect_eq "opkg calls" 0 "$(count_calls remove)"
}

test_autoremove_usage_error_exits_1() {
  pkg orphan "ok installed" "Auto-Installed: yes"
  run_autoremove --bogus
  expect_rc 1
  expect_contains "usage" "Usage:" "$(cat "$T/err")"
  run_autoremove -n extra
  expect_rc 1
  expect_eq "opkg calls" 0 "$(count_calls remove)"
  run_autoremove --help
  expect_rc 0
  expect_contains "help" "Usage:" "$(cat "$T/out")"
}

test_autoremove_stops_while_opkg_is_locked() {
  pkg lib2 "ok installed" "Auto-Installed: yes"
  pkg lib1 "ok installed" "Auto-Installed: yes"
  : >"$T/opkg/locked"
  run_autoremove
  expect_rc 1
  expect_eq "opkg remove calls" 1 "$(count_calls remove)"
  expect_eq "output" "opkg-autoremove: stopped, another opkg run holds the lock" "$(cat "$T/out")"
}

test_autoremove_configuration_left_counts_as_removed() {
  pkg lib "ok installed" "Auto-Installed: yes"
  pkg app "ok installed" "Depends: lib" "Auto-Installed: yes"
  printf '%s\n' app >"$T/opkg/remove-leaves-config"
  run_autoremove
  expect_rc 0
  expect_eq "removals" "app lib" "$(calls_for remove)"
  expect_eq "output" "opkg-autoremove: removed app|opkg-autoremove: removed lib|" "$(tr '\n' '|' <"$T/out")"
}

test_autoremove_own_virtual_name_does_not_keep_a_package() {
  pkg self "ok installed" "Provides: virt" "Depends: virt" "Auto-Installed: yes"
  run_autoremove
  expect_rc 0
  expect_eq "removals" "self" "$(calls_for remove)"
}

###############################################################################
# Runner
###############################################################################

# Under busybox ash the upgrader also gets the BusyBox applets it uses on the
# box (awk, sed, grep, ...) instead of the host tools.
BB_DIR="$BASE_TMP/busybox-applets"
setup_busybox_applets() {
  bb=$(command -v busybox) || return 1
  mkdir -p "$BB_DIR"
  applets=$("$bb" --list 2>/dev/null)
  for a in awk sed grep wc cat head tail cut sort tee date basename dirname mkdir rm cp tar uname tr; do
    case "
$applets
" in
      *"
$a
"*) ln -s "$bb" "$BB_DIR/$a" ;;
    esac
  done
}

TESTS=${*:-$ALL_TESTS}
passed=0
failed=0

# A name without its test function would count as passed: the shell only
# complains on stderr and FAILED stays 0. A test function missing from
# ALL_TESTS would never run in a full run. Both count as failures.
known=
for t in $TESTS; do
  case $t in
    test_*) [ "$(command -v "$t")" = "$t" ] && { known="$known $t"; continue; } ;;
  esac
  failed=$((failed + 1))
  printf 'FAIL %-12s %s\n' '' "$t: no such test"
done
if [ $# -eq 0 ]; then
  defined=$(sed -n 's/^\(test_[A-Za-z0-9_]*\) *() *{.*/\1/p' "$TESTS_DIR/${0##*/}")
  for t in $defined; do
    case "$ALL_TESTS" in
      *"
$t
"*) ;;
      *)
        failed=$((failed + 1))
        printf 'FAIL %-12s %s\n' '' "$t: missing from ALL_TESTS"
        ;;
    esac
  done
fi
TESTS=$known

for label in sh dash busybox; do
  case "$label" in
    busybox)
      bb=$(command -v busybox 2>/dev/null) || continue
      "$bb" ash -c : 2>/dev/null || continue
      setup_busybox_applets
      SHELL_CMD="$bb ash"
      RUN_PATH="$FAKE_BIN:$BB_DIR:$PATH"
      name="busybox ash"
      ;;
    *)
      sh_bin=$(command -v "$label" 2>/dev/null) || continue
      SHELL_CMD=$sh_bin
      RUN_PATH="$FAKE_BIN:$PATH"
      name=$label
      ;;
  esac
  for t in $TESTS; do
    detail=$( (setup; $t; exit $FAILED) 2>&1 )
    rc=$?
    if [ "$rc" -eq 0 ]; then
      passed=$((passed + 1))
      printf 'ok   %-12s %s\n' "$name" "$t"
    else
      failed=$((failed + 1))
      printf 'FAIL %-12s %s\n' "$name" "$t"
      [ -n "$detail" ] && printf '%s\n' "$detail"
    fi
  done
done

printf '%s passed, %s failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
