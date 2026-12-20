#!/usr/bin/env bats
# Tests for scripts/configure-state.sh. The owner change needs root or UID 1000, so that test is
# skipped otherwise; the fstab and profile.d helpers are tested offline. A real run is checked by
# scripts/verify-rootfs.sh.

STATE_SH="${BATS_TEST_DIRNAME}/../scripts/configure-state.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  ROOTFS="${TEST_ROOT}/rootfs"
  mkdir -p "${ROOTFS}/etc"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

@test "write_state_dir creates /devcontainer-state with owner 1000:1000 and mode 0700" {
  # chown to 1000:1000 needs root or UID 1000 (CI runs as another UID), so skip otherwise.
  if [ "$(id -u)" -ne 0 ] && [ "$(id -u)" -ne 1000 ]; then
    skip "needs root or UID 1000 to chown"
  fi
  run bash -c "source '${STATE_SH}'; write_state_dir '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ -d "${ROOTFS}/devcontainer-state" ]
  [ "$(stat -c %a "${ROOTFS}/devcontainer-state")" = "700" ]
  [ "$(stat -c %u:%g "${ROOTFS}/devcontainer-state")" = "1000:1000" ]
}

@test "write_workspaces_dir creates /workspaces with owner 1000:1000 and mode 0755" {
  # chown to 1000:1000 needs root or UID 1000 (CI runs as another UID), so skip otherwise.
  if [ "$(id -u)" -ne 0 ] && [ "$(id -u)" -ne 1000 ]; then
    skip "needs root or UID 1000 to chown"
  fi
  run bash -c "umask 077; source '${STATE_SH}'; write_workspaces_dir '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ -d "${ROOTFS}/workspaces" ]
  [ "$(stat -c %a "${ROOTFS}/workspaces")" = "755" ]
  [ "$(stat -c %u:%g "${ROOTFS}/workspaces")" = "1000:1000" ]
}

@test "add_fstab_entry appends a nofail,noauto bind line from the workspace VHDX" {
  printf 'LABEL=workspaces /workspaces ext4 defaults,nofail 0 2\n' > "${ROOTFS}/etc/fstab"

  run bash -c "source '${STATE_SH}'; add_fstab_entry '${ROOTFS}'"
  [ "$status" -eq 0 ]
  grep -qxF '/workspaces/.devcontainer-state /devcontainer-state none bind,nofail,noauto 0 0' "${ROOTFS}/etc/fstab"
  grep -qxF 'LABEL=workspaces /workspaces ext4 defaults,nofail 0 2' "${ROOTFS}/etc/fstab"
}

@test "add_fstab_entry is idempotent" {
  run bash -c "source '${STATE_SH}'; add_fstab_entry '${ROOTFS}'; add_fstab_entry '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ "$(grep -c '/devcontainer-state' "${ROOTFS}/etc/fstab")" -eq 1 ]
}

@test "add_fstab_entry refuses a different entry for /devcontainer-state" {
  printf '/dev/sdb1 /devcontainer-state ext4 defaults 0 2\n' > "${ROOTFS}/etc/fstab"

  run bash -c "source '${STATE_SH}'; add_fstab_entry '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"already has a different entry"* ]]
}

@test "add_fstab_entry ignores a commented-out line for /devcontainer-state" {
  printf '# /workspaces/.devcontainer-state /devcontainer-state none bind,nofail,noauto 0 0\n' > "${ROOTFS}/etc/fstab"

  run bash -c "source '${STATE_SH}'; add_fstab_entry '${ROOTFS}'"
  [ "$status" -eq 0 ]
  grep -qxF '/workspaces/.devcontainer-state /devcontainer-state none bind,nofail,noauto 0 0' "${ROOTFS}/etc/fstab"
}

@test "write_profile_env exports the state source and type for login shells" {
  run bash -c "source '${STATE_SH}'; write_profile_env '${ROOTFS}'"
  [ "$status" -eq 0 ]
  local f="${ROOTFS}/etc/profile.d/devcontainer-state.sh"
  grep -qx 'export DEVCONTAINER_STATE_SOURCE=/devcontainer-state' "$f"
  grep -qx 'export DEVCONTAINER_STATE_TYPE=bind' "$f"
  [ "$(stat -c %a "$f")" = "644" ]
}

@test "the script refuses to run without root" {
  [ "$(id -u)" -ne 0 ] || skip "run as a non-root user"
  run bash "$STATE_SH" "$ROOTFS"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must run as root"* ]]
}
