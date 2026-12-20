#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift test
Scripts/build.sh --debug
qa="dist/Foxlet QA.app/Contents/MacOS/Foxlet"
"$qa" --isolated --checks 2>&1 | tee .build/checks.log
grep -qE '^PASS  [0-9]+ checks in the isolated native app$' .build/checks.log
if [[ "${1:-}" == "--render" ]]; then
    output="$(mktemp -d "$PWD/.build/views-XXXXXX")"
    "$qa" --isolated --render "$output"
    for page in Home Compact Guide Manual Activities AgentDirectory AgentChat ChatEmpty ChatCode ChatError Camera-Simulation Question "Page-Agents" "Page-Shelf" "Tool-QR code" "Tool-Record screen" "Settings-Shortcuts"; do
        test -s "$output/$page.png"
    done
    swift Scripts/review.swift "$output"
    printf 'Rendered Foxlet views in %s\n' "$output"
fi
