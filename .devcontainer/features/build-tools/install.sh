#!/usr/bin/env bash
# Install pinned build and test tools from GitHub Release archives.
#
# Used by the DevContainer feature (run as root) and by CI (run with sudo).
# Each archive is verified against a pinned SHA-256 before anything is installed.
# Re-running is idempotent: a tool already at the pinned version is left untouched.
#
# Environment:
#   BUILD_TOOLS_INSTALL_DIR  destination directory (default: /usr/local/bin)

set -Eeuo pipefail

INSTALL_DIR="${BUILD_TOOLS_INSTALL_DIR:-/usr/local/bin}"

# Pinned versions and SHA-256 of the linux/amd64 archives.
#   Syft, actionlint: values from the release's published checksum file.
#   ShellCheck (no checksum file is published): the SHA-256 shown as the GitHub
#   release asset digest, which matches the downloaded archive.
SYFT_VERSION="1.57.2"
SYFT_SHA256="ad92bd3ec1b94a3df01d4d0aec199afa9c42b72e86da436ff5f837914d32706b"
SYFT_URL="https://github.com/anchore/syft/releases/download/v${SYFT_VERSION}/syft_${SYFT_VERSION}_linux_amd64.tar.gz"
SYFT_MEMBER="syft"

SHELLCHECK_VERSION="0.12.0"
SHELLCHECK_SHA256="11b3672390576d2dc9d7172d52d51a90f917100b07e0f840a1a96bcc6bc9294e"
SHELLCHECK_URL="https://github.com/koalaman/shellcheck/releases/download/v${SHELLCHECK_VERSION}/shellcheck-v${SHELLCHECK_VERSION}.linux.x86_64.tar.gz"
SHELLCHECK_MEMBER="shellcheck-v${SHELLCHECK_VERSION}/shellcheck"

ACTIONLINT_VERSION="1.7.12"
ACTIONLINT_SHA256="8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8"
ACTIONLINT_URL="https://github.com/rhysd/actionlint/releases/download/v${ACTIONLINT_VERSION}/actionlint_${ACTIONLINT_VERSION}_linux_amd64.tar.gz"
ACTIONLINT_MEMBER="actionlint"

log() {
  printf '[build-tools] %s\n' "$*"
}

die() {
  printf '[build-tools] error: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

check_platform() {
  [[ "$(uname -s)" == "Linux" ]] || die "unsupported OS: $(uname -s) (Linux only)"
  [[ "$(uname -m)" == "x86_64" ]] || die "unsupported architecture: $(uname -m) (x86_64/amd64 only)"
}

detect_syft() {
  "$1" version 2>/dev/null | awk '/^Version:/ {print $2; exit}'
}

detect_shellcheck() {
  "$1" --version 2>/dev/null | awk '/^version:/ {print $2; exit}'
}

detect_actionlint() {
  "$1" --version 2>/dev/null | head -n 1
}

# install_tool <name> <version> <sha256> <url> <archive member> <detect function>
install_tool() {
  local name="$1" version="$2" sha256="$3" url="$4" member="$5" detect="$6"
  local target="${INSTALL_DIR}/${name}"
  local current=""

  if [[ -x "$target" ]]; then
    current="$("$detect" "$target" || true)"
  fi
  if [[ "$current" == "$version" ]]; then
    log "${name} ${version} is already installed"
    return 0
  fi

  local tmp
  tmp="$(mktemp -d)"
  # shellcheck disable=SC2064
  trap "rm -rf '${tmp}'" RETURN

  log "downloading ${name} ${version}"
  curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
    --output "${tmp}/archive.tar.gz" "$url"

  if ! printf '%s  %s\n' "$sha256" "${tmp}/archive.tar.gz" | sha256sum --check --status; then
    die "SHA-256 mismatch for ${name} ${version}; nothing was installed"
  fi

  tar -xzf "${tmp}/archive.tar.gz" -C "$tmp" "$member"
  install -m 0755 "${tmp}/${member}" "$target"

  current="$("$detect" "$target" || true)"
  [[ "$current" == "$version" ]] || die "${name} reports '${current}' after install; expected ${version}"
  log "installed ${name} ${version} to ${target}"
}

main() {
  check_platform
  for cmd in curl tar sha256sum install mktemp awk; do
    require_cmd "$cmd"
  done

  install_tool syft "$SYFT_VERSION" "$SYFT_SHA256" "$SYFT_URL" "$SYFT_MEMBER" detect_syft
  install_tool shellcheck "$SHELLCHECK_VERSION" "$SHELLCHECK_SHA256" "$SHELLCHECK_URL" "$SHELLCHECK_MEMBER" detect_shellcheck
  install_tool actionlint "$ACTIONLINT_VERSION" "$ACTIONLINT_SHA256" "$ACTIONLINT_URL" "$ACTIONLINT_MEMBER" detect_actionlint

  log "done"
}

main "$@"
