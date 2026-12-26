#!/usr/bin/env bats
# Tests for scripts/list-docker-candidate.sh. curl, dpkg-deb, and syft are stubs.

CANDIDATE_SH="${BATS_TEST_DIRNAME}/../scripts/list-docker-candidate.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  export TEST_ROOT
  mkdir "${TEST_ROOT}/bin"
  printf 'deb' > "${TEST_ROOT}/deb"
  SHA="$(sha256sum "${TEST_ROOT}/deb" | cut -d' ' -f1)"
  for e in docker-ce=5:29.9.0-1 docker-ce=5:29.11.0-1 docker-ce=5:30.0.0-1 docker-ce-cli=5:29.11.0-1 docker-ce-cli=5:30.0.0-1 \
    containerd.io=2.4.3-1 containerd.io=2.10.0-1 docker-buildx-plugin=0.39.1-1 docker-compose-plugin=5.8.1-1; do
    printf 'Package: %s\nVersion: %s\nFilename: dists/resolute/pool/%s.deb\nSHA256: %s\n\n' "${e%%=*}" "${e#*=}" "${e%%=*}" "$SHA"
  done > "${TEST_ROOT}/index"
  cat > "${TEST_ROOT}/bin/curl" <<'STUB'
#!/usr/bin/env bash
while [ $# -gt 1 ]; do [ "$1" != --output ] || out="$2"; shift; done
echo "$1" >> "${TEST_ROOT}/urls"
case "$1" in */Packages) cp "${TEST_ROOT}/index" "$out" ;; *) cp "${TEST_ROOT}/deb" "$out" ;; esac
STUB
  printf '#!/bin/sh\nexit 0\n' > "${TEST_ROOT}/bin/dpkg-deb"
  cat > "${TEST_ROOT}/bin/syft" <<'STUB'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in spdx-json=*) out="${a#*=}" ;; esac; done
echo '{"packages": [{"name": "stdlib", "versionInfo": "go1.28.0", "externalRefs": [{"referenceLocator": "pkg:golang/stdlib@1.28.0"}]}]}' > "$out"
STUB
  chmod +x "${TEST_ROOT}"/bin/*
  export PATH="${TEST_ROOT}/bin:${PATH}"
  jq -n '{debs: ([{name: "openssl", version: "3", source: "openssl", source_version: "3"}]
      + ({"docker-ce": "5:29.9.0-1", "docker-ce-cli": "5:29.9.0-1", "containerd.io": "2.4.3-1", "docker-buildx-plugin": "0.39.1-1", "docker-compose-plugin": "5.8.1-1"}
         | to_entries | map({name: .key, version: .value, source: .key, source_version: .value}))),
    modules: [("docker-ce", "docker-ce-cli", "containerd.io", "docker-buildx-plugin", "docker-compose-plugin") | {name: "stdlib", version: "1.27.0", package: .}]}' > "${TEST_ROOT}/packages.json"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

versions() {
  jq -c '.debs | map({key: .name, value: .version}) | from_entries | [.openssl, .["docker-ce"], .["docker-ce-cli"], .["containerd.io"]]' <<<"$output"
}

@test "with a major version, docker-ce stays on it and the other packages are the newest" {
  run --separate-stderr bash "$CANDIDATE_SH" "${TEST_ROOT}/packages.json" 29
  [ "$status" -eq 0 ]
  [ "$(versions)" = '["3","5:29.11.0-1","5:29.11.0-1","2.10.0-1"]' ]
}

@test "without a major version, everything is the newest" {
  run --separate-stderr bash "$CANDIDATE_SH" "${TEST_ROOT}/packages.json"
  [ "$status" -eq 0 ]
  [ "$(versions)" = '["3","5:30.0.0-1","5:30.0.0-1","2.10.0-1"]' ]
}

@test "only changed packages are downloaded, and their modules replaced" {
  run --separate-stderr bash "$CANDIDATE_SH" "${TEST_ROOT}/packages.json" 29
  [ "$(grep -c '\.deb$' "${TEST_ROOT}/urls")" -eq 3 ]
  jq -e '[.modules[] | select(.name == "stdlib") | {key: .package, value: .version}] | from_entries
    | .["docker-ce"] == "1.28.0" and .["containerd.io"] == "1.28.0" and .["docker-buildx-plugin"] == "1.27.0"' <<<"$output"
  jq -e '.modules | index({name: "github.com/docker/cli", version: "29.11.0+incompatible", package: "docker-ce-cli"})' <<<"$output"
}

@test "a wrong checksum, a missing package, or a missing major version is an error" {
  printf 'other' > "${TEST_ROOT}/deb"
  run bash "$CANDIDATE_SH" "${TEST_ROOT}/packages.json" 29
  [ "$status" -ne 0 ]
  [[ "$output" == *"SHA-256 mismatch"* ]]
  run bash "$CANDIDATE_SH" "${TEST_ROOT}/packages.json" 31
  [ "$status" -ne 0 ]
  sed -i 's/^Package: docker-buildx-plugin/Package: x/' "${TEST_ROOT}/index"
  run bash "$CANDIDATE_SH" "${TEST_ROOT}/packages.json" 29
  [ "$status" -ne 0 ]
}
