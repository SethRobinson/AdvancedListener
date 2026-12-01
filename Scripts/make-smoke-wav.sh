#!/usr/bin/env bash
set -euo pipefail

TEXT="${1:-こんにちは。これは Advanced Listener のスモークテストです。}"
OUT_PATH="${2:-build/smoke.wav}"
TMP_PATH="$(mktemp -t advanced-listener-smoke).aiff"

mkdir -p "$(dirname "$OUT_PATH")"
trap 'rm -f "$TMP_PATH"' EXIT

if say -v Kyoko "$TEXT" -o "$TMP_PATH" 2>/dev/null; then
  :
else
  say "$TEXT" -o "$TMP_PATH"
fi

afconvert -f WAVE -d LEI16@24000 "$TMP_PATH" "$OUT_PATH"
echo "$OUT_PATH"
