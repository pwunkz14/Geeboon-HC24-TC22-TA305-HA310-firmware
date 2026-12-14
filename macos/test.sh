#!/bin/bash
# Build and run the self-checking tests. Optional: GBN_TEST_FW=/path/to/firmware.bin ./test.sh
set -euo pipefail
cd "$(dirname "$0")"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
/usr/bin/swiftc -O Sources/GBNCore.swift Sources/ImageTools.swift Tests/main.swift -o "$T/tests"
"$T/tests"
