#!/usr/bin/env bash
# Scan the commits of a pull request for secrets with gitleaks (NFR-01, #30).
#
# Usage: scan-repo-secrets.sh <base commit> <head commit> [repository directory]
#
# Scans the commits reachable from <head> but not from <base> (git log <base>..<head>), with
# config/gitleaks-repo.toml (gitleaks default rules, no allowlist). Fails on any finding. The
# repository needs the full history of both commits (actions/checkout with fetch-depth: 0).
#
# Bypasses that a pull request could add itself are refused: inline "gitleaks:allow" comments are
# ignored, and the scan fails if the repository has a .gitleaksignore (gitleaks reads one from the
# scanned repository whatever --gitleaks-ignore-path says, so it cannot be switched off). The
# rootfs allowlist (config/gitleaks.toml) is not used.

set -Eeuo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GITLEAKS_REPO_CONFIG="${REPO_ROOT}/config/gitleaks-repo.toml"

log() {
  printf '[scan-repo-secrets] %s\n' "$*"
}

die() {
  printf '[scan-repo-secrets] error: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

# resolve_commit <repo> <rev>: the full SHA of a commit, or an error if it is not in the repository.
resolve_commit() {
  git -C "$1" rev-parse --verify --quiet "${2}^{commit}" || die "commit not found: ${2} (fetch the full history)"
}

# check_no_ignore_file <repo> <head>: no .gitleaksignore is tracked at <head> or present in the
# working tree. Such a file would hide findings from the scan.
check_no_ignore_file() {
  local repo="$1" head="$2" tracked
  tracked="$(git -C "$repo" ls-tree -r --name-only "$head" | grep -E '(^|/)\.gitleaksignore$' || true)"
  [[ -z "$tracked" ]] || die ".gitleaksignore is not allowed (it would hide findings): ${tracked//$'\n'/, }"
  [[ ! -e "${repo}/.gitleaksignore" ]] || die ".gitleaksignore is not allowed (it would hide findings): in the working tree"
}

# scan_range <repo> <base> <head>: gitleaks over git log <base>..<head>; fails on any finding.
# The empty ignore path keeps gitleaks from also reading a .gitleaksignore in the current directory.
scan_range() {
  local repo="$1" base="$2" head="$3" ignore_dir rc=0
  ignore_dir="$(mktemp -d)"
  gitleaks git "$repo" \
    --log-opts "${base}..${head}" \
    --config "$GITLEAKS_REPO_CONFIG" \
    --gitleaks-ignore-path "$ignore_dir" \
    --ignore-gitleaks-allow \
    --no-banner --redact --exit-code 1 || rc=$?
  rmdir "$ignore_dir"
  return "$rc"
}

main() {
  [[ $# -eq 2 || $# -eq 3 ]] || die "usage: scan-repo-secrets.sh <base commit> <head commit> [repository directory]"
  local repo="${3:-.}" base head
  require_cmd git
  require_cmd gitleaks
  [[ -f "$GITLEAKS_REPO_CONFIG" ]] || die "missing ${GITLEAKS_REPO_CONFIG}"
  git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 || die "not a git repository: ${repo}"
  base="$(resolve_commit "$repo" "$1")"
  head="$(resolve_commit "$repo" "$2")"
  check_no_ignore_file "$repo" "$head"

  log "scanning ${base:0:12}..${head:0:12} ($(git -C "$repo" rev-list --count "${base}..${head}") commit(s))"
  if ! scan_range "$repo" "$base" "$head"; then
    die "gitleaks reported findings in ${base:0:12}..${head:0:12}"
  fi
  log "no secrets found"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
