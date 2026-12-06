#!/usr/bin/env bash
# Fetch the pinned Ubuntu Base OCI image (linux/amd64) with curl, verify every blob against
# its digest, and unpack the layers into <output-root>/<build-id>/rootfs.
#
# Usage: fetch-base-rootfs.sh [<build-id>] [<output-root>]
#   build-id     <version>-<UTC timestamp>, e.g. 0.1.0-20261207T120000Z (default: generated now)
#   output-root  default: <repository>/.work/artifacts
#
# Must run as root so that the ownership recorded in the image is preserved.
# On failure, the build directory created by this run is removed.

set -Eeuo pipefail

REGISTRY="https://registry-1.docker.io/v2"
AUTH_URL="https://auth.docker.io/token?service=registry.docker.io&scope=repository:library/ubuntu:pull"
REPOSITORY="library/ubuntu"
# Digest of the linux/amd64 image manifest of library/ubuntu:26.04.
MANIFEST_DIGEST="sha256:59ece4bf6b7ecc5850550e13c2703fd252715fa4b0108bddb402651f68274c4c"
VERSION="0.1.0"
MANIFEST_ACCEPT="application/vnd.oci.image.manifest.v1+json,application/vnd.docker.distribution.manifest.v2+json"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Ownership flags for tar: keep the image's numeric owners when running as root.
if [[ "$(id -u)" -eq 0 ]]; then
  OWNERSHIP=(--numeric-owner --same-owner --same-permissions)
else
  OWNERSHIP=(--no-same-owner --same-permissions)
fi

BUILD_DIR_CREATED=""
BUILD_TMP=""

log() {
  printf '[fetch-base] %s\n' "$*"
}

die() {
  printf '[fetch-base] error: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

# curl_get <url> <output file> [accept header]
curl_get() {
  local url="$1" out="$2" accept="${3:-}"
  local args=(--fail --silent --show-error --location --proto '=https' --tlsv1.2 --output "$out")
  if [[ -n "$accept" ]]; then
    args+=(-H "Accept: ${accept}")
  fi
  if [[ -n "${TOKEN:-}" ]]; then
    args+=(-H "Authorization: Bearer ${TOKEN}")
  fi
  curl "${args[@]}" "$url"
}

# verify_digest <file> <sha256:digest>: returns non-zero when the file does not match.
verify_digest() {
  local file="$1" digest="$2"
  [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || die "unsupported digest: ${digest}"
  printf '%s  %s\n' "${digest#sha256:}" "$file" | sha256sum --check --status
}

# check_rel_path <path>: accept only relative paths without ".." segments.
check_rel_path() {
  local p="$1"
  [[ -n "$p" && "$p" != /* ]] || return 1
  case "/${p}/" in
    */../*) return 1 ;;
  esac
  return 0
}

# check_layer_entries <layer.tar.gz>: reject absolute names and ".." segments.
check_layer_entries() {
  local layer="$1"
  tar -tzf "$layer" | awk '/^\/|(^|\/)\.\.(\/|$)/ { bad = 1 } END { exit bad ? 1 : 0 }'
}

# apply_layer <layer.tar.gz> <rootfs>: apply one OCI layer, including whiteouts.
apply_layer() {
  local layer="$1" root="$2"
  local stage wh dir base name
  local -a whiteouts

  check_layer_entries "$layer" || die "layer has an absolute or parent-relative entry: ${layer}"

  stage="$(mktemp -d)"
  tar -xzf "$layer" -C "$stage" "${OWNERSHIP[@]}"

  mapfile -d '' -t whiteouts < <(find "$stage" -name '.wh.*' -print0)
  for wh in "${whiteouts[@]}"; do
    dir="$(dirname -- "${wh#"${stage}"/}")"
    base="$(basename -- "$wh")"
    check_rel_path "$dir" || die "unsafe whiteout location: ${wh}"
    if [[ "$base" == ".wh..wh..opq" ]]; then
      # Opaque directory: drop everything that lower layers provided.
      if [[ -d "${root}/${dir}" ]]; then
        find "${root}/${dir}" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
      fi
    else
      name="${base#.wh.}"
      [[ -n "$name" && "$name" != "." && "$name" != ".." ]] || die "unsafe whiteout name: ${wh}"
      rm -rf -- "${root:?}/${dir}/${name}"
    fi
    rm -f -- "$wh"
  done

  mkdir -p "$root"
  tar -C "$stage" -cf - . | tar -C "$root" "${OWNERSHIP[@]}" -xf -
  rm -rf -- "$stage"
}

cleanup() {
  local rc=$?
  if [[ -n "$BUILD_TMP" ]]; then
    rm -rf -- "$BUILD_TMP"
  fi
  if [[ $rc -ne 0 && -n "$BUILD_DIR_CREATED" ]]; then
    log "removing incomplete build: ${BUILD_DIR_CREATED}"
    rm -rf -- "$BUILD_DIR_CREATED"
  fi
}

main() {
  local build_id="${1:-${VERSION}-$(date -u +%Y%m%dT%H%M%SZ)}"
  local output_root="${2:-${REPO_ROOT}/.work/artifacts}"

  [[ "$build_id" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]{8}T[0-9]{6}Z$ ]] || die "invalid build id: ${build_id}"

  for cmd in curl jq tar sha256sum awk find mktemp stat; do
    require_cmd "$cmd"
  done
  [[ "$(id -u)" -eq 0 ]] || die "must run as root (ownership from the image must be preserved)"

  local build_dir="${output_root}/${build_id}"
  [[ ! -e "$build_dir" ]] || die "already exists: ${build_dir}"
  mkdir -p "$output_root"
  mkdir "$build_dir"
  BUILD_DIR_CREATED="$build_dir"
  BUILD_TMP="$(mktemp -d)"
  trap cleanup EXIT

  local rootfs="${build_dir}/rootfs"
  mkdir "$rootfs"

  log "requesting a pull token"
  TOKEN="$(curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 "$AUTH_URL" | jq -r '.token')"
  [[ -n "$TOKEN" && "$TOKEN" != "null" ]] || die "failed to obtain a pull token"

  local manifest="${BUILD_TMP}/manifest.json"
  log "fetching manifest ${MANIFEST_DIGEST}"
  curl_get "${REGISTRY}/${REPOSITORY}/manifests/${MANIFEST_DIGEST}" "$manifest" "$MANIFEST_ACCEPT"
  verify_digest "$manifest" "$MANIFEST_DIGEST" || die "manifest digest mismatch"

  local config_digest config="${BUILD_TMP}/config.json"
  config_digest="$(jq -r '.config.digest' "$manifest")"
  curl_get "${REGISTRY}/${REPOSITORY}/blobs/${config_digest}" "$config"
  verify_digest "$config" "$config_digest" || die "config digest mismatch"
  [[ "$(jq -r '.os' "$config")" == "linux" && "$(jq -r '.architecture' "$config")" == "amd64" ]] \
    || die "the pinned image is not linux/amd64"

  local -a layer_lines
  mapfile -t layer_lines < <(jq -r '.layers[] | "\(.digest) \(.size)"' "$manifest")
  (( ${#layer_lines[@]} > 0 )) || die "manifest has no layers"

  local line digest size blob
  for line in "${layer_lines[@]}"; do
    read -r digest size <<<"$line"
    blob="${BUILD_TMP}/layer-${digest#sha256:}.tar.gz"
    log "fetching layer ${digest}"
    curl_get "${REGISTRY}/${REPOSITORY}/blobs/${digest}" "$blob"
    [[ "$(stat -c %s "$blob")" == "$size" ]] || die "layer size mismatch: ${digest}"
    verify_digest "$blob" "$digest" || die "layer digest mismatch: ${digest}"
    apply_layer "$blob" "$rootfs"
    rm -f -- "$blob"
  done

  # The layer's "./" entry can carry mode 0700, which would make / unreadable to non-root users
  # once the archive is imported into WSL. The root of a Linux filesystem is 0755.
  chmod 0755 "$rootfs"

  grep -qx 'ID=ubuntu' "${rootfs}/etc/os-release" || die "rootfs is not Ubuntu"
  grep -qx 'VERSION_CODENAME=resolute' "${rootfs}/etc/os-release" || die "rootfs is not Ubuntu 26.04 (resolute)"

  jq -n \
    --arg build_id "$build_id" \
    --arg version "${build_id%%-*}" \
    --arg base_image "docker.io/${REPOSITORY}" \
    --arg manifest_digest "$MANIFEST_DIGEST" \
    --arg config_digest "$config_digest" \
    --arg fetched_at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --argjson layers "$(jq '[.layers[] | {digest, size}]' "$manifest")" \
    '{build_id: $build_id, version: $version, base_image: $base_image,
      manifest_digest: $manifest_digest, config_digest: $config_digest,
      layers: $layers, fetched_at: $fetched_at}' > "${build_dir}/base-metadata.json"

  BUILD_DIR_CREATED=""
  log "rootfs written to ${rootfs}"
  log "metadata written to ${build_dir}/base-metadata.json"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
