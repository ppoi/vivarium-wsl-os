#!/usr/bin/env bats
# Tests for scripts/configure-git-credential.sh and the wrapper it installs. The wrapper is run
# against a fake Windows drive (VIVARIUM_WIN_ROOT) with fake git-credential-manager.exe scripts,
# so no real GCM or interop is needed. A real run is checked by scripts/verify-rootfs.sh.

CONF_SH="${BATS_TEST_DIRNAME}/../scripts/configure-git-credential.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  ROOTFS="${TEST_ROOT}/rootfs"
  WIN="${TEST_ROOT}/win"
  mkdir -p "${ROOTFS}/etc"
  WRAPPER="${ROOTFS}/usr/local/bin/git-credential-wingcm"
  UCRT="${WIN}/Program Files/Git/ucrt64/bin/git-credential-manager.exe"
  MINGW="${WIN}/Program Files/Git/mingw64/bin/git-credential-manager.exe"
  SOLO="${WIN}/Program Files/Git Credential Manager/git-credential-manager.exe"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

# fake_gcm <path> <label>: prints its label and arguments, and echoes standard input.
fake_gcm() {
  mkdir -p "$(dirname -- "$1")"
  printf '#!/usr/bin/env bash\necho "%s $*"\ncat\n' "$2" > "$1"
  chmod 0755 "$1"
}

install_wrapper() {
  run bash -c "source '${CONF_SH}'; write_wrapper '${ROOTFS}'"
  [ "$status" -eq 0 ]
}

@test "write_wrapper installs the wrapper with mode 0755" {
  install_wrapper
  [ -f "$WRAPPER" ]
  [ "$(stat -c %a "$WRAPPER")" = "755" ]
}

@test "write_gitconfig sets credential.helper = wingcm and is idempotent" {
  run bash -c "source '${CONF_SH}'; write_gitconfig '${ROOTFS}'; write_gitconfig '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ "$(cat "${ROOTFS}/etc/gitconfig")" = $'[credential]\n\thelper = wingcm' ]
}

@test "write_gitconfig refuses an existing /etc/gitconfig with other content" {
  printf '[user]\n\tname = someone\n' > "${ROOTFS}/etc/gitconfig"
  run bash -c "source '${CONF_SH}'; write_gitconfig '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"already has different content"* ]]
}

@test "the wrapper prefers the ucrt64 GCM over mingw64 and the standalone GCM" {
  fake_gcm "$UCRT" ucrt
  fake_gcm "$MINGW" mingw
  fake_gcm "$SOLO" solo
  install_wrapper
  run bash -c "echo | VIVARIUM_WIN_ROOT='${WIN}' '${WRAPPER}' get"
  [ "$status" -eq 0 ]
  [ "$output" = "ucrt get" ]
}

@test "the wrapper falls back to mingw64, then to the standalone GCM" {
  fake_gcm "$MINGW" mingw
  fake_gcm "$SOLO" solo
  install_wrapper
  run bash -c "echo | VIVARIUM_WIN_ROOT='${WIN}' '${WRAPPER}' get"
  [ "$output" = "mingw get" ]

  rm -f "$MINGW"
  run bash -c "echo | VIVARIUM_WIN_ROOT='${WIN}' '${WRAPPER}' get"
  [ "$output" = "solo get" ]
}

@test "VIVARIUM_GCM_PATH is searched first" {
  fake_gcm "$UCRT" ucrt
  fake_gcm "${TEST_ROOT}/custom/gcm.exe" custom
  install_wrapper
  run bash -c "echo | VIVARIUM_WIN_ROOT='${WIN}' VIVARIUM_GCM_PATH='${TEST_ROOT}/custom/gcm.exe' '${WRAPPER}' store"
  [ "$status" -eq 0 ]
  [ "$output" = "custom store" ]
}

@test "the wrapper passes arguments and standard input through unchanged" {
  fake_gcm "$UCRT" ucrt
  install_wrapper
  run bash -c "printf 'protocol=https\nhost=github.com\n' | VIVARIUM_WIN_ROOT='${WIN}' '${WRAPPER}' get"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "ucrt get" ]
  [ "${lines[1]}" = "protocol=https" ]
  [ "${lines[2]}" = "host=github.com" ]
}

@test "the wrapper exits 0 with no stdout and lists the searched paths on stderr when no GCM exists" {
  install_wrapper
  run bash -c "VIVARIUM_WIN_ROOT='${WIN}' VIVARIUM_GCM_PATH='${TEST_ROOT}/none.exe' '${WRAPPER}' get 2>'${TEST_ROOT}/err' </dev/null"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  grep -qF "${TEST_ROOT}/none.exe" "${TEST_ROOT}/err"
  grep -qF "${WIN}/Program Files/Git/ucrt64/bin/git-credential-manager.exe" "${TEST_ROOT}/err"
  grep -qF "${WIN}/Program Files/Git/mingw64/bin/git-credential-manager.exe" "${TEST_ROOT}/err"
  grep -qF "${WIN}/Program Files/Git Credential Manager/git-credential-manager.exe" "${TEST_ROOT}/err"
}

@test "the script refuses to run without root" {
  [ "$(id -u)" -ne 0 ] || skip "run as a non-root user"
  run bash "$CONF_SH" "$ROOTFS"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must run as root"* ]]
}
