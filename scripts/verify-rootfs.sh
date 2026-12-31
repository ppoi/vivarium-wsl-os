#!/usr/bin/env bash
# Stage 3 verification of a packaged build (requirements section 7, automatable items).
#
# Usage: verify-rootfs.sh <build directory>
#   The build directory is one produced by scripts/package-rootfs.sh. The archive is extracted
#   to a temporary directory and checked there; the build directory itself is not modified.
#
# Must run as root (the rootfs is owned by root; chroot checks need /proc and /dev).
# Exit status: 0 when every check passes, 1 otherwise. Each check prints PASS or FAIL.

set -Eeuo pipefail

SIZE_LIMIT_BYTES=300000000
VERSION_NAME_STEM="vivarium-wsl"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
GITLEAKS_CONFIG="${REPO_ROOT}/config/gitleaks.toml"
TMP=""
TREE=""
MOUNTED=()
FAILURES=0

log() {
  printf '%s\n' "$*"
}

die() {
  printf 'verify-rootfs: error: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

# run_check <name> <function> [args...]: run one check and record the result.
run_check() {
  local name="$1" fn="$2" out rc=0
  shift 2
  out="$("$fn" "$@" 2>&1)" || rc=$?
  if [[ $rc -eq 0 ]]; then
    log "PASS ${name}"
  else
    log "FAIL ${name}: ${out:-check failed}"
    FAILURES=$((FAILURES + 1))
  fi
}

# ---- file-level checks (also unit-tested) ----

# check_sudoers_file <rootfs>: exact rule, mode 0440, parsed by visudo.
check_sudoers_file() {
  local f="${1}/etc/sudoers.d/vivarium"
  [[ -f "$f" ]] || { echo "missing ${f}"; return 1; }
  [[ "$(cat "$f")" == "vivarium ALL=(ALL) NOPASSWD:ALL" ]] || { echo "unexpected sudoers rule"; return 1; }
  [[ "$(stat -c %a "$f")" == "440" ]] || { echo "mode is not 0440"; return 1; }
}

# check_wsl_conf <rootfs>: systemd on, default user vivarium.
check_wsl_conf() {
  local f="${1}/etc/wsl.conf"
  [[ -f "$f" ]] || { echo "missing ${f}"; return 1; }
  grep -qx '\[boot\]' "$f" || { echo "no [boot] section"; return 1; }
  grep -qx 'systemd=true' "$f" || { echo "systemd is not enabled"; return 1; }
  grep -qx '\[user\]' "$f" || { echo "no [user] section"; return 1; }
  grep -qx 'default=vivarium' "$f" || { echo "default user is not vivarium"; return 1; }
}

# check_machine_id_empty <rootfs>
check_machine_id_empty() {
  local f="${1}/etc/machine-id"
  [[ -f "$f" ]] || { echo "missing ${f}"; return 1; }
  [[ ! -s "$f" ]] || { echo "machine-id is not empty"; return 1; }
}

# check_localtime <rootfs>
check_localtime() {
  [[ "$(readlink "${1}/etc/localtime")" == "/usr/share/zoneinfo/Asia/Tokyo" ]] \
    || { echo "/etc/localtime is not Asia/Tokyo"; return 1; }
}

# check_user_entry <rootfs>: vivarium with UID/GID 1000, locked password, docker membership.
check_user_entry() {
  local root="$1"
  awk -F: '$1 == "vivarium" && $3 == 1000 && $4 == 1000 && $6 == "/home/vivarium" { found = 1 } END { exit !found }' \
    "${root}/etc/passwd" || { echo "vivarium (1000:1000, /home/vivarium) not in passwd"; return 1; }
  awk -F: '$1 == "docker" && $4 ~ /(^|,)vivarium(,|$)/ { found = 1 } END { exit !found }' \
    "${root}/etc/group" || { echo "vivarium is not in the docker group"; return 1; }
  awk -F: '$1 == "vivarium" && $2 ~ /^[!*]/ { found = 1 } END { exit !found }' \
    "${root}/etc/shadow" || { echo "vivarium password is not locked"; return 1; }
}

# check_docker_units <rootfs>: the units are enabled (links exist), not started.
check_docker_units() {
  local root="$1" unit target
  for pair in "multi-user.target:docker.service" "multi-user.target:containerd.service" "sockets.target:docker.socket"; do
    target="${pair%%:*}"
    unit="${pair#*:}"
    [[ -L "${root}/etc/systemd/system/${target}.wants/${unit}" ]] || { echo "${unit} is not enabled"; return 1; }
  done
}

# check_no_leftovers <rootfs>: nothing from the build process remains.
check_no_leftovers() {
  local root="$1"
  [[ ! -e "${root}/usr/sbin/policy-rc.d" ]] || { echo "policy-rc.d remains"; return 1; }
  [[ ! -e "${root}/etc/resolv.conf.configure-rootfs-backup" ]] || { echo "resolv.conf backup remains"; return 1; }
  [[ ! -e "${root}/etc/resolv.conf.install-docker-backup" ]] || { echo "resolv.conf backup remains"; return 1; }
  [[ -z "$(find "${root}/var/lib/apt/lists" -mindepth 1 -print -quit)" ]] || { echo "apt lists remain"; return 1; }
  [[ -z "$(find "${root}/tmp" -mindepth 1 -print -quit)" ]] || { echo "/tmp is not empty"; return 1; }
  [[ -z "$(find "${root}/usr/local/share/ca-certificates" -type f -print -quit 2>/dev/null)" ]] \
    || { echo "a local CA certificate is installed"; return 1; }
}

# check_no_package_pins <rootfs>: no apt preference or dpkg hold keeps users from upgrading (#55).
check_no_package_pins() {
  local root="$1" found
  found="$(find "${root}/etc/apt/preferences" "${root}/etc/apt/preferences.d" -type f -print -quit 2>/dev/null || true)"
  [[ -z "$found" ]] || { echo "apt preferences remain: ${found#"$root"}"; return 1; }
  if grep -q '^Status: hold ' "${root}/var/lib/dpkg/status"; then
    echo "a package is on hold"
    return 1
  fi
}

# check_release_file <rootfs> <build id> <version>
check_release_file() {
  local f="${1}/etc/vivarium-release"
  [[ -f "$f" ]] || { echo "missing ${f}"; return 1; }
  grep -qx "BUILD_ID=${2}" "$f" || { echo "BUILD_ID does not match ${2}"; return 1; }
  grep -qx "VERSION=${3}" "$f" || { echo "VERSION does not match ${3}"; return 1; }
}

# scan_secrets <tree>: gitleaks over the extracted tree; fails on any finding.
scan_secrets() {
  local tree="$1" report="${TMP}/gitleaks-report.json"
  [[ -f "$GITLEAKS_CONFIG" ]] || { echo "missing ${GITLEAKS_CONFIG}"; return 1; }
  if ! gitleaks dir "$tree" --config "$GITLEAKS_CONFIG" --no-banner --redact --exit-code 1 \
    --report-format json --report-path "$report" >/dev/null 2>&1; then
    echo "gitleaks reported findings (see ${report})"
    return 1
  fi
}

# ---- checks that need the extracted tree and chroot ----

chroot_sh() {
  chroot "$TREE" /bin/sh -c "$1"
}

check_os() {
  grep -qx 'ID=ubuntu' "${TREE}/etc/os-release" || { echo "not Ubuntu"; return 1; }
  grep -qx 'VERSION_CODENAME=resolute' "${TREE}/etc/os-release" || { echo "not resolute (26.04)"; return 1; }
  [[ "$(chroot_sh 'dpkg --print-architecture')" == "amd64" ]] || { echo "architecture is not amd64"; return 1; }
}

check_fr05_commands() {
  local cmd
  for cmd in ip ss dig ping curl openssl git less sudo; do
    chroot_sh "command -v ${cmd} >/dev/null" || { echo "${cmd} not found"; return 1; }
  done
  chroot_sh 'ip -V >/dev/null 2>&1 && ss -V >/dev/null 2>&1 && dig -v >/dev/null 2>&1 && ping -V >/dev/null 2>&1 && curl --version >/dev/null 2>&1 && openssl version >/dev/null 2>&1 && git --version >/dev/null 2>&1 && less --version >/dev/null 2>&1 && sudo -V >/dev/null 2>&1' \
    || { echo "a FR-05 command failed to run"; return 1; }
}

check_docker_tools() {
  chroot_sh 'docker --version >/dev/null 2>&1 && docker buildx version >/dev/null 2>&1 && docker compose version >/dev/null 2>&1 && containerd --version >/dev/null 2>&1' \
    || { echo "docker, buildx, compose, or containerd did not report a version"; return 1; }
}

check_locales() {
  local list
  list="$(chroot_sh 'locale -a')"
  grep -qx 'C.utf8' <<<"$list" || { echo "C.utf8 locale missing"; return 1; }
  grep -qx 'ja_JP.utf8' <<<"$list" || { echo "ja_JP.utf8 locale missing"; return 1; }
}

check_sudoers_valid() {
  chroot_sh 'visudo -c >/dev/null 2>&1' || { echo "visudo reports an error"; return 1; }
}

# check_session_packages <rootfs>: the systemd user session needs these (see #25).
check_session_packages() {
  local pkg
  for pkg in libpam-systemd dbus-user-session; do
    awk -v p="$pkg" 'BEGIN { RS = ""; FS = "\n" }
      { named = 0; ok = 0
        for (i = 1; i <= NF; i++) {
          if ($i == "Package: " p) named = 1
          if ($i ~ /^Status: .* installed$/) ok = 1
        }
        if (named && ok) found = 1 }
      END { exit found ? 0 : 1 }' "${1}/var/lib/dpkg/status" \
      || { echo "${pkg} is not installed"; return 1; }
  done
}

# check_pam_systemd <rootfs>: pam_systemd is configured for user sessions (see #25).
check_pam_systemd() {
  grep -qs 'pam_systemd.so' "${1}/usr/lib/pam.d/systemd-user" "${1}/etc/pam.d/common-session" \
    || { echo "pam_systemd is not configured"; return 1; }
}

# check_root_mode <rootfs>: the root of the filesystem must be 0755, or WSL users cannot reach /
# (see #25).
check_root_mode() {
  [[ "$(stat -c %a "$1")" == "755" ]] || { echo "rootfs root is $(stat -c %a "$1"), expected 755"; return 1; }
}

# check_workspaces_dir <rootfs>: the /workspaces mount point is owned by vivarium (1000:1000) with
# mode 0755 (FR-06, #45).
check_workspaces_dir() {
  local d="${1}/workspaces"
  [[ -d "$d" ]] || { echo "missing ${d}"; return 1; }
  [[ "$(stat -c %u:%g "$d")" == "1000:1000" ]] || { echo "owner is not vivarium (1000:1000)"; return 1; }
  [[ "$(stat -c %a "$d")" == "755" ]] || { echo "mode is not 0755"; return 1; }
}

# check_workspaces_fstab <rootfs>: the /workspaces line (label, nofail) is present, and no line
# mounts anything on /devcontainer-state (the host bind mount was removed, FR-06, FR-14, #51).
check_workspaces_fstab() {
  local fstab="${1}/etc/fstab"
  grep -qxF 'LABEL=vivarium-volume /workspaces ext4 defaults,nofail 0 2' "$fstab" \
    || { echo "fstab has no LABEL=vivarium-volume line for /workspaces"; return 1; }
  if awk '!/^[[:space:]]*#/ && $2 == "/devcontainer-state" { found = 1 } END { exit !found }' "$fstab"; then
    echo "fstab still has a line for /devcontainer-state"
    return 1
  fi
}

# check_no_state_dir <rootfs>: the rootfs has no /devcontainer-state (#51). The state directory is
# /workspaces/.devcontainer-state on the workspace VHDX.
check_no_state_dir() {
  [[ ! -e "${1}/devcontainer-state" ]] || { echo "${1}/devcontainer-state exists"; return 1; }
}

# check_state_profile <rootfs>: the login-shell variables for devcontainer.json (FR-14, #51).
check_state_profile() {
  local f="${1}/etc/profile.d/devcontainer-state.sh"
  [[ -f "$f" ]] || { echo "missing ${f}"; return 1; }
  grep -qx 'export DEVCONTAINER_STATE_SOURCE=/workspaces/.devcontainer-state' "$f" \
    || { echo "DEVCONTAINER_STATE_SOURCE is not set"; return 1; }
  grep -qx 'export DEVCONTAINER_STATE_TYPE=bind' "$f" \
    || { echo "DEVCONTAINER_STATE_TYPE is not set"; return 1; }
}

# check_user_env_profile <rootfs>: the script that loads /workspaces/.vivarium/env at login is
# installed and is valid sh (FR-16).
check_user_env_profile() {
  local f="${1}/etc/profile.d/vivarium-user-env.sh"
  [[ -f "$f" ]] || { echo "missing ${f}"; return 1; }
  [[ "$(stat -c %a "$f")" == "644" ]] || { echo "mode is not 0644"; return 1; }
  grep -qx '_vivarium_env_file=/workspaces/.vivarium/env' "$f" \
    || { echo "it does not read /workspaces/.vivarium/env"; return 1; }
  sh -n "$f" || { echo "syntax error in ${f}"; return 1; }
}

# check_git_wrapper <rootfs>: the wingcm wrapper exists, is executable by all, and runs the GCM (FR-15).
check_git_wrapper() {
  local f="${1}/usr/local/bin/git-credential-wingcm"
  [[ -f "$f" ]] || { echo "missing ${f}"; return 1; }
  [[ "$(stat -c %a "$f")" == "755" ]] || { echo "mode is not 0755"; return 1; }
  grep -qF 'git-credential-manager.exe' "$f" || { echo "wrapper does not search for git-credential-manager.exe"; return 1; }
}

# check_gitconfig_helper <rootfs>: /etc/gitconfig names the wingcm helper (FR-15).
check_gitconfig_helper() {
  local f="${1}/etc/gitconfig"
  [[ -f "$f" ]] || { echo "missing ${f}"; return 1; }
  grep -qx '\[credential\]' "$f" || { echo "no [credential] section in ${f}"; return 1; }
  grep -qx $'\thelper = wingcm' "$f" || { echo "helper is not wingcm in ${f}"; return 1; }
}

# check_git_helper_chroot: git itself reads the system config (requirements section 7).
check_git_helper_chroot() {
  [[ "$(chroot_sh 'git config --system credential.helper')" == "wingcm" ]] \
    || { echo "git config --system credential.helper is not wingcm"; return 1; }
}

check_sbom() {
  local sbom="$1" dpkg_count sbom_count
  jq -e '.spdxVersion == "SPDX-2.3"' "$sbom" >/dev/null || { echo "not SPDX-2.3 JSON"; return 1; }
  dpkg_count="$(awk '/^Package: /{p=$2} /^Status: .* installed$/{print p}' "${TREE}/var/lib/dpkg/status" | sort -u | wc -l)"
  sbom_count="$(jq '[.packages[] | select(any(.externalRefs[]?; .referenceLocator | startswith("pkg:deb/")))] | length' "$sbom")"
  [[ "$dpkg_count" == "$sbom_count" ]] || { echo "deb packages: SBOM ${sbom_count}, dpkg ${dpkg_count}"; return 1; }
}

check_archive_size() {
  local bytes
  bytes="$(stat -c %s "$1")"
  [[ "$bytes" -le "$SIZE_LIMIT_BYTES" ]] || { echo "${bytes} bytes exceeds ${SIZE_LIMIT_BYTES}"; return 1; }
}

check_checksum() {
  (cd "$(dirname -- "$1")" && sha256sum -c --status "$(basename -- "$1")") || { echo "SHA-256 does not match"; return 1; }
}

check_metadata() {
  local meta="$1" archive_sha
  jq -e '.archive.sha256 and .archive.bytes and .build_id and .version' "$meta" >/dev/null \
    || { echo "build-metadata.json is incomplete"; return 1; }
  archive_sha="$(jq -r '.archive.sha256' "$meta")"
  [[ "$archive_sha" == "$(cut -d' ' -f1 "${2}.sha256")" ]] || { echo "metadata SHA-256 does not match the checksum file"; return 1; }
}

cleanup() {
  local rc=$?
  local i
  for (( i=${#MOUNTED[@]}-1; i>=0; i-- )); do
    if mountpoint -q "${MOUNTED[$i]}"; then
      umount "${MOUNTED[$i]}" || rc=1
    fi
  done
  if [[ -n "$TMP" ]]; then
    rm -rf -- "$TMP"
  fi
  exit "$rc"
}

main() {
  [[ $# -eq 1 ]] || die "usage: verify-rootfs.sh <build directory>"
  local build="${1%/}"
  local build_id version archive stem
  build_id="$(basename -- "$build")"
  [[ -f "${build}/build-metadata.json" ]] || die "not a packaged build: ${build}"
  [[ "$(id -u)" -eq 0 ]] || die "must run as root"
  for cmd in tar gzip sha256sum jq awk stat grep find chroot mount umount mountpoint gitleaks readlink; do
    require_cmd "$cmd"
  done

  version="$(jq -r '.version' "${build}/build-metadata.json")"
  stem="${VERSION_NAME_STEM}-${version}-ubuntu-26.04-amd64"
  archive="${build}/${stem}.tar.gz"
  [[ -f "$archive" ]] || die "archive missing: ${archive}"

  TMP="$(mktemp -d)"
  trap cleanup EXIT
  TREE="${TMP}/tree"
  mkdir "$TREE"
  tar --numeric-owner -xzf "$archive" -C "$TREE"

  mkdir -p "${TREE}/proc" "${TREE}/dev"
  mount -t proc proc "${TREE}/proc"
  MOUNTED+=("${TREE}/proc")
  mount --bind /dev "${TREE}/dev"
  MOUNTED+=("${TREE}/dev")

  log "verify-rootfs: ${build_id}"
  run_check "artifacts present" bash -c "test -f '${archive}' && test -f '${archive}.sha256' && test -f '${build}/${stem}.spdx.json' && test -f '${build}/build-metadata.json'"
  run_check "archive SHA-256" check_checksum "${archive}.sha256"
  run_check "archive size within limit (NFR-05)" check_archive_size "$archive"
  run_check "metadata matches checksum" check_metadata "${build}/build-metadata.json" "$archive"
  run_check "SBOM is SPDX-2.3 and matches dpkg (FR-09)" check_sbom "${build}/${stem}.spdx.json"
  run_check "release file (FR-08)" check_release_file "$TREE" "$build_id" "$version"
  run_check "OS is Ubuntu 26.04 amd64 (FR-01)" check_os
  run_check "FR-05 commands run" check_fr05_commands
  run_check "Docker CE, buildx, compose, containerd report versions (FR-02)" check_docker_tools
  run_check "locales C.UTF-8 and ja_JP.UTF-8 (FR-05)" check_locales
  run_check "timezone is Asia/Tokyo (FR-05)" check_localtime "$TREE"
  run_check "wsl.conf: systemd and default user (FR-03, FR-04)" check_wsl_conf "$TREE"
  run_check "machine-id is empty" check_machine_id_empty "$TREE"
  run_check "vivarium user, docker group, locked password (FR-04)" check_user_entry "$TREE"
  run_check "sudoers: NOPASSWD for vivarium (FR-04)" check_sudoers_file "$TREE"
  run_check "sudoers parses (visudo)" check_sudoers_valid
  run_check "docker units are enabled (FR-02)" check_docker_units "$TREE"
  run_check "systemd user-session packages installed (FR-03, #25)" check_session_packages "$TREE"
  run_check "pam_systemd configured (#25)" check_pam_systemd "$TREE"
  run_check "rootfs root is 0755 so WSL users can reach / (#25)" check_root_mode "$TREE"
  run_check "/workspaces owner vivarium, mode 0755 (FR-06, #45)" check_workspaces_dir "$TREE"
  run_check "fstab line for /workspaces, none for /devcontainer-state (FR-06, #51)" check_workspaces_fstab "$TREE"
  run_check "no /devcontainer-state in the rootfs (FR-14, #51)" check_no_state_dir "$TREE"
  run_check "profile.d sets DEVCONTAINER_STATE_* (FR-14, #51)" check_state_profile "$TREE"
  run_check "profile.d loads /workspaces/.vivarium/env (FR-16)" check_user_env_profile "$TREE"
  run_check "git credential wrapper is installed, mode 0755 (FR-15, #34)" check_git_wrapper "$TREE"
  run_check "/etc/gitconfig sets credential.helper = wingcm (FR-15, #34)" check_gitconfig_helper "$TREE"
  run_check "git reads credential.helper = wingcm from the system config (FR-15, #34)" check_git_helper_chroot
  run_check "no apt pins or holds (#55)" check_no_package_pins "$TREE"
  run_check "no build leftovers" check_no_leftovers "$TREE"
  run_check "no secrets (gitleaks)" scan_secrets "$TREE"

  if [[ "$FAILURES" -gt 0 ]]; then
    log "${FAILURES} check(s) failed"
    exit 1
  fi
  log "all checks passed"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
