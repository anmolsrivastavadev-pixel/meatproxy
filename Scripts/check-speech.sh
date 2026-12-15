#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
audio=$(mktemp -d)
trap 'rm -rf "$audio"' EXIT
phrase="Open Safari and search Google for the best hotels in Rome."
say -v Samantha -r 165 -o "$audio/test.aiff" "$phrase [[slnc 1600]] Scroll down. [[slnc 1400]]"
afconvert -f WAVE -d LEI16@16000 -c 1 "$audio/test.aiff" "$audio/test.wav"
MEATPROXY_REPLAY="$audio/test.wav" swift test -c release --filter ReplayTests "$@"
