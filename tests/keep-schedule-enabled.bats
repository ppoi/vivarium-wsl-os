#!/usr/bin/env bats
# Tests for scripts/keep-schedule-enabled.sh. gh is replaced by a stub.

KEEP_SH="${BATS_TEST_DIRNAME}/../scripts/keep-schedule-enabled.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  mkdir "${TEST_ROOT}/bin"
  export LOG="${TEST_ROOT}/log" GH_REPO=owner/repo PATH="${TEST_ROOT}/bin:${PATH}"
  cat > "${TEST_ROOT}/bin/gh" <<'STUB'
#!/bin/sh
case "$*" in
  *"--method PUT"*) echo "$*" >> "$LOG" ;;
  *) [ -n "$STATE" ] && echo "$STATE" ;;
esac
STUB
  chmod +x "${TEST_ROOT}/bin/gh"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

@test "active workflows and those disabled for inactivity are enabled" {
  for state in active disabled_inactivity; do
    rm -f "$LOG"
    STATE="$state" run bash "$KEEP_SH" a.yml b.yml
    [ "$status" -eq 0 ]
    [ "$(wc -l < "$LOG")" -eq 2 ]
    grep -q 'workflows/a.yml/enable' "$LOG"
  done
}

@test "a workflow that a person disabled stays disabled and is an error" {
  STATE=disabled_manually run bash "$KEEP_SH" a.yml
  [ "$status" -ne 0 ]
  [ ! -e "$LOG" ]
}

@test "an unreadable state is an error" {
  STATE='' run bash "$KEEP_SH" a.yml
  [ "$status" -ne 0 ]
}
