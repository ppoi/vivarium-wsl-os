#!/usr/bin/env bash
# Functions to read the package index of Docker's apt repository. Sourced by other scripts.
#
# The index is read over TLS, without checking its signature: it only decides whether to build.
# The build installs the packages with apt, which checks the signature (scripts/install-docker.sh).

# For docker_major and select_docker_version.
# shellcheck source=scripts/install-docker.sh
source "$(dirname "${BASH_SOURCE[0]}")/install-docker.sh"

# shellcheck disable=SC2034 # used by the scripts that source this file
DOCKER_REPO_URL="https://download.docker.com/linux/ubuntu"
# shellcheck disable=SC2034
DOCKER_INDEX_URL="${DOCKER_REPO_URL}/dists/resolute/stable/binary-amd64/Packages"
# shellcheck disable=SC2034
DOCKER_PACKAGES='["docker-ce", "docker-ce-cli", "containerd.io", "docker-buildx-plugin", "docker-compose-plugin"]'

# index_versions <package>: read the index on stdin and print the versions of the package.
index_versions() {
  awk -v name="$1" '/^Package: / { found = ($2 == name) } found && /^Version: / { print $2 }'
}

# index_file <package> <version>: read the index on stdin and print "<path> <SHA-256>".
index_file() {
  awk -v name="$1" -v version="$2" '
    function flush() { if (p == name && v == version && f != "" && s != "") { print f, s; done = 1; exit } }
    /^Package: / { p = $2 } /^Version: / { v = $2 } /^Filename: / { f = $2 } /^SHA256: / { s = $2 }
    /^$/ { flush(); p = v = f = s = "" }
    END { if (!done) flush() }'
}

