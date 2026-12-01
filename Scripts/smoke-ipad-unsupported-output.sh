#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

export SMOKE_LOG="${SMOKE_LOG:-build/ipad-unsupported-output-events.jsonl}"
export APP_STDOUT_LOG="${APP_STDOUT_LOG:-build/ipad-unsupported-output-devicectl.log}"
export LAUNCH_JSON="${LAUNCH_JSON:-build/ipad-unsupported-output-launch.json}"
export REMOTE_LOG_NAME="${REMOTE_LOG_NAME:-advanced-listener-unsupported-output-${RUN_ID:-$(date +%Y%m%d-%H%M%S)-$$}.jsonl}"
export SMOKE_SOURCE_LANGUAGE="${SMOKE_SOURCE_LANGUAGE:-en}"
export SMOKE_TARGET_LANGUAGE="${SMOKE_TARGET_LANGUAGE:-ar}"
export SMOKE_HOLD_DIRECTIONS="${SMOKE_HOLD_DIRECTIONS:-target}"
export SMOKE_EXPECT_FALLBACK=1
export SMOKE_SECONDS="${SMOKE_SECONDS:-45}"

exec "$SCRIPT_DIR/smoke-ipad-hold-to-speak.sh"
