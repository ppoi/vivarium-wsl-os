#!/usr/bin/env bash
# Package a configured rootfs into the release artifacts (requirements FR-08, FR-09, FR-10):
#   vivarium-wsl-<version>-ubuntu-26.04-amd64.tar.gz      (gzip -n -6)
#   vivarium-wsl-<version>-ubuntu-26.04-amd64.tar.gz.sha256
#   vivarium-wsl-<version>-ubuntu-26.04-amd64.spdx.json   (Syft 1.57.2, SPDX JSON)
#   build-metadata.json
# and writes /etc/vivarium-release into the rootfs before packing.
#
# Usage: package-rootfs.sh <build directory>
#   The build directory is one produced by scripts/fetch-base-rootfs.sh (it holds rootfs/ and
#   base-metadata.json). Outputs are written into the same directory.
#
# Must run as root (the rootfs is owned by root). The archive is size-checked against
# SIZE_LIMIT_BYTES (NFR-05).

set -Eeuo pipefail

SIZE_LIMIT_BYTES=300000000
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

log() {
  printf '[package-rootfs] %s\n' "$*"
}

die() {
  printf '[package-rootfs] error: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

# write_release_file <rootfs> <version> <build id> <commit> <base manifest digest> <built at>
write_release_file() {
  local root="$1"
  {
    printf 'VERSION=%s\n' "$2"
    printf 'BUILD_ID=%s\n' "$3"
    printf 'COMMIT=%s\n' "$4"
    printf 'BASE_MANIFEST_DIGEST=%s\n' "$5"
    printf 'BUILT_AT=%s\n' "$6"
  } > "${root}/etc/vivarium-release"
  chmod 0644 "${root}/etc/vivarium-release"
}

# pack_rootfs <rootfs> <archive>: deterministic member order, numeric owners, gzip -n -6.
pack_rootfs() {
  local root="$1" archive="$2"
  tar --numeric-owner --sort=name -C "$root" -cf - . | gzip -n -6 > "$archive"
}

# write_checksum <archive>: "<sha256>  <name>" next to the archive, named <archive>.sha256.
write_checksum() {
  local archive="$1" dir name
  dir="$(dirname -- "$archive")"
  name="$(basename -- "$archive")"
  (cd "$dir" && sha256sum -- "$name" > "${name}.sha256")
}

# check_size_limit <bytes>: fail above the limit.
check_size_limit() {
  [[ "$1" -le "$SIZE_LIMIT_BYTES" ]] || die "archive is ${1} bytes, over the ${SIZE_LIMIT_BYTES}-byte limit (NFR-05)"
}

main() {
  [[ $# -eq 1 ]] || die "usage: package-rootfs.sh <build directory>"
  local build="${1%/}"
  [[ -d "$build/rootfs" && -f "$build/base-metadata.json" ]] || die "not a build directory: ${build}"
  [[ "$(id -u)" -eq 0 ]] || die "must run as root"
  for cmd in tar gzip sha256sum jq syft git stat date; do
    require_cmd "$cmd"
  done

  local root="${build}/rootfs"
  local build_id version base_digest config_digest commit dirty built_at
  build_id="$(jq -r '.build_id' "${build}/base-metadata.json")"
  version="$(jq -r '.version' "${build}/base-metadata.json")"
  base_digest="$(jq -r '.manifest_digest' "${build}/base-metadata.json")"
  config_digest="$(jq -r '.config_digest' "${build}/base-metadata.json")"
  [[ "$build_id" == "$(basename -- "$build")" ]] || die "build id does not match the directory name"

  commit="$(git -C "$REPO_ROOT" rev-parse HEAD)"
  if [[ -n "$(git -C "$REPO_ROOT" status --porcelain)" ]]; then dirty=true; else dirty=false; fi
  built_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

  write_release_file "$root" "$version" "$build_id" "$commit" "$base_digest" "$built_at"

  local stem="vivarium-wsl-${version}-ubuntu-26.04-amd64"
  local archive="${build}/${stem}.tar.gz"
  log "packing ${stem}.tar.gz"
  pack_rootfs "$root" "$archive"
  write_checksum "$archive"

  log "generating SBOM (SPDX JSON)"
  SYFT_CHECK_FOR_APP_UPDATE=false syft "dir:${root}" -o "spdx-json=${build}/${stem}.spdx.json" >/dev/null 2>&1 \
    || die "syft failed"

  local archive_bytes packages_dpkg packages_sbom spdx_version syft_version
  archive_bytes="$(stat -c %s "$archive")"
  check_size_limit "$archive_bytes"
  # The SBOM also lists Go modules found inside binaries (purl pkg:golang); the dpkg-installed
  # set must match the SBOM's deb packages exactly.
  packages_dpkg="$(awk '/^Package: /{p=$2} /^Status: .* installed$/{print p}' "${root}/var/lib/dpkg/status" | sort -u | wc -l)"
  packages_sbom="$(jq '[.packages[] | select(any(.externalRefs[]?; .referenceLocator | startswith("pkg:deb/")))] | length' "${build}/${stem}.spdx.json")"
  packages_sbom_total="$(jq '.packages | length' "${build}/${stem}.spdx.json")"
  [[ "$packages_dpkg" == "$packages_sbom" ]] \
    || die "SBOM deb packages (${packages_sbom}) do not match dpkg installed packages (${packages_dpkg})"
  spdx_version="$(jq -r '.spdxVersion' "${build}/${stem}.spdx.json")"
  syft_version="$(syft version 2>/dev/null | awk '/^Version:/ {print $2; exit}')"

  jq -n \
    --arg version "$version" \
    --arg build_id "$build_id" \
    --arg commit "$commit" \
    --argjson dirty "$dirty" \
    --arg built_at "$built_at" \
    --arg base_manifest "$base_digest" \
    --arg base_config "$config_digest" \
    --arg archive "$(basename -- "$archive")" \
    --arg archive_sha256 "$(cut -d' ' -f1 "${archive}.sha256")" \
    --argjson archive_bytes "$archive_bytes" \
    --arg sbom "${stem}.spdx.json" \
    --arg spdx_version "$spdx_version" \
    --arg syft_version "$syft_version" \
    --argjson packages_dpkg "$packages_dpkg" \
    --argjson packages_sbom "$packages_sbom" \
    --argjson packages_sbom_total "$packages_sbom_total" \
    '{version: $version, build_id: $build_id, commit: $commit, dirty: $dirty, built_at: $built_at,
      base: {manifest_digest: $base_manifest, config_digest: $base_config},
      archive: {name: $archive, sha256: $archive_sha256, bytes: $archive_bytes},
      sbom: {name: $sbom, format: $spdx_version, generator: ("syft " + $syft_version)},
      packages: {dpkg_installed: $packages_dpkg, sbom_deb: $packages_sbom, sbom_total: $packages_sbom_total}}' \
    > "${build}/build-metadata.json"

  log "archive: ${archive_bytes} bytes (limit ${SIZE_LIMIT_BYTES})"
  log "packages: dpkg ${packages_dpkg}, SBOM ${packages_sbom}"
  log "outputs written to ${build}"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
