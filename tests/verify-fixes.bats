#!/usr/bin/env bats
# Tests for scripts/verify-fixes.sh. The scripts it calls are replaced by stubs.

setup() {
  TEST_ROOT="$(mktemp -d)"
  export TEST_ROOT
  cp "${BATS_TEST_DIRNAME}/../scripts/verify-fixes.sh" "$TEST_ROOT"
  echo 'echo "{}"' > "${TEST_ROOT}/list-sbom-packages.sh"
  echo '[ -z "${FETCH_FAIL:-}" ]' > "${TEST_ROOT}/fetch-vulnerability-data.sh"
  echo 'cat "${TEST_ROOT}/findings"' > "${TEST_ROOT}/assess-vulnerabilities.sh"
  echo '{"targets": [{"id": "CVE-2026-0001", "package": "openssl"}, {"id": "CVE-2026-0002", "package": "docker-ce"}]}' > "${TEST_ROOT}/decision"
  export GITHUB_OUTPUT="${TEST_ROOT}/output"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

verify() {
  run bash "${TEST_ROOT}/verify-fixes.sh" "${TEST_ROOT}/decision" sbom "${TEST_ROOT}/work"
}

@test "every target is gone: success, also when other vulnerabilities remain" {
  echo '[{"id": "CVE-2026-0002", "package": "containerd.io"}, {"id": "CVE-2026-0003", "package": "openssl"}]' > "${TEST_ROOT}/findings"
  verify
  [ "$status" -eq 0 ]
  [[ "$output" == *"fixed in the build: CVE-2026-0001 (openssl)"* ]]
}

@test "a target that is still there fails, and is named for the notification" {
  echo '[{"id": "CVE-2026-0001", "package": "openssl"}]' > "${TEST_ROOT}/findings"
  verify
  [ "$status" -ne 0 ]
  grep -q '^problem=.*CVE-2026-0001 (openssl)$' "$GITHUB_OUTPUT"
}

@test "a source that fails, or a decision without targets, is an error" {
  echo '[]' > "${TEST_ROOT}/findings"
  FETCH_FAIL=1 verify
  [ "$status" -ne 0 ]
  echo '{"targets": []}' > "${TEST_ROOT}/decision"
  verify
  [ "$status" -ne 0 ]
}
