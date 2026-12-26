#!/usr/bin/env bats
# Tests for scripts/check-vulnerabilities.sh: which package lists are judged. The scripts it calls
# are replaced by stubs, except the decision.

setup() {
  TEST_ROOT="$(mktemp -d)"
  export TEST_ROOT
  local s="${BATS_TEST_DIRNAME}/../scripts"
  S="${TEST_ROOT}/scripts"
  mkdir "${TEST_ROOT}/bin" "$S" "${TEST_ROOT}/config"
  echo "[]" > "${TEST_ROOT}/config/vulnerability-exceptions.json"
  cp "${s}/check-vulnerabilities.sh" "${s}/apply-vulnerability-exceptions.sh" "${s}/install-docker.sh" "${s}/decide-vulnerability-response.sh" "$S"
  echo 'echo "{\"debs\": [{\"name\": \"docker-ce\", \"version\": \"5:29.1.0-1\"}]}"' > "${S}/list-sbom-packages.sh"
  echo '[ -z "${FETCH_FAIL:-}" ] || exit 1; mkdir "$2"; echo "[]" > "$2/announcements.json"' > "${S}/fetch-vulnerability-data.sh"
  # The finding is fixed in docker-ce 30.
  echo 'if grep -q "5:30" "$1"; then echo "[]"; else cat "${TEST_ROOT}/findings"; fi' > "${S}/assess-vulnerabilities.sh"
  echo 'v=5:${2:-$NEWEST}.2.0-1; echo "{\"debs\": [{\"name\": \"docker-ce\", \"version\": \"$v\"}]}"' > "${S}/list-docker-candidate.sh"
  printf '#!/bin/sh\n[ -z "${GH_FAIL:-}" ] || exit 1\necho "[]"\n' > "${TEST_ROOT}/bin/gh"
  chmod +x "${TEST_ROOT}/bin/gh"
  export PATH="${TEST_ROOT}/bin:${PATH}" GH_REPO=owner/repo NEWEST=29
  finding docker docker-ce
}

teardown() {
  rm -rf "$TEST_ROOT"
}

finding() {
  jq -n --arg k "$1" --arg p "$2" '[{id: "CVE-2026-0001", usns: [], kind: $k, package: $p, installed: "1", fixed: null, priority: "high", cvss: 9.8, urgent: true, sources: []}]' > "${TEST_ROOT}/findings"
}

check() {
  run bash "${S}/check-vulnerabilities.sh" sbom "${TEST_ROOT}/work"
}

@test "a Docker finding: the newest packages are judged, and a new major version gives a draft" {
  NEWEST=30 check
  [ "$status" -eq 0 ]
  jq -e '.kind == "draft" and .targets[0].fixed == "5:30.2.0-1"' "${TEST_ROOT}/work/decision.json"
}

@test "a Docker finding without a newer major version is reported as having no fix" {
  check
  [ "$status" -eq 0 ]
  [ ! -e "${TEST_ROOT}/work/latest-packages.json" ]
  [[ "$output" == *"to report, no-fix: CVE-2026-0001"* ]]
}

@test "an Ubuntu finding does not need the Docker packages" {
  finding ubuntu openssl
  check
  [ "$status" -eq 0 ]
  [ ! -e "${TEST_ROOT}/work/current-packages.json" ]
}

@test "a source or the issues that cannot be read are an error" {
  FETCH_FAIL=1 check
  [ "$status" -ne 0 ]
  rm -rf "${TEST_ROOT}/work"
  GH_FAIL=1 check
  [ "$status" -ne 0 ]
  [ ! -s "${TEST_ROOT}/work/decision.json" ]
}

@test "an excluded vulnerability is only logged; a malformed list is an error" {
  echo '[{"id": "CVE-2026-0001", "package": "docker-ce", "version": "1", "confirmed": "2026-12-26", "reason": "not used"}]' > "${TEST_ROOT}/config/vulnerability-exceptions.json"
  NEWEST=30 check
  [ "$status" -eq 0 ]
  jq -e '.kind == "none" and .pending == []' "${TEST_ROOT}/work/decision.json"
  [ ! -e "${TEST_ROOT}/work/current-packages.json" ]
  [[ "$output" == *"excluded, confirmed on 2026-12-26: CVE-2026-0001 (docker-ce 1): not used"* ]]
  rm -rf "${TEST_ROOT}/work"
  echo '[{"id": "CVE-2026-0001"}]' > "${TEST_ROOT}/config/vulnerability-exceptions.json"
  check
  [ "$status" -ne 0 ]
}
