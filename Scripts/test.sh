#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
files=()
for f in Sources/*.swift; do [[ "$f" == Sources/main.swift ]] || files+=("$f"); done
swiftc -swift-version 5 "${files[@]}" Tests/main.swift -o .build/tests
.build/tests "$PWD/.build/preview.png" "$PWD/.build/CodexDeck.app/Contents/Helpers/cli-proxy-api"
