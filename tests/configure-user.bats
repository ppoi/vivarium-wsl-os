#!/usr/bin/env bats
# Tests for scripts/configure-user.sh. Account changes run in chroot and need root, so they
# are covered by a real run; here the file-level helpers and argument checks are tested.

USER_SH="${BATS_TEST_DIRNAME}/../scripts/configure-user.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  ROOTFS="${TEST_ROOT}/rootfs"
  mkdir -p "${ROOTFS}/etc/sudoers.d"
  printf '[boot]\nsystemd=true\n' > "${ROOTFS}/etc/wsl.conf"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

@test "write_sudoers grants vivarium passwordless sudo with mode 0440" {
  run bash -c "source '${USER_SH}'; write_sudoers '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ "$(cat "${ROOTFS}/etc/sudoers.d/vivarium")" = "vivarium ALL=(ALL) NOPASSWD:ALL" ]
  [ "$(stat -c %a "${ROOTFS}/etc/sudoers.d/vivarium")" = "440" ]
}

@test "set_wsl_default_user appends [user] once" {
  run bash -c "source '${USER_SH}'; set_wsl_default_user '${ROOTFS}'; set_wsl_default_user '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^\[user\]$' "${ROOTFS}/etc/wsl.conf")" -eq 1 ]
  grep -qx 'default=vivarium' "${ROOTFS}/etc/wsl.conf"
  grep -qx 'systemd=true' "${ROOTFS}/etc/wsl.conf"
}

@test "set_wsl_default_user refuses a [user] section for another default" {
  printf '[user]\ndefault=someone\n' >> "${ROOTFS}/etc/wsl.conf"

  run bash -c "source '${USER_SH}'; set_wsl_default_user '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"already has a [user] section"* ]]
}

@test "the script refuses to run without root" {
  [ "$(id -u)" -ne 0 ] || skip "run as a non-root user"
  run bash "$USER_SH" "$ROOTFS"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must run as root"* ]]
}
