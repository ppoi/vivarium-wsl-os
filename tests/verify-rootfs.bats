#!/usr/bin/env bats
# Tests for scripts/verify-rootfs.sh. The chroot checks and extraction need a packaged build and
# root, so they are covered by a real run; here the file-level checks and the secret scan are
# tested offline. The secret-scan tests need gitleaks on PATH (installed by build-tools).

VERIFY_SH="${BATS_TEST_DIRNAME}/../scripts/verify-rootfs.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
  ROOTFS="${TEST_ROOT}/rootfs"
  mkdir -p "${ROOTFS}/etc/sudoers.d"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

@test "check_sudoers_file accepts the exact rule with mode 0440 and rejects a wrong mode" {
  printf 'vivarium ALL=(ALL) NOPASSWD:ALL\n' > "${ROOTFS}/etc/sudoers.d/vivarium"
  chmod 0440 "${ROOTFS}/etc/sudoers.d/vivarium"
  run bash -c "source '${VERIFY_SH}'; check_sudoers_file '${ROOTFS}'"
  [ "$status" -eq 0 ]

  chmod 0644 "${ROOTFS}/etc/sudoers.d/vivarium"
  run bash -c "source '${VERIFY_SH}'; check_sudoers_file '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"mode is not 0440"* ]]
}

@test "check_wsl_conf requires systemd and the vivarium default user" {
  printf '[boot]\nsystemd=true\n\n[user]\ndefault=vivarium\n' > "${ROOTFS}/etc/wsl.conf"
  run bash -c "source '${VERIFY_SH}'; check_wsl_conf '${ROOTFS}'"
  [ "$status" -eq 0 ]

  printf '[boot]\nsystemd=true\n' > "${ROOTFS}/etc/wsl.conf"
  run bash -c "source '${VERIFY_SH}'; check_wsl_conf '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"no [user] section"* ]]
}

@test "check_machine_id_empty passes only for an empty file" {
  : > "${ROOTFS}/etc/machine-id"
  run bash -c "source '${VERIFY_SH}'; check_machine_id_empty '${ROOTFS}'"
  [ "$status" -eq 0 ]

  echo 0123 > "${ROOTFS}/etc/machine-id"
  run bash -c "source '${VERIFY_SH}'; check_machine_id_empty '${ROOTFS}'"
  [ "$status" -ne 0 ]
}

@test "check_release_file compares BUILD_ID and VERSION" {
  printf 'VERSION=0.1.0\nBUILD_ID=0.1.0-20261207T120000Z\n' > "${ROOTFS}/etc/vivarium-release"
  run bash -c "source '${VERIFY_SH}'; check_release_file '${ROOTFS}' 0.1.0-20261207T120000Z 0.1.0"
  [ "$status" -eq 0 ]

  run bash -c "source '${VERIFY_SH}'; check_release_file '${ROOTFS}' 0.1.0-20261208T000000Z 0.1.0"
  [ "$status" -ne 0 ]
}

@test "check_no_package_pins rejects apt preferences and dpkg holds" {
  mkdir -p "${ROOTFS}/var/lib/dpkg" "${ROOTFS}/etc/apt/preferences.d"
  printf 'Package: docker-ce\nStatus: install ok installed\n' > "${ROOTFS}/var/lib/dpkg/status"
  run bash -c "source '${VERIFY_SH}'; check_no_package_pins '${ROOTFS}'"
  [ "$status" -eq 0 ]

  echo 'Package: docker-ce' > "${ROOTFS}/etc/apt/preferences.d/docker"
  run bash -c "source '${VERIFY_SH}'; check_no_package_pins '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"/etc/apt/preferences.d/docker"* ]]

  rm "${ROOTFS}/etc/apt/preferences.d/docker"
  printf 'Package: docker-ce\nStatus: hold ok installed\n' > "${ROOTFS}/var/lib/dpkg/status"
  run bash -c "source '${VERIFY_SH}'; check_no_package_pins '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"on hold"* ]]
}

@test "check_session_packages requires both packages installed in dpkg status" {
  mkdir -p "${ROOTFS}/var/lib/dpkg"
  printf 'Package: libpam-systemd\nStatus: install ok installed\n\nPackage: dbus-user-session\nStatus: install ok installed\n' \
    > "${ROOTFS}/var/lib/dpkg/status"
  run bash -c "source '${VERIFY_SH}'; check_session_packages '${ROOTFS}'"
  [ "$status" -eq 0 ]

  printf 'Package: libpam-systemd\nStatus: install ok installed\n' > "${ROOTFS}/var/lib/dpkg/status"
  run bash -c "source '${VERIFY_SH}'; check_session_packages '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"dbus-user-session is not installed"* ]]
}

@test "check_pam_systemd requires pam_systemd in a session config" {
  mkdir -p "${ROOTFS}/etc/pam.d"
  echo 'session optional pam_systemd.so' > "${ROOTFS}/etc/pam.d/common-session"
  run bash -c "source '${VERIFY_SH}'; check_pam_systemd '${ROOTFS}'"
  [ "$status" -eq 0 ]

  rm -f "${ROOTFS}/etc/pam.d/common-session"
  run bash -c "source '${VERIFY_SH}'; check_pam_systemd '${ROOTFS}'"
  [ "$status" -ne 0 ]
}

@test "check_root_mode requires mode 0755 on the rootfs root" {
  chmod 0755 "$ROOTFS"
  run bash -c "source '${VERIFY_SH}'; check_root_mode '${ROOTFS}'"
  [ "$status" -eq 0 ]

  chmod 0700 "$ROOTFS"
  run bash -c "source '${VERIFY_SH}'; check_root_mode '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"expected 755"* ]]
}

@test "check_workspaces_dir requires vivarium owner (1000:1000) and mode 0755" {
  run bash -c "source '${VERIFY_SH}'; check_workspaces_dir '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing"* ]]

  mkdir -p "${ROOTFS}/workspaces"
  chmod 0755 "${ROOTFS}/workspaces"
  if [ "$(id -u)" -eq 0 ] || [ "$(id -u)" -eq 1000 ]; then
    chown 1000:1000 "${ROOTFS}/workspaces"
    run bash -c "source '${VERIFY_SH}'; check_workspaces_dir '${ROOTFS}'"
    [ "$status" -eq 0 ]
  fi

  chmod 0700 "${ROOTFS}/workspaces"
  run bash -c "source '${VERIFY_SH}'; check_workspaces_dir '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"mode is not 0755"* || "$output" == *"owner is not vivarium"* ]]
}

@test "check_workspaces_fstab requires the /workspaces line and no /devcontainer-state line" {
  printf '# UNCONFIGURED FSTAB FOR BASE SYSTEM\nLABEL=vivarium-volume /workspaces ext4 defaults,nofail 0 2\n' > "${ROOTFS}/etc/fstab"
  run bash -c "source '${VERIFY_SH}'; check_workspaces_fstab '${ROOTFS}'"
  [ "$status" -eq 0 ]

  # The old bind line (#33) must be gone.
  printf '/workspaces/.devcontainer-state /devcontainer-state none bind,nofail,noauto 0 0\n' >> "${ROOTFS}/etc/fstab"
  run bash -c "source '${VERIFY_SH}'; check_workspaces_fstab '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"still has a line for /devcontainer-state"* ]]

  # A commented-out bind line is allowed.
  printf 'LABEL=vivarium-volume /workspaces ext4 defaults,nofail 0 2\n# /workspaces/.devcontainer-state /devcontainer-state none bind 0 0\n' > "${ROOTFS}/etc/fstab"
  run bash -c "source '${VERIFY_SH}'; check_workspaces_fstab '${ROOTFS}'"
  [ "$status" -eq 0 ]

  # The /workspaces line without nofail is refused.
  printf 'LABEL=vivarium-volume /workspaces ext4 defaults 0 2\n' > "${ROOTFS}/etc/fstab"
  run bash -c "source '${VERIFY_SH}'; check_workspaces_fstab '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"no LABEL=vivarium-volume line"* ]]
}

@test "check_no_state_dir refuses a /devcontainer-state in the rootfs" {
  run bash -c "source '${VERIFY_SH}'; check_no_state_dir '${ROOTFS}'"
  [ "$status" -eq 0 ]

  mkdir -p "${ROOTFS}/devcontainer-state"
  run bash -c "source '${VERIFY_SH}'; check_no_state_dir '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"devcontainer-state exists"* ]]
}

@test "check_state_profile requires both DEVCONTAINER_STATE_* exports, with the VHDX source" {
  mkdir -p "${ROOTFS}/etc/profile.d"
  printf 'export DEVCONTAINER_STATE_SOURCE=/workspaces/.devcontainer-state\nexport DEVCONTAINER_STATE_TYPE=bind\n' \
    > "${ROOTFS}/etc/profile.d/devcontainer-state.sh"
  run bash -c "source '${VERIFY_SH}'; check_state_profile '${ROOTFS}'"
  [ "$status" -eq 0 ]

  # The old source (the host bind mount, #33) is refused.
  printf 'export DEVCONTAINER_STATE_SOURCE=/devcontainer-state\nexport DEVCONTAINER_STATE_TYPE=bind\n' \
    > "${ROOTFS}/etc/profile.d/devcontainer-state.sh"
  run bash -c "source '${VERIFY_SH}'; check_state_profile '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"DEVCONTAINER_STATE_SOURCE is not set"* ]]

  printf 'export DEVCONTAINER_STATE_SOURCE=/workspaces/.devcontainer-state\n' > "${ROOTFS}/etc/profile.d/devcontainer-state.sh"
  run bash -c "source '${VERIFY_SH}'; check_state_profile '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"DEVCONTAINER_STATE_TYPE is not set"* ]]
}

@test "check_user_env_profile accepts the generated script and refuses a missing or different one" {
  run bash -c "source '${VERIFY_SH}'; check_user_env_profile '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"missing"* ]]

  bash -c "source '${BATS_TEST_DIRNAME}/../scripts/configure-state.sh'; write_user_env_profile '${ROOTFS}'"
  run bash -c "source '${VERIFY_SH}'; check_user_env_profile '${ROOTFS}'"
  [ "$status" -eq 0 ]

  sed -i 's|^_vivarium_env_file=.*|_vivarium_env_file=/home/vivarium/env|' "${ROOTFS}/etc/profile.d/vivarium-user-env.sh"
  run bash -c "source '${VERIFY_SH}'; check_user_env_profile '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"does not read"* ]]
}

@test "check_git_wrapper requires the wrapper with mode 0755" {
  mkdir -p "${ROOTFS}/usr/local/bin"
  printf '#!/usr/bin/env bash\nGCM=git-credential-manager.exe\n' > "${ROOTFS}/usr/local/bin/git-credential-wingcm"
  chmod 0755 "${ROOTFS}/usr/local/bin/git-credential-wingcm"
  run bash -c "source '${VERIFY_SH}'; check_git_wrapper '${ROOTFS}'"
  [ "$status" -eq 0 ]

  chmod 0700 "${ROOTFS}/usr/local/bin/git-credential-wingcm"
  run bash -c "source '${VERIFY_SH}'; check_git_wrapper '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"mode is not 0755"* ]]
}

@test "check_gitconfig_helper requires credential.helper = wingcm in /etc/gitconfig" {
  printf '[credential]\n\thelper = wingcm\n' > "${ROOTFS}/etc/gitconfig"
  run bash -c "source '${VERIFY_SH}'; check_gitconfig_helper '${ROOTFS}'"
  [ "$status" -eq 0 ]

  printf '[credential]\n\thelper = store\n' > "${ROOTFS}/etc/gitconfig"
  run bash -c "source '${VERIFY_SH}'; check_gitconfig_helper '${ROOTFS}'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"helper is not wingcm"* ]]
}

@test "scan_secrets passes a clean tree" {
  mkdir -p "${TEST_ROOT}/clean"
  echo 'nothing to see here' > "${TEST_ROOT}/clean/readme.txt"
  run bash -c "source '${VERIFY_SH}'; TMP='${TEST_ROOT}'; scan_secrets '${TEST_ROOT}/clean'"
  [ "$status" -eq 0 ]
}

@test "scan_secrets fails a tree that contains a secret" {
  mkdir -p "${TEST_ROOT}/dirty"
  # Assembled at run time, so this file never holds the fake secret whole (see #30).
  local name="aws_secret_access""_key"
  local value="wJalrXUtnFEMI""K7MDENGbPxRfi""CYzaZ9Q3nX8Lpd"
  printf '%s = "%s"\n' "$name" "$value" > "${TEST_ROOT}/dirty/creds.txt"
  run bash -c "source '${VERIFY_SH}'; TMP='${TEST_ROOT}'; scan_secrets '${TEST_ROOT}/dirty'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"gitleaks reported findings"* ]]
}

@test "the script refuses to run without root" {
  [ "$(id -u)" -ne 0 ] || skip "run as a non-root user"
  mkdir -p "${TEST_ROOT}/build"
  echo '{"version":"0.1.0"}' > "${TEST_ROOT}/build/build-metadata.json"
  run bash "$VERIFY_SH" "${TEST_ROOT}/build"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must run as root"* ]]
}
