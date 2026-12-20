#!/usr/bin/env bash
# Create the vivarium-owned mount points in a configured Ubuntu 26.04 rootfs: /workspaces for the
# workspace VHDX (owner vivarium, UID/GID 1000, mode 0755, FR-06) and the DevContainer state
# directory (FR-14): /devcontainer-state (owner vivarium, mode 0700), an /etc/fstab bind mount
# from /workspaces/.devcontainer-state (nofail, noauto), and /etc/profile.d/devcontainer-state.sh,
# which exports DEVCONTAINER_STATE_SOURCE and DEVCONTAINER_STATE_TYPE for devcontainer.json.
#
# Usage: configure-state.sh <rootfs directory>
#
# Must run as root, after configure-user.sh (the vivarium account must exist; it also refuses
# UID 1000 files outside /home/vivarium, so these directories are made here). Runs no chroot
# commands and mounts nothing. The /workspaces fstab line and the state directory's contents are
# not created here: they live on the workspace VHDX, which is mounted by hand (see
# docs/user-guide.md).

set -Eeuo pipefail

USER_NAME="vivarium"
ID_NUM=1000
WORKSPACES_MOUNT="/workspaces"
STATE_MOUNT="/devcontainer-state"
STATE_SOURCE="/workspaces/.devcontainer-state"
PROFILE_FILE="devcontainer-state.sh"

log() {
  printf '[configure-state] %s\n' "$*"
}

die() {
  printf '[configure-state] error: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

# write_workspaces_dir <rootfs>: the workspace VHDX mount point. While the VHDX is mounted, the
# owner and mode of the VHDX's root directory are seen instead (the user guide formats it with
# root_owner=1000:1000).
write_workspaces_dir() {
  local dir="${1}${WORKSPACES_MOUNT}"
  mkdir -p "$dir"
  chown "${ID_NUM}:${ID_NUM}" "$dir"
  chmod 0755 "$dir"
}

# write_state_dir <rootfs>: the mount point. Its owner and mode are seen by a non-vivarium
# user only when nothing is mounted on it.
write_state_dir() {
  local dir="${1}${STATE_MOUNT}"
  mkdir -p "$dir"
  chown "${ID_NUM}:${ID_NUM}" "$dir"
  chmod 0700 "$dir"
}

# add_fstab_entry <rootfs>: one bind line with nofail and noauto. Without noauto, systemd mounts
# the line at boot, before /workspaces is mounted, and creates the source directory on the
# rootfs (owner root, mode 0755). An existing line for the mount point is kept if it is
# identical, and refused otherwise.
add_fstab_entry() {
  local fstab="${1}/etc/fstab" line
  line="${STATE_SOURCE} ${STATE_MOUNT} none bind,nofail,noauto 0 0"
  [[ -f "$fstab" ]] || : > "$fstab"
  if awk -v mp="$STATE_MOUNT" '!/^[[:space:]]*#/ && $2 == mp { found = 1 } END { exit !found }' "$fstab"; then
    grep -qxF "$line" "$fstab" || die "${fstab} already has a different entry for ${STATE_MOUNT}"
    return 0
  fi
  printf '%s\n' "$line" >> "$fstab"
}

# write_profile_env <rootfs>: login-shell variables read by devcontainer.json (${localEnv:...}).
write_profile_env() {
  local dir="${1}/etc/profile.d"
  mkdir -p "$dir"
  printf '%s\n' \
    "export DEVCONTAINER_STATE_SOURCE=${STATE_MOUNT}" \
    "export DEVCONTAINER_STATE_TYPE=bind" \
    > "${dir}/${PROFILE_FILE}"
  chmod 0644 "${dir}/${PROFILE_FILE}"
}

main() {
  [[ $# -eq 1 ]] || die "usage: configure-state.sh <rootfs directory>"
  local root="${1%/}"
  [[ -d "$root" ]] || die "not a directory: ${root}"
  [[ "$(id -u)" -eq 0 ]] || die "must run as root"
  for cmd in mkdir chown chmod awk grep printf; do
    require_cmd "$cmd"
  done
  grep -qx 'VERSION_CODENAME=resolute' "${root}/etc/os-release" || die "rootfs is not Ubuntu 26.04 (resolute)"
  grep -q "^${USER_NAME}:x:${ID_NUM}:${ID_NUM}:" "${root}/etc/passwd" \
    || die "${USER_NAME} (UID/GID ${ID_NUM}) is missing (configure-user.sh must run first)"

  write_workspaces_dir "$root"
  write_state_dir "$root"
  add_fstab_entry "$root"
  write_profile_env "$root"

  log "/workspaces and the state directory configured in ${root}"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
