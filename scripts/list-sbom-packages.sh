#!/usr/bin/env bash
# List what the vulnerability check looks up: the Debian packages of an SBOM (SPDX JSON, see
# scripts/package-rootfs.sh), and the Go modules built into the Docker packages.
#
# Usage: list-sbom-packages.sh <sbom.spdx.json>
#   Prints JSON:
#     debs     [{name, version, source, source_version}]
#     modules  [{name, version, package}]  package: the Docker package with the binary
#   An SBOM without Debian packages, or without modules for one of the Docker packages, is an error,
#   so that a change in the SBOM format is not taken for "no vulnerability".
#   Go binaries of other packages are left out: Ubuntu's own data covers those packages.

set -Eeuo pipefail

die() {
  printf 'list-sbom-packages: error: %s\n' "$*" >&2
  exit 1
}

main() {
  [[ $# -eq 1 ]] || die "usage: list-sbom-packages.sh <sbom.spdx.json>"
  jq -e '
    ["docker-ce", "docker-ce-cli", "containerd.io", "docker-buildx-plugin", "docker-compose-plugin"] as $docker
    | def purl($type): [.externalRefs[]?.referenceLocator | select(startswith("pkg:" + $type + "/"))][0];
    # The source package is in the qualifier "upstream" (name, or name@version) when it differs.
    [.packages[] | purl("deb") as $purl | select($purl)
      | (($purl | capture("[?&]upstream=(?<u>[^&]+)").u | @urid) // "") as $up
      | {name, version: .versionInfo,
         source: (if $up == "" then .name else ($up | split("@")[0]) end),
         source_version: (if $up | contains("@") then ($up | split("@")[1]) else .versionInfo end)}
    ] as $debs
    | ([.packages[] | select(purl("deb") and (.name | IN($docker[]))) | {key: .SPDXID, value: .name}] | from_entries) as $ids
    | ([.files[]? | {key: .SPDXID, value: .fileName}] | from_entries) as $files
    | ([.relationships[] | select(.relationshipType == "CONTAINS" and $ids[.spdxElementId] and $files[.relatedSpdxElement])
        | {key: ("/" + ($files[.relatedSpdxElement] | ltrimstr("/"))), value: $ids[.spdxElementId]}] | from_entries) as $owner
    | [.packages[] | select(purl("golang"))
        | $owner[(.sourceInfo // "") | sub("^.*go module information: "; "")] as $package | select($package)
        | {name, version: ((.versionInfo // "") | sub("^(v|go)"; "")), package: $package}
        | select(.version | test("^[0-9]"))
      ]
    # The docker CLI is built without its own module version.
    + [$debs[] | select(.name == "docker-ce-cli")
        | {name: "github.com/docker/cli", package: .name,
           version: ((.version | sub("^[0-9]+:"; "") | sub("-.*$"; "")) + "+incompatible")}]
    | unique as $modules
    | if ($debs | length) == 0 then error("no Debian package")
      elif ($docker - ($debs | map(.name))) != [] then error("a Docker package is missing")
      elif ($docker - ($modules | map(select(.name == "stdlib").package))) != [] then error("no Go modules for a Docker package")
      else {debs: $debs, modules: $modules} end' "$1" || die "could not read the packages of $1"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
