#!/usr/bin/env bash
# Make the Windows Git Credential Manager (GCM) usable from the WSL git (FR-15):
#   /usr/local/bin/git-credential-wingcm  wrapper that finds git-credential-manager.exe and runs it
#   /etc/gitconfig                        [credential] helper = wingcm
#
# Usage: configure-git-credential.sh <rootfs directory>
#
# Must run as root, after configure-rootfs.sh. Runs no chroot commands and mounts nothing.
# The GCM itself is not installed: it comes from the host's Git for Windows.

set -Eeuo pipefail

WRAPPER="/usr/local/bin/git-credential-wingcm"
GITCONFIG="/etc/gitconfig"

log() {
  printf '[configure-git-credential] %s\n' "$*"
}

die() {
  printf '[configure-git-credential] error: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

# write_wrapper <rootfs>: the wrapper is generated here so that it is checked by ShellCheck
# with this script. Its quoted heredoc keeps every $ literal for the wrapper itself.
# VIVARIUM_WIN_ROOT (default /mnt/c) is the prefix of the Windows drive; tests replace it.
write_wrapper() {
  local path="${1}${WRAPPER}"
  mkdir -p "$(dirname -- "$path")"
  cat > "$path" <<'WRAPPER_EOF'
#!/usr/bin/env bash
# git credential helper for WSL: runs the Windows Git Credential Manager (FR-15).
# Searches, in order: $VIVARIUM_GCM_PATH, then the Git for Windows locations (ucrt64 for 2.56.0
# and later, mingw64 for 2.55.x and earlier), then the standalone GCM. The first file found is
# run with the same arguments and standard input. If none is found, the searched paths go to
# standard error and the exit status is 0, so git falls back to its own prompts.

WIN_ROOT="${VIVARIUM_WIN_ROOT:-/mnt/c}"

candidates=()
if [[ -n "${VIVARIUM_GCM_PATH:-}" ]]; then
  candidates+=("${VIVARIUM_GCM_PATH}")
fi
candidates+=(
  "${WIN_ROOT}/Program Files/Git/ucrt64/bin/git-credential-manager.exe"
  "${WIN_ROOT}/Program Files/Git/mingw64/bin/git-credential-manager.exe"
  "${WIN_ROOT}/Program Files/Git Credential Manager/git-credential-manager.exe"
)

for gcm in "${candidates[@]}"; do
  if [[ -f "$gcm" ]]; then
    exec "$gcm" "$@"
  fi
done

printf 'git-credential-wingcm: git-credential-manager.exe not found. Searched:\n' >&2
for gcm in "${candidates[@]}"; do
  printf '  %s\n' "$gcm" >&2
done
exit 0
WRAPPER_EOF
  chmod 0755 "$path"
}

# write_gitconfig <rootfs>: the system-wide config (the user's ~/.gitconfig is lost on update).
# An existing /etc/gitconfig with other content is refused rather than overwritten.
write_gitconfig() {
  local path="${1}${GITCONFIG}" expected
  expected=$'[credential]\n\thelper = wingcm'
  if [[ -s "$path" ]]; then
    [[ "$(cat "$path")" == "$expected" ]] || die "${path} already has different content"
    return 0
  fi
  printf '%s\n' "$expected" > "$path"
  chmod 0644 "$path"
}

main() {
  [[ $# -eq 1 ]] || die "usage: configure-git-credential.sh <rootfs directory>"
  local root="${1%/}"
  [[ -d "$root" ]] || die "not a directory: ${root}"
  [[ "$(id -u)" -eq 0 ]] || die "must run as root"
  for cmd in mkdir cat chmod dirname; do
    require_cmd "$cmd"
  done
  grep -qx 'VERSION_CODENAME=resolute' "${root}/etc/os-release" || die "rootfs is not Ubuntu 26.04 (resolute)"

  write_wrapper "$root"
  write_gitconfig "$root"

  log "git credential helper configured in ${root}"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
