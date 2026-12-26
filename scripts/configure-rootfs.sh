#!/usr/bin/env bash
# Configure an unpacked Ubuntu 26.04 rootfs (see scripts/fetch-base-rootfs.sh):
# upgrade every package of the base image and install the FR-05 tools and systemd in a chroot,
# generate locales, set Asia/Tokyo,
# write /etc/wsl.conf for systemd, and empty /etc/machine-id.
#
# Usage: configure-rootfs.sh <rootfs directory>
#
# Must run as root. /proc, /sys, /dev and /dev/pts are mounted inside the rootfs for the
# duration of the run and unmounted on exit, whether the run succeeds or fails.
# Temporary files (policy-rc.d, the host resolv.conf) are removed on exit, and the rootfs's
# original resolv.conf is restored.

set -Eeuo pipefail

PACKAGES=(
  systemd systemd-sysv libpam-systemd dbus-user-session sudo locales tzdata ca-certificates
  git curl less iproute2 bind9-dnsutils iputils-ping openssl
)

# Error-Mode=any: apt-get update otherwise exits 0 when a repository cannot be fetched, and the
#   build would go on with stale packages.
# Never-Include-Phased-Updates: leave out updates that Ubuntu is still rolling out. apt includes
#   them by default in a chroot. Updates in the security pocket are not held back by this.
APT_OPTS=(-o APT::Update::Error-Mode=any -o APT::Get::Never-Include-Phased-Updates=true)

MOUNTED=()
ROOT=""
POLICY_CREATED=""
RESOLV_BACKUP=""

log() {
  printf '[configure-rootfs] %s\n' "$*"
}

die() {
  printf '[configure-rootfs] error: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

# mount_chroot_fs <rootfs>: mount the pseudo filesystems and record each mount point.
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

# unmount_chroot_fs: unmount in reverse order. Any failure is reported and makes the run fail.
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

# write_wsl_conf <rootfs>: enable systemd in WSL. [user] is added with the vivarium user.
write_wsl_conf() {
  printf '[boot]\nsystemd=true\n' > "${1}/etc/wsl.conf"
}

# enable_locales <rootfs>: uncomment C.UTF-8 and ja_JP.UTF-8 in locale.gen.
enable_locales() {
  local gen="${1}/etc/locale.gen"
  [[ -f "$gen" ]] || die "missing ${gen}"
  sed -i -e 's/^# *\(C\.UTF-8 UTF-8\)/\1/' -e 's/^# *\(ja_JP\.UTF-8 UTF-8\)/\1/' "$gen"
  grep -qx 'C.UTF-8 UTF-8' "$gen" || die "C.UTF-8 is not enabled in locale.gen"
  grep -qx 'ja_JP.UTF-8 UTF-8' "$gen" || die "ja_JP.UTF-8 is not enabled in locale.gen"
}

# set_timezone <rootfs>: Asia/Tokyo through /etc/localtime and /etc/timezone.
set_timezone() {
  local root="$1"
  [[ -e "${root}/usr/share/zoneinfo/Asia/Tokyo" ]] || die "zoneinfo for Asia/Tokyo is missing"
  ln -sfn /usr/share/zoneinfo/Asia/Tokyo "${root}/etc/localtime"
  printf 'Asia/Tokyo\n' > "${root}/etc/timezone"
}

# clear_machine_id <rootfs>: the ID is generated on first boot, so the image carries none.
clear_machine_id() {
  : > "${1}/etc/machine-id"
}

# clean_apt_state <rootfs>: remove package lists, caches, and temporary files.
clean_apt_state() {
  local root="${1:?}"
  find "${root}/var/lib/apt/lists" -mindepth 1 -delete
  find "${root}/var/cache/apt" -type f -name '*.bin' -delete
  find "${root}/var/cache/apt/archives" -type f -name '*.deb' -delete
  find "${root}/tmp" -mindepth 1 -delete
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
  exit "$rc"
}

main() {
  [[ $# -eq 1 ]] || die "usage: configure-rootfs.sh <rootfs directory>"
  ROOT="${1%/}"
  [[ -d "$ROOT" ]] || die "not a directory: ${ROOT}"
  [[ "$(id -u)" -eq 0 ]] || die "must run as root"
  for cmd in mount umount mountpoint chroot find sed ln mv; do
    require_cmd "$cmd"
  done
  grep -qx 'VERSION_CODENAME=resolute' "${ROOT}/etc/os-release" || die "rootfs is not Ubuntu 26.04 (resolute)"

  trap cleanup EXIT

  # Keep the original resolv.conf (file or symlink) aside, and put a copy of the host's in place
  # for apt. The original is restored on exit.
  if [[ -e "${ROOT}/etc/resolv.conf" || -L "${ROOT}/etc/resolv.conf" ]]; then
    RESOLV_BACKUP="${ROOT}/etc/resolv.conf.configure-rootfs-backup"
    mv -T -- "${ROOT}/etc/resolv.conf" "$RESOLV_BACKUP"
  fi
  cat /etc/resolv.conf > "${ROOT}/etc/resolv.conf"

  # Stop services from starting during package configuration.
  mkdir -p "${ROOT}/usr/sbin"
  printf '#!/bin/sh\nexit 101\n' > "${ROOT}/usr/sbin/policy-rc.d"
  chmod 0755 "${ROOT}/usr/sbin/policy-rc.d"
  POLICY_CREATED=1

  mount_chroot_fs "$ROOT"

  # The base image is pinned by digest, so its own packages stay old unless they are upgraded.
  log "upgrading the base image's packages"
  chroot "$ROOT" /bin/sh -c "export DEBIAN_FRONTEND=noninteractive; apt-get ${APT_OPTS[*]} update -q && apt-get ${APT_OPTS[*]} dist-upgrade -y -q --no-install-recommends"

  log "installing packages"
  chroot "$ROOT" /bin/sh -c "export DEBIAN_FRONTEND=noninteractive; apt-get ${APT_OPTS[*]} install -y -q --no-install-recommends ${PACKAGES[*]}"

  log "generating locales"
  enable_locales "$ROOT"
  chroot "$ROOT" /bin/sh -c 'locale-gen'

  log "setting timezone and wsl.conf"
  set_timezone "$ROOT"
  write_wsl_conf "$ROOT"

  log "clearing machine-id and apt state"
  clear_machine_id "$ROOT"
  chroot "$ROOT" /bin/sh -c 'apt-get clean'
  clean_apt_state "$ROOT"

  unmount_chroot_fs || die "unmount failed; the rootfs may still have mounts"
  log "rootfs configured: ${ROOT}"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
