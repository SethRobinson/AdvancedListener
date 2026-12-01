#!/usr/bin/env bash
set -euo pipefail

COMMAND="${1:-show}"
SELECTOR="${2:-latest}"
DERIVED_DATA_ROOT="${DERIVED_DATA_ROOT:-$HOME/Library/Developer/Xcode/DerivedData}"
PROJECT_PREFIX="${PROJECT_PREFIX:-AdvancedListener}"

usage() {
  cat >&2 <<EOF
Usage:
  $0 list
  $0 show [latest|/path/to/Run-AdvancedListener-....xcresult]

Environment:
  DERIVED_DATA_ROOT   Defaults to ~/Library/Developer/Xcode/DerivedData
  PROJECT_PREFIX      Defaults to AdvancedListener
EOF
}

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 69
  fi
}

find_launch_results() {
  find "$DERIVED_DATA_ROOT" \
    -maxdepth 5 \
    -type d \
    -path "*/${PROJECT_PREFIX}-*/Logs/Launch/Run-${PROJECT_PREFIX}-*.xcresult" \
    -print 2>/dev/null
}

latest_result() {
  find_launch_results | while IFS= read -r result; do
    stat -f '%m %N' "$result"
  done | sort -nr | head -1 | cut -d' ' -f2-
}

list_results() {
  find_launch_results | while IFS= read -r result; do
    stat -f '%Sm %N' -t '%Y-%m-%d %H:%M:%S %z' "$result"
  done | sort
}

show_result() {
  local result_path="$1"
  if [[ "$result_path" == "latest" ]]; then
    result_path="$(latest_result)"
  fi

  if [[ -z "$result_path" || ! -d "$result_path" ]]; then
    echo "Launch xcresult not found: ${result_path:-latest}" >&2
    exit 1
  fi

  local root_json
  root_json="$(xcrun xcresulttool get object --legacy --path "$result_path" --format json)"

  echo "== $result_path =="

  local console_id
  console_id="$(jq -r '.actions._values[0].actionResult.consoleLogRef.id._value // empty' <<<"$root_json")"
  if [[ -n "$console_id" ]]; then
    local console_text
    console_text="$(
      xcrun xcresulttool get object --legacy --path "$result_path" --id "$console_id" --format json \
        | jq -r '
            [
              .items._values[]?.content._value?,
              .items._values[]?.text._value?,
              .content._value?,
              .text._value?
            ] | .[] | select(type == "string" and length > 0)
          '
    )"

    if [[ -n "$console_text" ]]; then
      printf '%s\n' "$console_text"
      return
    fi
  fi

  local log_id
  log_id="$(jq -r '.actions._values[0].actionResult.logRef.id._value // empty' <<<"$root_json")"
  if [[ -z "$log_id" ]]; then
    echo "No consoleLogRef or activity logRef content found in $result_path" >&2
    exit 1
  fi

  echo "No console payload was present; showing launch activity log instead."
  xcrun xcresulttool get object --legacy --path "$result_path" --id "$log_id" --format json \
    | jq -r '
        def lines:
          .title._value?,
          (.messages._values[]? | (.title._value? // .shortTitle._value?)),
          .messages._values[]?.annotations._values[]?.title._value?,
          .commandDetails._value?,
          (.subsections._values[]? | lines);
        lines | select(type == "string" and length > 0)
      '
}

require_command jq

case "$COMMAND" in
  list)
    list_results
    ;;
  show)
    show_result "$SELECTOR"
    ;;
  -h|--help|help)
    usage
    ;;
  *)
    usage
    exit 64
    ;;
esac
