#!/usr/bin/env bats
# Tests for scripts/fetch-base-rootfs.sh. No test touches the network; layers are synthetic.

FETCH_SH="${BATS_TEST_DIRNAME}/../scripts/fetch-base-rootfs.sh"

setup() {
  TEST_ROOT="$(mktemp -d)"
}

teardown() {
  rm -rf "$TEST_ROOT"
}

# make_layer <source dir> <output tar.gz>
make_layer() {
  tar -C "$1" -czf "$2" .
}

@test "verify_digest accepts a matching file and rejects a different one" {
  printf 'data' > "${TEST_ROOT}/f"
  local good
  good="sha256:$(sha256sum "${TEST_ROOT}/f" | cut -d' ' -f1)"

  run bash -c "source '${FETCH_SH}'; verify_digest '${TEST_ROOT}/f' '${good}'"
  [ "$status" -eq 0 ]

  run bash -c "source '${FETCH_SH}'; verify_digest '${TEST_ROOT}/f' sha256:0000000000000000000000000000000000000000000000000000000000000000"
  [ "$status" -ne 0 ]
}

@test "check_rel_path rejects absolute paths and parent segments" {
  run bash -c "source '${FETCH_SH}'; check_rel_path 'usr/bin'"
  [ "$status" -eq 0 ]
  run bash -c "source '${FETCH_SH}'; check_rel_path '/etc'"
  [ "$status" -ne 0 ]
  run bash -c "source '${FETCH_SH}'; check_rel_path 'a/../b'"
  [ "$status" -ne 0 ]
}

@test "a layer with an absolute entry is refused" {
  mkdir -p "${TEST_ROOT}/src"
  echo x > "${TEST_ROOT}/src/file"
  # -P keeps the absolute member name in the archive.
  tar -P -czf "${TEST_ROOT}/layer.tar.gz" "${TEST_ROOT}/src/file"
  mkdir "${TEST_ROOT}/rootfs"

  run bash -c "source '${FETCH_SH}'; apply_layer '${TEST_ROOT}/layer.tar.gz' '${TEST_ROOT}/rootfs'"
  [ "$status" -ne 0 ]
  [[ "$output" == *"absolute or parent-relative"* ]]
}

@test "a file whiteout removes the lower-layer file and keeps the rest" {
  mkdir -p "${TEST_ROOT}/rootfs" "${TEST_ROOT}/layer/d"
  echo old > "${TEST_ROOT}/rootfs/old.txt"
  echo keep > "${TEST_ROOT}/rootfs/keep.txt"
  : > "${TEST_ROOT}/layer/.wh.old.txt"
  echo new > "${TEST_ROOT}/layer/new.txt"
  make_layer "${TEST_ROOT}/layer" "${TEST_ROOT}/layer.tar.gz"

  run bash -c "source '${FETCH_SH}'; apply_layer '${TEST_ROOT}/layer.tar.gz' '${TEST_ROOT}/rootfs'"
  [ "$status" -eq 0 ]
  [ ! -e "${TEST_ROOT}/rootfs/old.txt" ]
  [ -e "${TEST_ROOT}/rootfs/keep.txt" ]
  [ -e "${TEST_ROOT}/rootfs/new.txt" ]
  [ ! -e "${TEST_ROOT}/rootfs/.wh.old.txt" ]
}

@test "an opaque whiteout clears the directory before the layer's entries are added" {
  mkdir -p "${TEST_ROOT}/rootfs/d" "${TEST_ROOT}/layer/d"
  echo a > "${TEST_ROOT}/rootfs/d/a.txt"
  echo b > "${TEST_ROOT}/rootfs/d/b.txt"
  : > "${TEST_ROOT}/layer/d/.wh..wh..opq"
  echo c > "${TEST_ROOT}/layer/d/c.txt"
  make_layer "${TEST_ROOT}/layer" "${TEST_ROOT}/layer.tar.gz"

  run bash -c "source '${FETCH_SH}'; apply_layer '${TEST_ROOT}/layer.tar.gz' '${TEST_ROOT}/rootfs'"
  [ "$status" -eq 0 ]
  [ ! -e "${TEST_ROOT}/rootfs/d/a.txt" ]
  [ ! -e "${TEST_ROOT}/rootfs/d/b.txt" ]
  [ -e "${TEST_ROOT}/rootfs/d/c.txt" ]
}

@test "an invalid build id is refused before anything is fetched" {
  run bash "$FETCH_SH" "not-a-build-id" "${TEST_ROOT}/out"
  [ "$status" -eq 1 ]
  [[ "$output" == *"invalid build id"* ]]
  [ ! -e "${TEST_ROOT}/out" ]
}
