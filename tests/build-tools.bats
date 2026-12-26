#!/usr/bin/env bats
# Tests for .devcontainer/features/build-tools/install.sh.
# No test touches the network: fake commands are placed first on PATH.

INSTALL_SH="${BATS_TEST_DIRNAME}/../.devcontainer/features/build-tools/install.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  export BUILD_TOOLS_INSTALL_DIR="${TEST_ROOT}/bin"
  export BUILD_TOOLS_BATS_PREFIX="${TEST_ROOT}/lib/bats-core"
  FAKE_BIN="${TEST_ROOT}/fake"
  mkdir -p "$BUILD_TOOLS_INSTALL_DIR" "${BUILD_TOOLS_BATS_PREFIX}/bin" "$FAKE_BIN"

  # Tools already at their pinned versions.
  write_script "${BUILD_TOOLS_INSTALL_DIR}/syft" 'echo "Version:       1.57.2"'
  write_script "${BUILD_TOOLS_INSTALL_DIR}/shellcheck" 'echo "version: 0.12.0"'
  write_script "${BUILD_TOOLS_INSTALL_DIR}/actionlint" 'echo "1.7.12"'
  write_script "${BUILD_TOOLS_INSTALL_DIR}/jq" 'echo "jq-1.8.2"'
  write_script "${BUILD_TOOLS_INSTALL_DIR}/gitleaks" 'echo "8.30.1"'
  write_script "${BUILD_TOOLS_BATS_PREFIX}/bin/bats" 'echo "Bats 1.14.0"'

  # Default fake curl: records the call and fails, so any download is detected.
  write_script "${FAKE_BIN}/curl" "echo called >> '${TEST_ROOT}/curl.log'; exit 99"

  export PATH="${FAKE_BIN}:${PATH}"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

# write_script <path> <body>: create an executable shell script.
write_script() {
  printf '#!/bin/sh\n%s\n' "$2" > "$1"
  chmod +x "$1"
}

@test "pinned versions already installed: nothing is downloaded and bats is linked" {
  run bash "$INSTALL_SH"

  [ "$status" -eq 0 ]
  [[ "$output" == *"syft 1.57.2 is already installed"* ]]
  [[ "$output" == *"shellcheck 0.12.0 is already installed"* ]]
  [[ "$output" == *"actionlint 1.7.12 is already installed"* ]]
  [[ "$output" == *"jq 1.8.2 is already installed"* ]]
  [[ "$output" == *"gitleaks 8.30.1 is already installed"* ]]
  [[ "$output" == *"bats 1.14.0 is already installed"* ]]
  [ ! -e "${TEST_ROOT}/curl.log" ]
  [ -L "${BUILD_TOOLS_INSTALL_DIR}/bats" ]
}

@test "SHA-256 mismatch: nothing is installed" {
  rm -f "${BUILD_TOOLS_INSTALL_DIR}/syft"
  # Replace the curl fake: it writes content that cannot match the pinned SHA-256.
  write_script "${FAKE_BIN}/curl" '
out=""
while [ $# -gt 0 ]; do
  case "$1" in --output) out="$2"; shift 2 ;; *) shift ;; esac
done
printf "not the pinned archive" > "$out"'

  run bash "$INSTALL_SH"

  [ "$status" -eq 1 ]
  [[ "$output" == *"SHA-256 mismatch for syft"* ]]
  [ ! -e "${BUILD_TOOLS_INSTALL_DIR}/syft" ]
}

@test "jq SHA-256 mismatch: nothing is installed" {
  rm -f "${BUILD_TOOLS_INSTALL_DIR}/jq"
  # The binary is not an archive, so the fake curl writes the file directly.
  write_script "${FAKE_BIN}/curl" '
out=""
while [ $# -gt 0 ]; do
  case "$1" in --output) out="$2"; shift 2 ;; *) shift ;; esac
done
printf "not the pinned binary" > "$out"'

  run bash "$INSTALL_SH"

  [ "$status" -eq 1 ]
  [[ "$output" == *"SHA-256 mismatch for jq"* ]]
  [ ! -e "${BUILD_TOOLS_INSTALL_DIR}/jq" ]
}

@test "bats commit mismatch: nothing is installed and no link is created" {
  rm -f "${BUILD_TOOLS_BATS_PREFIX}/bin/bats" "${BUILD_TOOLS_INSTALL_DIR}/bats"
  # Fake git: every command succeeds, but rev-parse reports a different commit.
  write_script "${FAKE_BIN}/git" 'case "$*" in *rev-parse*) echo 0000000000000000000000000000000000000000 ;; esac; exit 0'

  run bash "$INSTALL_SH"

  [ "$status" -eq 1 ]
  [[ "$output" == *"bats commit mismatch"* ]]
  [ ! -e "${BUILD_TOOLS_BATS_PREFIX}/bin/bats" ]
  [ ! -e "${BUILD_TOOLS_INSTALL_DIR}/bats" ]
}

@test "unsupported architecture: fails with a clear message" {
  write_script "${FAKE_BIN}/uname" 'case "$1" in -s) echo Linux ;; -m) echo aarch64 ;; esac'

  run bash "$INSTALL_SH"

  [ "$status" -eq 1 ]
  [[ "$output" == *"unsupported architecture: aarch64"* ]]
  [ ! -e "${TEST_ROOT}/curl.log" ]
}

@test "Trivy is installed only when it is asked for" {
  run bash "$INSTALL_SH"
  [ "$status" -eq 0 ]
  [[ "$output" != *"trivy"* ]]
  write_script "${BUILD_TOOLS_INSTALL_DIR}/trivy" 'echo "Version: 0.77.0"'
  BUILD_TOOLS_TRIVY=1 run bash "$INSTALL_SH"
  [ "$status" -eq 0 ]
  [[ "$output" == *"trivy 0.77.0 is already installed"* ]]
}
