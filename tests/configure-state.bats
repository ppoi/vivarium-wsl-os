#!/usr/bin/env bats
# Tests for scripts/configure-state.sh. The owner change needs root or UID 1000, so that test is
# skipped otherwise; the fstab and profile.d helpers are tested offline. A real run is checked by
# scripts/verify-rootfs.sh.

STATE_SH="${BATS_TEST_DIRNAME}/../scripts/configure-state.sh"
WORKSPACES_LINE='LABEL=vivarium-volume /workspaces ext4 defaults,nofail 0 2'

setup() {
  TEST_ROOT="$(mktemp -d)"
  ROOTFS="${TEST_ROOT}/rootfs"
  mkdir -p "${ROOTFS}/etc"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

@test "write_workspaces_dir creates /workspaces with owner 1000:1000 and mode 0755" {
  # chown to 1000:1000 needs root or UID 1000 (CI runs as another UID), so skip otherwise.
  if [ "$(id -u)" -ne 0 ] && [ "$(id -u)" -ne 1000 ]; then
    skip "needs root or UID 1000 to chown"
  fi
  run bash -c "umask 077; source '${STATE_SH}'; write_workspaces_dir '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ -d "${ROOTFS}/workspaces" ]
  [ "$(stat -c %a "${ROOTFS}/workspaces")" = "755" ]
  [ "$(stat -c %u:%g "${ROOTFS}/workspaces")" = "1000:1000" ]
}

@test "the script creates no /devcontainer-state" {
  run bash -c "source '${STATE_SH}'; declare -F write_state_dir"
  [ "$status" -ne 0 ]
  run grep -n 'mkdir.*devcontainer-state' "$STATE_SH"
  [ "$status" -ne 0 ]
}

@test "add_fstab_entry appends the /workspaces line and keeps other lines" {
  printf '# UNCONFIGURED FSTAB FOR BASE SYSTEM\n' > "${ROOTFS}/etc/fstab"

  run bash -c "source '${STATE_SH}'; add_fstab_entry '${ROOTFS}'"
  [ "$status" -eq 0 ]
  grep -qxF "$WORKSPACES_LINE" "${ROOTFS}/etc/fstab"
  grep -qxF '# UNCONFIGURED FSTAB FOR BASE SYSTEM' "${ROOTFS}/etc/fstab"
  run grep -c 'devcontainer-state' "${ROOTFS}/etc/fstab"
  [ "$output" = "0" ]
}

@test "add_fstab_entry creates a missing fstab" {
  run bash -c "source '${STATE_SH}'; add_fstab_entry '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ "$(cat "${ROOTFS}/etc/fstab")" = "$WORKSPACES_LINE" ]
}

@test "add_fstab_entry is idempotent" {
  run bash -c "source '${STATE_SH}'; add_fstab_entry '${ROOTFS}'; add_fstab_entry '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ "$(grep -c ' /workspaces ' "${ROOTFS}/etc/fstab")" -eq 1 ]
}

@test "add_fstab_entry refuses a different entry for /workspaces" {
  printf '/dev/sdb1 /workspaces ext4 defaults 0 2\n' > "${ROOTFS}/etc/fstab"

  run bash -c "source '${STATE_SH}'; add_fstab_entry '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"already has a different entry"* ]]
}

@test "add_fstab_entry ignores a commented-out line for /workspaces" {
  printf '# LABEL=other /workspaces ext4 defaults 0 2\n' > "${ROOTFS}/etc/fstab"

  run bash -c "source '${STATE_SH}'; add_fstab_entry '${ROOTFS}'"
  [ "$status" -eq 0 ]
  grep -qxF "$WORKSPACES_LINE" "${ROOTFS}/etc/fstab"
}

@test "write_profile_env points the state source at the workspace VHDX" {
  run bash -c "source '${STATE_SH}'; write_profile_env '${ROOTFS}'"
  [ "$status" -eq 0 ]
  local f="${ROOTFS}/etc/profile.d/devcontainer-state.sh"
  grep -qx 'export DEVCONTAINER_STATE_SOURCE=/workspaces/.devcontainer-state' "$f"
  grep -qx 'export DEVCONTAINER_STATE_TYPE=bind' "$f"
  [ "$(stat -c %a "$f")" = "644" ]
}

# load_user_env <shell> <command>: write the profile script, point it at the test's env file, load it
# in a clean environment with <shell>, and run <command>.
load_user_env() {
  bash -c "source '${STATE_SH}'; write_user_env_profile '${ROOTFS}'"
  sed -i "s|^_vivarium_env_file=.*|_vivarium_env_file='${TEST_ROOT}/env'|" "${ROOTFS}/etc/profile.d/vivarium-user-env.sh"
  run env -i PATH="$PATH" "$1" -c ". '${ROOTFS}/etc/profile.d/vivarium-user-env.sh'; $2"
}

@test "write_user_env_profile installs a profile script that reads /workspaces/.vivarium/env" {
  run bash -c "umask 077; source '${STATE_SH}'; write_user_env_profile '${ROOTFS}'"
  [ "$status" -eq 0 ]
  local f="${ROOTFS}/etc/profile.d/vivarium-user-env.sh"
  grep -qx '_vivarium_env_file=/workspaces/.vivarium/env' "$f"
  [ "$(stat -c %a "$f")" = "644" ]
}

@test "the user env profile exports NAME=value lines literally, in sh and bash" {
  cat > "${TEST_ROOT}/env" <<'EOF'
# comment
  # indented comment

V_PLAIN=abc=def#1
  export V_EXPORTED=yes
V_DOUBLE="two words "
V_SINGLE='single'
V_LITERAL=$HOME `id` $(id) \n
V_EMPTY=
V_LONE="
EOF
  printf 'V_TRAILING=value  \nV_CRLF=windows\r\nV_LAST=no newline' >> "${TEST_ROOT}/env"
  cat > "${TEST_ROOT}/expected" <<'EOF'
V_CRLF=windows|
V_DOUBLE=two words |
V_EMPTY=|
V_EXPORTED=yes|
V_LAST=no newline|
V_LITERAL=$HOME `id` $(id) \n|
V_LONE="|
V_PLAIN=abc=def#1|
V_SINGLE=single|
V_TRAILING=value|
EOF
  local sh
  for sh in sh bash; do
    load_user_env "$sh" "env | grep '^V_' | LC_ALL=C sort | sed 's/\$/|/'"
    [ "$status" -eq 0 ]
    diff "${TEST_ROOT}/expected" - <<<"$output"
  done
}

@test "the user env profile skips malformed lines without printing them and leaves no variables behind" {
  printf 'secret-no-equals\nBAD-NAME=secret\n1X=secret\n=secret\nA B=secret\nGOOD=1\n' > "${TEST_ROOT}/env"
  local sh n
  for sh in sh bash; do
    load_user_env "$sh" 'echo "GOOD=$GOOD"; set | grep -c "^_vivarium_env" || true'
    [ "$status" -eq 0 ]
    for n in 1 2 3 4 5; do
      [[ "$output" == *"line ${n} is not NAME=value"* ]] || return 1
    done
    [[ "$output" != *"secret"* ]] || return 1
    [ "${lines[-2]}" = "GOOD=1" ]
    [ "${lines[-1]}" = "0" ]
  done
}

@test "the user env profile does nothing when the file is missing" {
  local sh
  for sh in sh bash; do
    load_user_env "$sh" 'echo ok'
    [ "$status" -eq 0 ]
    [ "$output" = "ok" ]
  done
}

@test "the script refuses to run without root" {
  [ "$(id -u)" -ne 0 ] || skip "run as a non-root user"
  run bash "$STATE_SH" "$ROOTFS"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must run as root"* ]]
}
