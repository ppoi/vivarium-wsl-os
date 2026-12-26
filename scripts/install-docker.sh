#!/usr/bin/env bash
# Install Docker CE from Docker's official apt repository (suite: resolute, amd64) into a
# configured Ubuntu 26.04 rootfs (see scripts/configure-user.sh), and enable the docker
# units without starting them. Then check that no package has a pending update.
#
# Usage: install-docker.sh <rootfs directory> [<docker-ce major>]
#   docker-ce major  e.g. 29: install the newest docker-ce of that major version, and docker-ce-cli
#                    of the same version. Fails if the repository has none. Default (or empty):
#                    the newest version. It applies to this run only; no apt pin or hold is left
#                    in the rootfs.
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
# See scripts/configure-rootfs.sh for the reasons.
APT_OPTS=(-o APT::Update::Error-Mode=any -o APT::Get::Never-Include-Phased-Updates=true)

MOUNTED=()
ROOT=""
POLICY_CREATED=""
RESOLV_BACKUP=""
WORK_TMP=""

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

# docker_major <version>: the major version, without the epoch (5:29.10.2-1~... -> 29).
docker_major() {
  local v="${1#*:}"
  printf '%s\n' "${v%%.*}"
}

# select_docker_version <major>: read versions on stdin, one per line, and print the newest one
# of that major. Fails when there is none.
select_docker_version() {
  local major="$1" v best=""
  while IFS= read -r v; do
    [[ -n "$v" && "$(docker_major "$v")" == "$major" ]] || continue
    if [[ -z "$best" ]] || dpkg --compare-versions "$v" gt "$best"; then
      best="$v"
    fi
  done
  [[ -n "$best" ]] || return 1
  printf '%s\n' "$best"
}

# parse_policy: read `apt-cache policy` output and print "<package> <installed> <candidate>".
parse_policy() {
  awk '/^[^ ].*:$/ { pkg = substr($0, 1, length($0) - 1) }
    /^  Installed: / { installed = $2 }
    /^  Candidate: / { print pkg, installed, $2 }'
}

# parse_simulation: read `apt-get -s dist-upgrade` output and print the packages it would install.
parse_simulation() {
  awk '$1 == "Inst" { print $2 }'
}

# classify_updates <policy file> <phased file> [<docker-ce major>]: print every package whose
# candidate differs from the installed version, with the reason it was left. Fails when a package
# was left without a reason.
#   policy file: output of parse_policy; phased file: package names deferred by phasing.
classify_updates() {
  local policy="$1" phased="$2" major="${3:-}" pkg installed candidate rc=0
  while read -r pkg installed candidate; do
    [[ "$installed" != "$candidate" ]] || continue
    if [[ -n "$major" && ( "$pkg" == docker-ce || "$pkg" == docker-ce-cli ) \
      && "$(docker_major "$installed")" == "$major" && "$(docker_major "$candidate")" != "$major" ]]; then
      log "held (docker-ce major ${major}): ${pkg} ${installed} -> ${candidate}"
    elif grep -qxF -- "$pkg" "$phased"; then
      log "deferred (Ubuntu phased update): ${pkg} ${installed} -> ${candidate}"
    else
      log "NOT UPDATED: ${pkg} ${installed} -> ${candidate}"
      rc=1
    fi
  done < "$policy"
  return "$rc"
}

# check_updates <rootfs> [<docker-ce major>]: no update is pending, except those held on purpose
# or deferred by phasing. Uses the package lists already in the rootfs, so an update published
# after the build started does not fail it.
check_updates() {
  local root="$1" major="${2:-}" installed
  chroot "$root" /bin/sh -c "dpkg-query -W -f '\${db:Status-Status} \${Package}\n'" \
    | awk '$1 == "installed" { print $2 }' > "${WORK_TMP}/installed"
  # shellcheck disable=SC2016 # expanded by the shell in the chroot
  chroot "$root" /bin/sh -c 'LC_ALL=C apt-cache policy $(cat)' < "${WORK_TMP}/installed" \
    | parse_policy > "${WORK_TMP}/policy"
  installed="$(wc -l < "${WORK_TMP}/installed")"
  [[ "$installed" -gt 0 && "$(wc -l < "${WORK_TMP}/policy")" -eq "$installed" ]] \
    || die "could not read the update state of all ${installed} packages"

  # Deferred by phasing: upgraded when phased updates are included, but not when they are left out.
  chroot "$root" apt-get -s -o APT::Get::Never-Include-Phased-Updates=true dist-upgrade \
    | parse_simulation | sort > "${WORK_TMP}/without-phased"
  chroot "$root" apt-get -s -o APT::Get::Always-Include-Phased-Updates=true dist-upgrade \
    | parse_simulation | sort > "${WORK_TMP}/with-phased"
  comm -13 "${WORK_TMP}/without-phased" "${WORK_TMP}/with-phased" > "${WORK_TMP}/phased"

  classify_updates "${WORK_TMP}/policy" "${WORK_TMP}/phased" "$major" \
    || die "packages with a pending update remain"
  log "no pending updates in ${installed} packages, other than those listed above as held or deferred"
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
  if [[ -n "$WORK_TMP" ]]; then
    rm -rf -- "$WORK_TMP"
  fi
  exit "$rc"
}

main() {
  [[ $# -eq 1 || $# -eq 2 ]] || die "usage: install-docker.sh <rootfs directory> [<docker-ce major>]"
  ROOT="${1%/}"
  local major="${2:-}" version
  [[ -z "$major" || "$major" =~ ^[1-9][0-9]*$ ]] || die "invalid docker-ce major: ${major}"
  [[ -d "$ROOT" ]] || die "not a directory: ${ROOT}"
  [[ "$(id -u)" -eq 0 ]] || die "must run as root"
  for cmd in curl gpg awk sed mount umount mountpoint chroot find mv dpkg comm sort; do
    require_cmd "$cmd"
  done
  grep -qx 'VERSION_CODENAME=resolute' "${ROOT}/etc/os-release" || die "rootfs is not Ubuntu 26.04 (resolute)"
  grep -q '^docker:' "${ROOT}/etc/group" || die "docker group is missing (configure-user.sh creates it)"

  trap cleanup EXIT

  WORK_TMP="$(mktemp -d)"
  curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
    --output "${WORK_TMP}/docker.asc" "$DOCKER_KEY_URL"
  verify_key "${WORK_TMP}/docker.asc"
  log "repository key verified (${DOCKER_KEY_FPR})"
  install_repository "$ROOT" "${WORK_TMP}/docker.asc"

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

  # Upgrade again: the lists are newer than those configure-rootfs.sh used.
  log "updating the package lists and upgrading"
  chroot "$ROOT" /bin/sh -c "export DEBIAN_FRONTEND=noninteractive; apt-get ${APT_OPTS[*]} update -q && apt-get ${APT_OPTS[*]} dist-upgrade -y -q --no-install-recommends"

  if [[ -n "$major" ]]; then
    version="$(chroot "$ROOT" apt-cache madison docker-ce | awk '{ print $3 }' | select_docker_version "$major")" \
      || die "the repository has no docker-ce with major version ${major}"
    log "docker-ce major ${major}: selected ${version}"
    PACKAGES=("docker-ce=${version}" "docker-ce-cli=${version}" "${PACKAGES[@]:2}")
  fi

  log "installing ${PACKAGES[*]}"
  chroot "$ROOT" /bin/sh -c "export DEBIAN_FRONTEND=noninteractive; apt-get ${APT_OPTS[*]} install -y -q --no-install-recommends ${PACKAGES[*]}"

  log "checking for pending updates"
  check_updates "$ROOT" "$major"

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
