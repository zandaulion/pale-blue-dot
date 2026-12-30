#!/usr/bin/env bash
# Runs the calculation tests, on a Mac or in a container on Linux.
set -euo pipefail
cd "$(dirname "$0")/../.."
if command -v swift > /dev/null; then
  exec swift test -c release -Xswiftc -enable-testing --package-path ios/GlobeCore
fi
exec "${CONTAINER:-podman}" run --rm --security-opt label=disable -v "$PWD:/src" -w /src \
  docker.io/library/swift:6.2 ios/GlobeCore/test.sh
