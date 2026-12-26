#!/usr/bin/env bats
# Tests for scripts/list-sbom-packages.sh.

LIST_SH="${BATS_TEST_DIRNAME}/../scripts/list-sbom-packages.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  SBOM="${TEST_ROOT}/sbom.json"
  # Two Ubuntu packages, the five Docker packages with one binary each, and a Go binary that belongs
  # to no Docker package.
  jq -n '
    def deb($name; $version; $q): {name: $name, SPDXID: "deb-\($name)", versionInfo: $version,
      externalRefs: [{referenceLocator: "pkg:deb/ubuntu/\($name)@x?arch=amd64&distro=ubuntu-26.04\($q)"}]};
    def go($name; $version; $path): {name: $name, SPDXID: "go-\($name)-\($path)", versionInfo: $version,
      sourceInfo: "acquired package info from go module information: /\($path)",
      externalRefs: [{referenceLocator: "pkg:golang/\($name)@x"}]};
    ["docker-ce", "docker-ce-cli", "containerd.io", "docker-buildx-plugin", "docker-compose-plugin"] as $docker
    | {packages: ([deb("libssl3t64"; "3.5.5-1"; "&upstream=openssl"), deb("bsdutils"; "1:2.41-3"; "&upstream=util-linux%402.41-3"),
         ($docker[] | deb(.; "5:29.10.2-1~u"; ""), go("stdlib"; "go1.27.5"; "usr/bin/\(.)")),
         go("golang.org/x/net"; "v0.55.0"; "usr/bin/containerd.io"), go("own"; "UNKNOWN"; "usr/bin/docker-ce"),
         go("golang.org/x/other"; "v1.0.0"; "usr/bin/pebble")]),
       files: [($docker[], "pebble") | {SPDXID: "file-\(.)", fileName: "usr/bin/\(.)"}],
       relationships: [$docker[] | {spdxElementId: "deb-\(.)", relatedSpdxElement: "file-\(.)", relationshipType: "CONTAINS"}]}' > "$SBOM"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

@test "the source packages and their versions are read" {
  run bash "$LIST_SH" "$SBOM"
  [ "$status" -eq 0 ]
  jq -e '[.debs[] | select(.name == "libssl3t64")] == [{name: "libssl3t64", version: "3.5.5-1", source: "openssl", source_version: "3.5.5-1"}]' <<<"$output"
  jq -e '[.debs[] | select(.name == "bsdutils")] == [{name: "bsdutils", version: "1:2.41-3", source: "util-linux", source_version: "2.41-3"}]' <<<"$output"
}

@test "Go modules are listed by Docker package, without those of other binaries" {
  run bash "$LIST_SH" "$SBOM"
  [ "$status" -eq 0 ]
  jq -e '.modules | index({name: "golang.org/x/net", version: "0.55.0", package: "containerd.io"})' <<<"$output"
  jq -e '.modules | index({name: "stdlib", version: "1.27.5", package: "docker-ce"})' <<<"$output"
  jq -e '.modules | index({name: "github.com/docker/cli", version: "29.10.2+incompatible", package: "docker-ce-cli"})' <<<"$output"
  jq -e '[.modules[].name] | (index("golang.org/x/other") or index("own")) | not' <<<"$output"
}

@test "an SBOM without packages, a Docker package, or its modules is an error" {
  for change in '.packages = []' 'del(.packages[] | select(.name == "docker-ce"))' '.files = []' \
    'del(.packages[] | select(.sourceInfo // "" | endswith("docker-buildx-plugin")))'; do
    jq "$change" "$SBOM" > "${TEST_ROOT}/bad"
    run bash "$LIST_SH" "${TEST_ROOT}/bad"
    [ "$status" -ne 0 ]
  done
}
