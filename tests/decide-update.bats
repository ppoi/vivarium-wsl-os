#!/usr/bin/env bats
# Tests for scripts/decide-update.sh.

DECIDE_SH="${BATS_TEST_DIRNAME}/../scripts/decide-update.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

decide() {
  printf '%b' "$1" > "${TEST_ROOT}/changes"
  run bash "$DECIDE_SH" "${TEST_ROOT}/changes"
}

@test "no change: none" {
  decide ''
  [ "$status" -eq 0 ]
  [ "$output" = none ]
}

@test "docker-ce unchanged, or changed within its major version: release" {
  decide 'libc6\t2.43-1\t2.43-2\n'
  [ "$output" = release ]
  decide 'docker-ce\t5:29.10.2-1~ubuntu.26.04~resolute\t5:29.11.0-1~ubuntu.26.04~resolute\n'
  [ "$status" -eq 0 ]
  [ "$output" = release ]
}

@test "another docker-ce major version: draft, wherever the line is" {
  decide 'containerd.io\t2.4.3-1\t2.4.4-1\ndocker-ce\t5:29.10.2-1~u\t5:30.0.0-1~u\ntar\t1\t2\n'
  [ "$status" -eq 0 ]
  [ "$output" = draft ]
}

@test "the epoch alone is not a major version" {
  decide 'docker-ce\t5:29.10.2-1~u\t6:29.10.3-1~u\n'
  [ "$output" = release ]
}

@test "the major versions of the other Docker packages do not matter" {
  decide 'containerd.io\t2.4.3-1\t3.0.0-1\ndocker-buildx-plugin\t0.39.1-1\t1.0.0-1\ndocker-ce-cli\t5:29.1-1\t5:30.0-1\ndocker-compose-plugin\t5.8.1-1\t6.0.0-1\n'
  [ "$status" -eq 0 ]
  [ "$output" = release ]
}

@test "an added or removed package is an update, but a missing docker-ce is an error" {
  decide 'newpkg\t-\t1.0\n'
  [ "$output" = release ]
  decide 'docker-ce\t5:29.10.2-1~u\t-\n'
  [ "$status" -ne 0 ]
}

@test "a malformed or missing file is an error, not 'none'" {
  decide 'libc6 2.43-1 2.43-2\n'
  [ "$status" -ne 0 ]
  run bash "$DECIDE_SH" "${TEST_ROOT}/missing"
  [ "$status" -ne 0 ]
}
