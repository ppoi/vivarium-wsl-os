#!/usr/bin/env bash
# Install pinned build and test tools from GitHub Release archives.
#
# Used by the DevContainer feature (run as root) and by CI (run with sudo).
# Each archive is verified against a pinned SHA-256 before anything is installed.
# Re-running is idempotent: a tool already at the pinned version is left untouched.
#
# Environment:
#   BUILD_TOOLS_INSTALL_DIR  destination directory for command links (default: /usr/local/bin)
#   BUILD_TOOLS_TRIVY        1: also install Trivy, which only the weekly vulnerability check uses
#   BUILD_TOOLS_BATS_PREFIX  installation prefix for bats-core (default: /usr/local/lib/bats-core)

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

GITLEAKS_VERSION="8.30.1"
GITLEAKS_SHA256="551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb"
GITLEAKS_URL="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz"
GITLEAKS_MEMBER="gitleaks"

# Trivy: from the release's published checksum file; the same as the asset digest.
TRIVY_VERSION="0.77.0"
TRIVY_SHA256="c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6"
TRIVY_URL="https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz"
TRIVY_MEMBER="trivy"

# jq is published as a single binary (no archive). Its SHA-256 is listed in the release's
# sha256sum.txt and matches the asset digest shown on the release page.
JQ_VERSION="1.8.2"
JQ_SHA256="b1c22172dd303f3be49e935aa56aa48a8b7a46e0bc838b4997d3bb451495870f"
JQ_URL="https://github.com/jqlang/jq/releases/download/jq-${JQ_VERSION}/jq-linux-amd64"

# bats-core has no release assets or checksum file. It is fetched by its tag's commit
# SHA (v1.14.0 -> eb7f42f8d608ac693d7a4b67474f6714ea68cfc5) and the commit is verified.
BATS_VERSION="1.14.0"
BATS_COMMIT="eb7f42f8d608ac693d7a4b67474f6714ea68cfc5"
BATS_REPO="https://github.com/bats-core/bats-core.git"
BATS_PREFIX="${BUILD_TOOLS_BATS_PREFIX:-/usr/local/lib/bats-core}"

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

detect_gitleaks() {
  "$1" version 2>/dev/null | head -n 1
}

detect_trivy() {
  "$1" --version 2>/dev/null | awk '/^Version:/ {print $2; exit}'
}

detect_bats() {
  "$1" --version 2>/dev/null | awk '{print $2; exit}'
}

detect_jq() {
  "$1" --version 2>/dev/null | sed -n 's/^jq-//p' | head -n 1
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

# install_binary <name> <version> <sha256> <url> <detect function>
# For tools published as a single executable (no archive).
install_binary() {
  local name="$1" version="$2" sha256="$3" url="$4" detect="$5"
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
    --output "${tmp}/${name}" "$url"

  if ! printf '%s  %s\n' "$sha256" "${tmp}/${name}" | sha256sum --check --status; then
    die "SHA-256 mismatch for ${name} ${version}; nothing was installed"
  fi

  install -m 0755 "${tmp}/${name}" "$target"

  current="$("$detect" "$target" || true)"
  [[ "$current" == "$version" ]] || die "${name} reports '${current}' after install; expected ${version}"
  log "installed ${name} ${version} to ${target}"
}

# install_bats: fetch bats-core at the pinned commit, verify the commit, install it under
# BATS_PREFIX, and link the command into INSTALL_DIR.
install_bats() {
  local bin="${BATS_PREFIX}/bin/bats"
  local link="${INSTALL_DIR}/bats"
  local current=""

  if [[ -x "$bin" ]]; then
    current="$(detect_bats "$bin" || true)"
  fi

  if [[ "$current" == "$BATS_VERSION" ]]; then
    log "bats ${BATS_VERSION} is already installed"
  else
    local src
    src="$(mktemp -d)"
    # shellcheck disable=SC2064
    trap "rm -rf '${src}'" RETURN

    log "fetching bats ${BATS_VERSION} (commit ${BATS_COMMIT})"
    git -C "$src" init -q
    git -C "$src" fetch -q --depth 1 "$BATS_REPO" "$BATS_COMMIT"
    git -C "$src" checkout -q FETCH_HEAD
    [[ "$(git -C "$src" rev-parse HEAD)" == "$BATS_COMMIT" ]] \
      || die "bats commit mismatch for ${BATS_VERSION}; nothing was installed"

    "${src}/install.sh" "$BATS_PREFIX" >/dev/null

    current="$(detect_bats "$bin" || true)"
    [[ "$current" == "$BATS_VERSION" ]] || die "bats reports '${current}' after install; expected ${BATS_VERSION}"
    log "installed bats ${BATS_VERSION} to ${BATS_PREFIX}"
  fi

  ln -sfn "$bin" "$link"
  log "linked ${link}"
}

main() {
  check_platform
  for cmd in curl tar sha256sum install mktemp awk git; do
    require_cmd "$cmd"
  done

  install_tool syft "$SYFT_VERSION" "$SYFT_SHA256" "$SYFT_URL" "$SYFT_MEMBER" detect_syft
  install_tool shellcheck "$SHELLCHECK_VERSION" "$SHELLCHECK_SHA256" "$SHELLCHECK_URL" "$SHELLCHECK_MEMBER" detect_shellcheck
  install_tool actionlint "$ACTIONLINT_VERSION" "$ACTIONLINT_SHA256" "$ACTIONLINT_URL" "$ACTIONLINT_MEMBER" detect_actionlint
  install_tool gitleaks "$GITLEAKS_VERSION" "$GITLEAKS_SHA256" "$GITLEAKS_URL" "$GITLEAKS_MEMBER" detect_gitleaks
  if [[ "${BUILD_TOOLS_TRIVY:-}" == 1 ]]; then
    install_tool trivy "$TRIVY_VERSION" "$TRIVY_SHA256" "$TRIVY_URL" "$TRIVY_MEMBER" detect_trivy
  fi
  install_binary jq "$JQ_VERSION" "$JQ_SHA256" "$JQ_URL" detect_jq
  install_bats

  log "done"
}

main "$@"
