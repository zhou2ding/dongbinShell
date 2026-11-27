#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build-cache/modules
swiftc -O -module-cache-path "$PWD/.build-cache/modules" \
    Sources/RemoteCore/*.swift Tests/RemoteCoreTests/RemoteCoreTests.swift \
    -o .build-cache/check-core
.build-cache/check-core
