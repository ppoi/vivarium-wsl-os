#!/usr/bin/env bats
# Tests for scripts/install-docker.sh. Repository access and chroot installs need the network
# and root, so they are covered by a real run; here the key check and unit enabling are tested.

INSTALL_SH="${BATS_TEST_DIRNAME}/../scripts/install-docker.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  ROOTFS="${TEST_ROOT}/rootfs"
  mkdir -p "${ROOTFS}/usr/lib/systemd/system"
  printf '[Unit]\nDescription=Docker\n[Install]\nWantedBy=multi-user.target\n' \
    > "${ROOTFS}/usr/lib/systemd/system/docker.service"
  printf '[Unit]\nDescription=Docker socket\n[Install]\nWantedBy=sockets.target\n' \
    > "${ROOTFS}/usr/lib/systemd/system/docker.socket"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

@test "enable_units creates the WantedBy links once and leaves existing links alone" {
  run bash -c "source '${INSTALL_SH}'; enable_units '${ROOTFS}'; enable_units '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ "$(readlink "${ROOTFS}/etc/systemd/system/multi-user.target.wants/docker.service")" = "/usr/lib/systemd/system/docker.service" ]
  [ "$(readlink "${ROOTFS}/etc/systemd/system/sockets.target.wants/docker.socket")" = "/usr/lib/systemd/system/docker.socket" ]
}

@test "enable_units fails when a docker unit file is missing" {
  rm -f "${ROOTFS}/usr/lib/systemd/system/docker.socket"

  run bash -c "source '${INSTALL_SH}'; enable_units '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"unit file missing: docker.socket"* ]]
}

@test "verify_key rejects a file that is not the pinned Docker key" {
  printf 'not a key\n' > "${TEST_ROOT}/fake.asc"

  run bash -c "source '${INSTALL_SH}'; verify_key '${TEST_ROOT}/fake.asc'"
  [ "$status" -ne 0 ]
}

@test "docker_major ignores the epoch" {
  run bash -c "source '${INSTALL_SH}'; docker_major '5:29.10.2-1~ubuntu.26.04~resolute'; docker_major '30.0.0-1'"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf '29\n30')" ]
}

@test "select_docker_version picks the newest version of the major, not the newest overall" {
  printf '5:29.9.3-1~u\n5:30.0.0-1~u\n5:29.10.2-1~u\n5:29.10.1-1~u\n5:28.5.0-1~u\n' > "${TEST_ROOT}/versions"

  run bash -c "source '${INSTALL_SH}'; select_docker_version 29 < '${TEST_ROOT}/versions'"
  [ "$status" -eq 0 ]
  [ "$output" = "5:29.10.2-1~u" ]
}

@test "select_docker_version fails when the major is not in the repository" {
  printf '5:29.10.2-1~u\n' > "${TEST_ROOT}/versions"

  # 2 must not match 29.
  for major in 28 2; do
    run bash -c "source '${INSTALL_SH}'; select_docker_version ${major} < '${TEST_ROOT}/versions'"
    [ "$status" -ne 0 ]
    [ -z "$output" ]
  done
}

@test "parse_policy prints package, installed, and candidate" {
  cat > "${TEST_ROOT}/policy" <<'POLICY'
gpgv:
  Installed: 2.4.8-4ubuntu3.1
  Candidate: 2.4.8-4ubuntu3.2
  Version table:
     2.4.8-4ubuntu3.2 500 (phased 50%)
        500 http://archive.ubuntu.com/ubuntu resolute-updates/main amd64 Packages
 *** 2.4.8-4ubuntu3.1 100
        100 /var/lib/dpkg/status
libstdc++6:
  Installed: 16-1
  Candidate: 16-1
  Version table:
 *** 16-1 500
POLICY

  run bash -c "source '${INSTALL_SH}'; parse_policy < '${TEST_ROOT}/policy'"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'gpgv 2.4.8-4ubuntu3.1 2.4.8-4ubuntu3.2\nlibstdc++6 16-1 16-1')" ]
}

@test "parse_simulation prints only the packages to install" {
  printf 'Reading package lists...\n  gpgv tar\nInst gpgv [1] (2 Ubuntu:26.04 [amd64])\nConf gpgv (2 Ubuntu:26.04 [amd64])\n' \
    > "${TEST_ROOT}/sim"

  run bash -c "source '${INSTALL_SH}'; parse_simulation < '${TEST_ROOT}/sim'"
  [ "$status" -eq 0 ]
  [ "$output" = "gpgv" ]
}

@test "classify_updates passes and prints nothing when everything is up to date" {
  printf 'tar 1 1\ndocker-ce 5:29.1-1 5:29.1-1\n' > "${TEST_ROOT}/policy"
  : > "${TEST_ROOT}/phased"

  run bash -c "source '${INSTALL_SH}'; classify_updates '${TEST_ROOT}/policy' '${TEST_ROOT}/phased'"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "classify_updates reports held and phased packages separately and passes" {
  printf 'gpgv 1 2\ndocker-ce 5:29.1-1 5:30.0-1\ndocker-ce-cli 5:29.1-1 5:30.0-1\n' > "${TEST_ROOT}/policy"
  printf 'gpgv\n' > "${TEST_ROOT}/phased"

  run bash -c "source '${INSTALL_SH}'; classify_updates '${TEST_ROOT}/policy' '${TEST_ROOT}/phased' 29"
  [ "$status" -eq 0 ]
  [[ "$output" == *"deferred (Ubuntu phased update): gpgv 1 -> 2"* ]]
  [[ "$output" == *"held (docker-ce major 29): docker-ce 5:29.1-1 -> 5:30.0-1"* ]]
  [[ "$output" == *"held (docker-ce major 29): docker-ce-cli 5:29.1-1 -> 5:30.0-1"* ]]
}

@test "classify_updates fails for an update left without a reason" {
  : > "${TEST_ROOT}/phased"

  printf 'tar 1 2\n' > "${TEST_ROOT}/policy"
  run bash -c "source '${INSTALL_SH}'; classify_updates '${TEST_ROOT}/policy' '${TEST_ROOT}/phased' 29"
  [ "$status" -ne 0 ]
  [[ "$output" == *"NOT UPDATED: tar 1 -> 2"* ]]

  # docker-ce without a requested major, and a newer version within the requested major.
  printf 'docker-ce 5:29.1-1 5:30.0-1\n' > "${TEST_ROOT}/policy"
  run bash -c "source '${INSTALL_SH}'; classify_updates '${TEST_ROOT}/policy' '${TEST_ROOT}/phased'"
  [ "$status" -ne 0 ]
  printf 'docker-ce 5:29.1-1 5:29.2-1\n' > "${TEST_ROOT}/policy"
  run bash -c "source '${INSTALL_SH}'; classify_updates '${TEST_ROOT}/policy' '${TEST_ROOT}/phased' 29"
  [ "$status" -ne 0 ]
}

@test "the script rejects an invalid docker-ce major" {
  for major in v29 29.1 0 '29; id'; do
    run bash "$INSTALL_SH" "$ROOTFS" "$major"
    [ "$status" -eq 1 ]
    [[ "$output" == *"invalid docker-ce major"* ]]
  done
}

@test "the script refuses to run without root" {
  [ "$(id -u)" -ne 0 ] || skip "run as a non-root user"
  run bash "$INSTALL_SH" "$ROOTFS"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must run as root"* ]]
}
