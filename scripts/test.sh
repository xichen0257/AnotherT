#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -eq 0 ]]; then ./scripts/build.sh; fi
bundle="${1:-$PWD/build/AnotherTypora.app}"
mkdir -p build/module-cache
swiftc -parse-as-library -module-cache-path "$PWD/build/module-cache" Sources/Documents.swift Sources/Resources.swift Sources/App.swift Sources/ReaderWindow.swift Tests/Integration.swift -o build/ReaderTests
build/ReaderTests "$bundle"
