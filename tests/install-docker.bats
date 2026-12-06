#!/usr/bin/env bats
# Tests for scripts/install-docker.sh. Repository access and chroot installs need the network
# and root, so they are covered by a real run; here the key check and unit enabling are tested.

INSTALL_SH="${BATS_TEST_DIRNAME}/../scripts/install-docker.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  ROOTFS="${TEST_ROOT}/rootfs"
  mkdir -p "${ROOTFS}/usr/lib/systemd/system"
  printf '[Unit]\nDescription=Docker\n[Install]\nWantedBy=multi-user.target\n' \
    > "${ROOTFS}/usr/lib/systemd/system/docker.service"
  printf '[Unit]\nDescription=Docker socket\n[Install]\nWantedBy=sockets.target\n' \
    > "${ROOTFS}/usr/lib/systemd/system/docker.socket"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

@test "enable_units creates the WantedBy links once and leaves existing links alone" {
  run bash -c "source '${INSTALL_SH}'; enable_units '${ROOTFS}'; enable_units '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ "$(readlink "${ROOTFS}/etc/systemd/system/multi-user.target.wants/docker.service")" = "/usr/lib/systemd/system/docker.service" ]
  [ "$(readlink "${ROOTFS}/etc/systemd/system/sockets.target.wants/docker.socket")" = "/usr/lib/systemd/system/docker.socket" ]
}

@test "enable_units fails when a docker unit file is missing" {
  rm -f "${ROOTFS}/usr/lib/systemd/system/docker.socket"

  run bash -c "source '${INSTALL_SH}'; enable_units '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"unit file missing: docker.socket"* ]]
}

@test "verify_key rejects a file that is not the pinned Docker key" {
  printf 'not a key\n' > "${TEST_ROOT}/fake.asc"

  run bash -c "source '${INSTALL_SH}'; verify_key '${TEST_ROOT}/fake.asc'"
  [ "$status" -ne 0 ]
}

@test "the script refuses to run without root" {
  [ "$(id -u)" -ne 0 ] || skip "run as a non-root user"
  run bash "$INSTALL_SH" "$ROOTFS"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must run as root"* ]]
}
