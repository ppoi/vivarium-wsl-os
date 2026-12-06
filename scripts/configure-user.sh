#!/usr/bin/env bash
# Create the default user `vivarium` (UID/GID 1000) in a configured Ubuntu 26.04 rootfs
# (see scripts/configure-rootfs.sh): an existing account holding UID 1000 (and its home
# directory) is removed and replaced; the user joins only the docker group; sudo is granted
# without a password through /etc/sudoers.d; the password is locked; and /etc/wsl.conf
# makes vivarium the default user.
#
# Usage: configure-user.sh <rootfs directory>
#
# Must run as root. Runs chroot commands only; no pseudo filesystems are mounted.

set -Eeuo pipefail

USER_NAME="vivarium"
ID_NUM=1000
DOCKER_GROUP="docker"

log() {
  printf '[configure-user] %s\n' "$*"
}

die() {
  printf '[configure-user] error: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

# name_for_id <rootfs> <file: passwd|group> <id>: print the first name whose ID (field 3) matches.
name_for_id() {
  local root="$1" file="$2" id="$3"
  awk -F: -v id="$id" '$3 == id { print $1; exit }' "${root}/etc/${file}"
}

# write_sudoers <rootfs>: passwordless sudo for vivarium, validated with visudo.
write_sudoers() {
  local root="$1" file="${1}/etc/sudoers.d/${USER_NAME}"
  printf '%s ALL=(ALL) NOPASSWD:ALL\n' "$USER_NAME" > "$file"
  chmod 0440 "$file"
}

# set_wsl_default_user <rootfs>: add [user] default=vivarium once; refuse a conflicting section.
set_wsl_default_user() {
  local conf="${1}/etc/wsl.conf"
  if grep -qx '\[user\]' "$conf" 2>/dev/null; then
    grep -qx "default=${USER_NAME}" "$conf" || die "${conf} already has a [user] section for another default"
    return 0
  fi
  printf '\n[user]\ndefault=%s\n' "$USER_NAME" >> "$conf"
}

main() {
  [[ $# -eq 1 ]] || die "usage: configure-user.sh <rootfs directory>"
  local root="${1%/}"
  [[ -d "$root" ]] || die "not a directory: ${root}"
  [[ "$(id -u)" -eq 0 ]] || die "must run as root"
  for cmd in chroot awk grep chmod printf find; do
    require_cmd "$cmd"
  done
  grep -qx 'VERSION_CODENAME=resolute' "${root}/etc/os-release" || die "rootfs is not Ubuntu 26.04 (resolute)"

  # Replace whatever account currently holds UID 1000 (with its home directory).
  local holder
  holder="$(name_for_id "$root" passwd "$ID_NUM")"
  if [[ -n "$holder" && "$holder" != "$USER_NAME" ]]; then
    log "replacing existing account ${holder} (UID ${ID_NUM}) and its home directory"
    chroot "$root" userdel -r "$holder"
  fi

  # Remove the group that held GID 1000 if no account still uses it as its primary group.
  local gholder
  gholder="$(name_for_id "$root" group "$ID_NUM")"
  if [[ -n "$gholder" && "$gholder" != "$USER_NAME" ]]; then
    chroot "$root" groupdel "$gholder"
    log "removed group ${gholder} (GID ${ID_NUM})"
  fi

  if [[ -z "$(name_for_id "$root" group "$ID_NUM")" ]]; then
    chroot "$root" groupadd --gid "$ID_NUM" "$USER_NAME"
  fi
  [[ "$(name_for_id "$root" group "$ID_NUM")" == "$USER_NAME" ]] || die "GID ${ID_NUM} is not the vivarium group"

  if ! grep -q "^${DOCKER_GROUP}:" "${root}/etc/group"; then
    chroot "$root" groupadd --system "$DOCKER_GROUP"
  fi

  if ! grep -q "^${USER_NAME}:" "${root}/etc/passwd"; then
    chroot "$root" useradd --uid "$ID_NUM" --gid "$ID_NUM" --create-home \
      --shell /bin/bash --groups "$DOCKER_GROUP" "$USER_NAME"
    log "created user ${USER_NAME} (UID/GID ${ID_NUM})"
  fi
  chroot "$root" usermod -L "$USER_NAME"

  write_sudoers "$root"
  chroot "$root" visudo -c -f "/etc/sudoers.d/${USER_NAME}" >/dev/null || die "sudoers file failed validation"

  set_wsl_default_user "$root"

  # Verify: the only files with UID/GID 1000 are inside the new home directory.
  local strays
  strays="$(find "$root" -xdev \( -uid "$ID_NUM" -o -gid "$ID_NUM" \) -not -path "${root}/home/${USER_NAME}" -not -path "${root}/home/${USER_NAME}/*" | wc -l)"
  [[ "$strays" -eq 0 ]] || die "${strays} file(s) outside /home/${USER_NAME} still use UID/GID ${ID_NUM}"

  log "user ${USER_NAME} configured in ${root}"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
