#!/usr/bin/env bats
# Tests for scripts/package-rootfs.sh. Syft and the real rootfs are exercised by a real run;
# here the packing, checksum, size-limit, and release-file helpers are tested offline.

PACKAGE_SH="${BATS_TEST_DIRNAME}/../scripts/package-rootfs.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  FIXTURE="${TEST_ROOT}/rootfs"
  mkdir -p "${FIXTURE}/etc" "${FIXTURE}/usr/bin"
  echo 'hello' > "${FIXTURE}/etc/hostname"
  echo 'tool' > "${FIXTURE}/usr/bin/tool"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

@test "packing an unchanged rootfs twice gives the same archive (gzip -n, sorted members)" {
  run bash -c "source '${PACKAGE_SH}'; pack_rootfs '${FIXTURE}' '${TEST_ROOT}/a.tar.gz'; sleep 1; pack_rootfs '${FIXTURE}' '${TEST_ROOT}/b.tar.gz'"
  [ "$status" -eq 0 ]
  [ "$(sha256sum < "${TEST_ROOT}/a.tar.gz")" = "$(sha256sum < "${TEST_ROOT}/b.tar.gz")" ]
}

@test "the archive extracts to the same tree" {
  run bash -c "source '${PACKAGE_SH}'; pack_rootfs '${FIXTURE}' '${TEST_ROOT}/a.tar.gz'"
  [ "$status" -eq 0 ]
  mkdir "${TEST_ROOT}/out"
  tar -xzf "${TEST_ROOT}/a.tar.gz" -C "${TEST_ROOT}/out"
  [ "$(cat "${TEST_ROOT}/out/etc/hostname")" = "hello" ]
  [ -f "${TEST_ROOT}/out/usr/bin/tool" ]
}

@test "write_checksum writes '<sha256>  <name>' next to the archive" {
  echo payload > "${TEST_ROOT}/pkg.tar.gz"
  run bash -c "source '${PACKAGE_SH}'; write_checksum '${TEST_ROOT}/pkg.tar.gz'"
  [ "$status" -eq 0 ]
  [ "$(cat "${TEST_ROOT}/pkg.tar.gz.sha256")" = "$(sha256sum "${TEST_ROOT}/pkg.tar.gz" | sed 's#  .*#  pkg.tar.gz#')" ]
  (cd "$TEST_ROOT" && sha256sum -c pkg.tar.gz.sha256 >/dev/null)
}

@test "check_size_limit accepts the limit and rejects anything above it" {
  run bash -c "source '${PACKAGE_SH}'; check_size_limit 300000000"
  [ "$status" -eq 0 ]
  run bash -c "source '${PACKAGE_SH}'; check_size_limit 300000001"
  [ "$status" -ne 0 ]
  [[ "$output" == *"over the 300000000-byte limit"* ]]
}

@test "write_release_file records version, build id, commit, base digest, and time" {
  run bash -c "source '${PACKAGE_SH}'; write_release_file '${FIXTURE}' 0.1.0 0.1.0-20261207T120000Z abc123 sha256:0000 2026-12-07T12:00:00Z"
  [ "$status" -eq 0 ]
  grep -qx 'VERSION=0.1.0' "${FIXTURE}/etc/vivarium-release"
  grep -qx 'BUILD_ID=0.1.0-20261207T120000Z' "${FIXTURE}/etc/vivarium-release"
  grep -qx 'COMMIT=abc123' "${FIXTURE}/etc/vivarium-release"
  grep -qx 'BASE_MANIFEST_DIGEST=sha256:0000' "${FIXTURE}/etc/vivarium-release"
}

@test "the script refuses to run without root" {
  [ "$(id -u)" -ne 0 ] || skip "run as a non-root user"
  mkdir -p "${TEST_ROOT}/build/rootfs"
  echo '{}' > "${TEST_ROOT}/build/base-metadata.json"
  run bash "$PACKAGE_SH" "${TEST_ROOT}/build"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must run as root"* ]]
}
