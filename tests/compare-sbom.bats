#!/usr/bin/env bats
# Tests for scripts/compare-sbom.sh.

COMPARE_SH="${BATS_TEST_DIRNAME}/../scripts/compare-sbom.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

# sbom <file> <name=version>...: an SPDX document with these Debian packages and one Go module.
sbom() {
  local file="$1" p
  shift
  for p in "$@"; do
    jq -n --arg n "${p%%=*}" --arg v "${p#*=}" \
      '{name: $n, versionInfo: $v, externalRefs: [{referenceLocator: ("pkg:deb/ubuntu/" + $n + "@" + $v)}]}'
  done | jq -s '{packages: (. + [{name: "stdlib", versionInfo: input_filename, externalRefs: [{referenceLocator: "pkg:golang/stdlib"}]}, {name: "root"}])}' > "$file"
}

@test "changed, added, and removed packages are listed by name" {
  sbom "${TEST_ROOT}/old" tar=1.0 'docker-ce=5:29.10.2-1~u' gone=1 same=2
  sbom "${TEST_ROOT}/new" tar=1.1 'docker-ce=5:29.11.0-1~u' added=3 same=2
  run bash "$COMPARE_SH" "${TEST_ROOT}/old" "${TEST_ROOT}/new"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'added\t-\t3\ndocker-ce\t5:29.10.2-1~u\t5:29.11.0-1~u\ngone\t1\t-\ntar\t1.0\t1.1')" ]
}

@test "the same packages print nothing" {
  sbom "${TEST_ROOT}/old" tar=1.0
  sbom "${TEST_ROOT}/new" tar=1.0
  run bash "$COMPARE_SH" "${TEST_ROOT}/old" "${TEST_ROOT}/new"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a missing, broken, or empty SBOM is an error, not 'no update'" {
  sbom "${TEST_ROOT}/good" tar=1.0
  echo '{"packages": []}' > "${TEST_ROOT}/empty"
  echo 'not json' > "${TEST_ROOT}/broken"
  for bad in empty broken missing; do
    run bash "$COMPARE_SH" "${TEST_ROOT}/good" "${TEST_ROOT}/${bad}"
    [ "$status" -ne 0 ]
    run bash "$COMPARE_SH" "${TEST_ROOT}/${bad}" "${TEST_ROOT}/good"
    [ "$status" -ne 0 ]
  done
}
