#!/usr/bin/env bash
# Configure the workspace VHDX mount and the DevContainer state directory in a configured
# Ubuntu 26.04 rootfs (FR-06, FR-14, #51):
#   - /workspaces, the mount point (owner vivarium, UID/GID 1000, mode 0755)
#   - the /etc/fstab line LABEL=vivarium-volume /workspaces ext4 defaults,nofail 0 2
#   - /etc/profile.d/devcontainer-state.sh, which exports DEVCONTAINER_STATE_SOURCE
#     (/workspaces/.devcontainer-state) and DEVCONTAINER_STATE_TYPE (bind) for devcontainer.json
#
# Usage: configure-state.sh <rootfs directory>
#
# WSL processes /etc/fstab when the distribution starts, so a VHDX attached before the start
# (wsl --mount <VHDX> --vhd --bare) is mounted on /workspaces, before systemd, and is seen by the
# login shell and by Docker alike. systemd cannot mount it later: the rootfs has no udev, so
# systemd never sees the disk. The DevContainer mounts /workspaces/.devcontainer-state directly;
# there is no bind mount on the host (it was removed in #51: WSL ignores x-systemd.* options, so a
# bind mount could not be kept off the rootfs when the VHDX is absent).
#
# Must run as root, after configure-user.sh (the vivarium account must exist; it also refuses
# UID 1000 files outside /home/vivarium, so /workspaces is made here). Runs no chroot commands and
# mounts nothing. The state directory itself lives on the workspace VHDX and is created by hand
# once (see docs/user-guide.md).

set -Eeuo pipefail

USER_NAME="vivarium"
ID_NUM=1000
WORKSPACES_MOUNT="/workspaces"
WORKSPACES_FSTAB_LINE="LABEL=vivarium-volume /workspaces ext4 defaults,nofail 0 2"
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

# add_fstab_entry <rootfs>: the /workspaces line (label, nofail). nofail keeps a start without the
# VHDX from failing. An existing line for /workspaces is kept if it is identical, and refused
# otherwise.
add_fstab_entry() {
  local fstab="${1}/etc/fstab"
  [[ -f "$fstab" ]] || : > "$fstab"
  if awk -v mp="$WORKSPACES_MOUNT" '!/^[[:space:]]*#/ && $2 == mp { found = 1 } END { exit !found }' "$fstab"; then
    grep -qxF "$WORKSPACES_FSTAB_LINE" "$fstab" || die "${fstab} already has a different entry for ${WORKSPACES_MOUNT}"
    return 0
  fi
  printf '%s\n' "$WORKSPACES_FSTAB_LINE" >> "$fstab"
}

# write_profile_env <rootfs>: login-shell variables read by devcontainer.json (${localEnv:...}).
write_profile_env() {
  local dir="${1}/etc/profile.d"
  mkdir -p "$dir"
  printf '%s\n' \
    "export DEVCONTAINER_STATE_SOURCE=${STATE_SOURCE}" \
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
  add_fstab_entry "$root"
  write_profile_env "$root"

  log "/workspaces and the state directory variables configured in ${root}"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
