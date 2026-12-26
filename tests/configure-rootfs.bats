#!/usr/bin/env bats
# Tests for scripts/configure-rootfs.sh. Only the file-level helpers and argument checks are
# tested here; the chroot install and mounts are exercised by a real run.

CONFIGURE_SH="${BATS_TEST_DIRNAME}/../scripts/configure-rootfs.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  ROOTFS="${TEST_ROOT}/rootfs"
  mkdir -p "${ROOTFS}/etc" "${ROOTFS}/usr/share/zoneinfo/Asia"
  : > "${ROOTFS}/usr/share/zoneinfo/Asia/Tokyo"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

@test "the package list includes the systemd user-session packages" {
  # --no-install-recommends is used, so these must be listed explicitly.
  run bash -c "source '${CONFIGURE_SH}'; printf '%s\n' \"\${PACKAGES[@]}\""
  [ "$status" -eq 0 ]
  grep -qx 'libpam-systemd' <<<"$output"
  grep -qx 'dbus-user-session' <<<"$output"
}

@test "apt fails on an unreachable repository and leaves out phased updates" {
  run bash -c "source '${CONFIGURE_SH}'; echo \"\${APT_OPTS[*]}\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"APT::Update::Error-Mode=any"* ]]
  [[ "$output" == *"APT::Get::Never-Include-Phased-Updates=true"* ]]
}

@test "write_wsl_conf enables systemd under [boot]" {
  run bash -c "source '${CONFIGURE_SH}'; write_wsl_conf '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ "$(cat "${ROOTFS}/etc/wsl.conf")" = "$(printf '[boot]\nsystemd=true')" ]
}

@test "enable_locales uncomments C.UTF-8 and ja_JP.UTF-8 and leaves others alone" {
  printf '# en_US.UTF-8 UTF-8\n# C.UTF-8 UTF-8\n# ja_JP.UTF-8 UTF-8\n' > "${ROOTFS}/etc/locale.gen"

  run bash -c "source '${CONFIGURE_SH}'; enable_locales '${ROOTFS}'"
  [ "$status" -eq 0 ]
  grep -qx 'C.UTF-8 UTF-8' "${ROOTFS}/etc/locale.gen"
  grep -qx 'ja_JP.UTF-8 UTF-8' "${ROOTFS}/etc/locale.gen"
  grep -qx '# en_US.UTF-8 UTF-8' "${ROOTFS}/etc/locale.gen"
}

@test "enable_locales fails when a required locale is missing from locale.gen" {
  printf '# en_US.UTF-8 UTF-8\n' > "${ROOTFS}/etc/locale.gen"

  run bash -c "source '${CONFIGURE_SH}'; enable_locales '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"C.UTF-8 is not enabled"* ]]
}

@test "set_timezone links /etc/localtime to Asia/Tokyo and writes /etc/timezone" {
  run bash -c "source '${CONFIGURE_SH}'; set_timezone '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ "$(readlink "${ROOTFS}/etc/localtime")" = "/usr/share/zoneinfo/Asia/Tokyo" ]
  [ "$(cat "${ROOTFS}/etc/timezone")" = "Asia/Tokyo" ]
}

@test "clear_machine_id leaves an empty file" {
  echo 0123456789abcdef0123456789abcdef > "${ROOTFS}/etc/machine-id"

  run bash -c "source '${CONFIGURE_SH}'; clear_machine_id '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ -f "${ROOTFS}/etc/machine-id" ]
  [ ! -s "${ROOTFS}/etc/machine-id" ]
}

@test "clean_apt_state removes lists, caches, and tmp contents but keeps the directories" {
  mkdir -p "${ROOTFS}/var/lib/apt/lists/partial" "${ROOTFS}/var/cache/apt/archives/partial" "${ROOTFS}/tmp/x"
  echo list > "${ROOTFS}/var/lib/apt/lists/archive_Packages"
  echo deb > "${ROOTFS}/var/cache/apt/archives/pkg.deb"
  echo tmp > "${ROOTFS}/tmp/x/file"

  run bash -c "source '${CONFIGURE_SH}'; clean_apt_state '${ROOTFS}'"
  [ "$status" -eq 0 ]
  [ ! -e "${ROOTFS}/var/lib/apt/lists/archive_Packages" ]
  [ ! -e "${ROOTFS}/var/cache/apt/archives/pkg.deb" ]
  [ ! -e "${ROOTFS}/tmp/x" ]
  [ -d "${ROOTFS}/var/lib/apt/lists" ]
  [ -d "${ROOTFS}/tmp" ]
}

@test "the script refuses to run without root" {
  [ "$(id -u)" -ne 0 ] || skip "run as a non-root user"
  run bash "$CONFIGURE_SH" "$ROOTFS"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must run as root"* ]]
}
