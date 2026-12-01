#!/usr/bin/env bash
set -euo pipefail

DEVICE_ID="${1:-}"
LAUNCH_JSON="${2:-}"

if [[ -z "$DEVICE_ID" || -z "$LAUNCH_JSON" ]]; then
  echo "Usage: Scripts/terminate-device-listen.sh <device-id> <devicectl-launch-json>" >&2
  exit 64
fi

if [[ ! -f "$LAUNCH_JSON" ]]; then
  echo "Launch JSON not found: $LAUNCH_JSON" >&2
  exit 64
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "Missing required command: jq" >&2
  exit 69
fi

PID="$(
  jq -r '
    .result.process.processIdentifier //
    .result.process.pid //
    .processIdentifier //
    .pid //
    empty
  ' "$LAUNCH_JSON" | head -n 1
)"

if [[ -z "$PID" || "$PID" == "null" ]]; then
  echo "Could not find a launch PID in $LAUNCH_JSON" >&2
  exit 1
fi

xcrun devicectl device process terminate --device "$DEVICE_ID" --pid "$PID"
echo "Terminated AdvancedListener PID $PID on device $DEVICE_ID."
