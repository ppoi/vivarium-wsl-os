#!/usr/bin/env bats
# Tests for scripts/scan-zero-wire.sh. curl is a stub that answers from files.

SCAN_SH="${BATS_TEST_DIRNAME}/../scripts/scan-zero-wire.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  export TEST_ROOT
  mkdir "${TEST_ROOT}/bin"
  cat > "${TEST_ROOT}/bin/curl" <<'STUB'
#!/usr/bin/env bash
url="${*: -1}"
[[ "$url" == *"format=json&severity="* ]] || exit 22
cat "${TEST_ROOT}/feed-${url##*=}" || exit 22
STUB
  chmod +x "${TEST_ROOT}/bin/curl"
  export PATH="${TEST_ROOT}/bin:${PATH}"
  feed critical 'CVE-2026-0001|Moby before 29.11: escape' 'CVE-2026-0002|Trunc in dockerfile-like tool'
  feed high 'CVE-2026-0003|runc: race' 'CVE-2026-0004|WordPress plugin'
}

teardown() {
  rm -rf "$TEST_ROOT"
}

# feed <severity> <id|title>...
feed() {
  local severity="$1" e
  shift
  for e in "$@"; do
    jq -n --arg id "${e%%|*}" --arg t "${e#*|}" --arg s "${severity^^}" '{title: $t, summary: "", _cve: {id: $id, severity: $s}}'
  done | jq -s '{items: .}' > "${TEST_ROOT}/feed-${severity}"
}

@test "entries of both severities are matched by whole words" {
  run bash "$SCAN_SH" fetch "${TEST_ROOT}/out"
  [ "$status" -eq 0 ]
  jq -e 'map([.id, .severity]) == [["CVE-2026-0001", "CRITICAL"], ["CVE-2026-0003", "HIGH"]]' "${TEST_ROOT}/out"
}

@test "a feed that fails, is empty, or has another format is an error" {
  for content in '' '{"items": []}' '<rss/>' '{"items": [{"title": "docker"}]}'; do
    printf '%s' "$content" > "${TEST_ROOT}/feed-high"
    run bash "$SCAN_SH" fetch "${TEST_ROOT}/out"
    [ "$status" -ne 0 ]
  done
  rm "${TEST_ROOT}/feed-high"
  run bash "$SCAN_SH" fetch "${TEST_ROOT}/out"
  [ "$status" -ne 0 ]
}

@test "the report tells whether the second stage confirmed an entry" {
  bash "$SCAN_SH" fetch "${TEST_ROOT}/out"
  echo '[{"id": "CVE-2026-0003", "package": "containerd.io"}]' > "${TEST_ROOT}/findings"
  run bash "$SCAN_SH" report "${TEST_ROOT}/out" "${TEST_ROOT}/findings"
  [ "$status" -eq 0 ]
  [[ "$output" == *"CVE-2026-0001 (CRITICAL): effect on the packages not confirmed"* ]]
  [[ "$output" == *"CVE-2026-0003 (HIGH): affects containerd.io"* ]]
}
