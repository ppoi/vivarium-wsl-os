#!/usr/bin/env bash
# Install Docker CE from Docker's official apt repository (suite: resolute, amd64) into a
# configured Ubuntu 26.04 rootfs (see scripts/configure-user.sh), and enable the docker
# units without starting them.
#
# Usage: install-docker.sh <rootfs directory>
#
# Must run as root. The repository key is downloaded over HTTPS and its fingerprint is checked
# against DOCKER_KEY_FPR before it is installed. /proc, /sys, /dev and /dev/pts are mounted
# inside the rootfs for the duration of the run and unmounted on exit; policy-rc.d and the
# host resolv.conf are removed on exit, and the rootfs's original resolv.conf is restored.

set -Eeuo pipefail

DOCKER_KEY_URL="https://download.docker.com/linux/ubuntu/gpg"
DOCKER_KEY_FPR="9DC858229FC7DD38854AE2D88D81803C0EBFCD88"
DOCKER_SUITE="resolute"
PACKAGES=(docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin)
DOCKER_UNITS=(docker.service docker.socket)

MOUNTED=()
ROOT=""
POLICY_CREATED=""
RESOLV_BACKUP=""
KEY_TMP=""

log() {
  printf '[install-docker] %s\n' "$*"
}

die() {
  printf '[install-docker] error: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

mount_chroot_fs() {
  local root="$1"
  mkdir -p "${root}/proc" "${root}/sys" "${root}/dev/pts"
  mount -t proc proc "${root}/proc"
  MOUNTED+=("${root}/proc")
  mount -t sysfs sysfs "${root}/sys"
  MOUNTED+=("${root}/sys")
  mount --bind /dev "${root}/dev"
  MOUNTED+=("${root}/dev")
  mount -t devpts devpts "${root}/dev/pts"
  MOUNTED+=("${root}/dev/pts")
}

unmount_chroot_fs() {
  local rc=0 i mp
  for (( i=${#MOUNTED[@]}-1; i>=0; i-- )); do
    mp="${MOUNTED[$i]}"
    if mountpoint -q "$mp"; then
      umount "$mp" || { log "failed to unmount ${mp}"; rc=1; }
    fi
  done
  MOUNTED=()
  return "$rc"
}

# verify_key <file>: the first (primary) fingerprint must equal the pinned value.
verify_key() {
  local fpr
  fpr="$(gpg --batch --with-colons --show-keys "$1" | awk -F: '/^fpr:/ { print $10; exit }')"
  [[ "$fpr" == "$DOCKER_KEY_FPR" ]] || die "Docker key fingerprint mismatch: got '${fpr}'"
}

# install_repository <rootfs> <key file>: keyring and deb822 source, signed-by the key.
install_repository() {
  local root="$1" key="$2"
  mkdir -p "${root}/etc/apt/keyrings" "${root}/etc/apt/sources.list.d"
  gpg --batch --yes --dearmor -o "${root}/etc/apt/keyrings/docker.gpg" "$key"
  chmod 0644 "${root}/etc/apt/keyrings/docker.gpg"
  cat > "${root}/etc/apt/sources.list.d/docker.sources" <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${DOCKER_SUITE}
Components: stable
Architectures: amd64
Signed-By: /etc/apt/keyrings/docker.gpg
EOF
}

# enable_units <rootfs>: create the [Install] links that enabling would create, unless present.
enable_units() {
  local root="$1" unit target wants src
  for unit in "${DOCKER_UNITS[@]}"; do
    src="${root}/usr/lib/systemd/system/${unit}"
    [[ -f "$src" ]] || die "unit file missing: ${unit}"
    while IFS= read -r target; do
      [[ -n "$target" ]] || continue
      wants="${root}/etc/systemd/system/${target}.wants"
      mkdir -p "$wants"
      if [[ ! -e "${wants}/${unit}" && ! -L "${wants}/${unit}" ]]; then
        ln -s "/usr/lib/systemd/system/${unit}" "${wants}/${unit}"
      fi
    done < <(sed -n 's/^WantedBy=//p' "$src" | tr ' ' '\n')
  done
}

cleanup() {
  local rc=$?
  unmount_chroot_fs || rc=1
  if [[ -n "$POLICY_CREATED" ]]; then
    rm -f -- "${ROOT:?}/usr/sbin/policy-rc.d"
  fi
  if [[ -n "$ROOT" ]] && { [[ -e "${ROOT}/etc/resolv.conf" ]] || [[ -L "${ROOT}/etc/resolv.conf" ]]; }; then
    rm -f -- "${ROOT:?}/etc/resolv.conf"
  fi
  if [[ -n "$RESOLV_BACKUP" ]]; then
    mv -T -- "$RESOLV_BACKUP" "${ROOT:?}/etc/resolv.conf"
  fi
  if [[ -n "$KEY_TMP" ]]; then
    rm -rf -- "$KEY_TMP"
  fi
  exit "$rc"
}

main() {
  [[ $# -eq 1 ]] || die "usage: install-docker.sh <rootfs directory>"
  ROOT="${1%/}"
  [[ -d "$ROOT" ]] || die "not a directory: ${ROOT}"
  [[ "$(id -u)" -eq 0 ]] || die "must run as root"
  for cmd in curl gpg awk sed mount umount mountpoint chroot find mv; do
    require_cmd "$cmd"
  done
  grep -qx 'VERSION_CODENAME=resolute' "${ROOT}/etc/os-release" || die "rootfs is not Ubuntu 26.04 (resolute)"
  grep -q '^docker:' "${ROOT}/etc/group" || die "docker group is missing (configure-user.sh creates it)"

  trap cleanup EXIT

  KEY_TMP="$(mktemp -d)"
  curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
    --output "${KEY_TMP}/docker.asc" "$DOCKER_KEY_URL"
  verify_key "${KEY_TMP}/docker.asc"
  log "repository key verified (${DOCKER_KEY_FPR})"
  install_repository "$ROOT" "${KEY_TMP}/docker.asc"

  if [[ -e "${ROOT}/etc/resolv.conf" || -L "${ROOT}/etc/resolv.conf" ]]; then
    RESOLV_BACKUP="${ROOT}/etc/resolv.conf.install-docker-backup"
    mv -T -- "${ROOT}/etc/resolv.conf" "$RESOLV_BACKUP"
  fi
  cat /etc/resolv.conf > "${ROOT}/etc/resolv.conf"

  mkdir -p "${ROOT}/usr/sbin"
  printf '#!/bin/sh\nexit 101\n' > "${ROOT}/usr/sbin/policy-rc.d"
  chmod 0755 "${ROOT}/usr/sbin/policy-rc.d"
  POLICY_CREATED=1

  mount_chroot_fs "$ROOT"

  log "installing ${PACKAGES[*]}"
  chroot "$ROOT" /bin/sh -c "export DEBIAN_FRONTEND=noninteractive; apt-get update -q && apt-get install -y -q --no-install-recommends ${PACKAGES[*]}"

  log "enabling docker units (not started)"
  enable_units "$ROOT"

  log "verifying tools in the chroot (no daemon)"
  chroot "$ROOT" docker --version
  chroot "$ROOT" docker buildx version
  chroot "$ROOT" docker compose version
  chroot "$ROOT" containerd --version

  chroot "$ROOT" /bin/sh -c 'apt-get clean'
  find "${ROOT}/var/lib/apt/lists" -mindepth 1 -delete
  find "${ROOT}/tmp" -mindepth 1 -delete

  unmount_chroot_fs || die "unmount failed; the rootfs may still have mounts"
  log "Docker CE installed in ${ROOT}"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
