#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-mac}"
WAV_PATH="${2:-}"
SMOKE_SECONDS="${SMOKE_SECONDS:-20}"
BUNDLE_ID="${BUNDLE_ID:-com.rtsoft.AdvancedListener}"
DERIVED_DATA="${DERIVED_DATA:-build/SmokeDerivedData}"
SMOKE_LOG="${SMOKE_LOG:-build/smoke-events.jsonl}"
APP_STDOUT_LOG="${APP_STDOUT_LOG:-build/smoke-app.log}"
DEFAULT_WAV_PATH="${DEFAULT_WAV_PATH:-build/smoke.wav}"
SMOKE_TEXT="${SMOKE_TEXT:-こんにちは。これは Advanced Listener のスモークテストです。今日は東京でラーメンを食べます。}"
MAC_VARIANT="${MAC_VARIANT:-catalyst}"
SMOKE_USE_SAVED_KEYCHAIN="${SMOKE_USE_SAVED_KEYCHAIN:-0}"
CONFIGURATION="${CONFIGURATION:-Debug}"

APP_PID=""
IOS_APP_LAUNCHED=0
IOS_CLEANUP_DEVICE=""

cleanup() {
  if [[ -n "${APP_PID:-}" ]] && kill -0 "$APP_PID" 2>/dev/null; then
    kill "$APP_PID" 2>/dev/null || true
    wait "$APP_PID" 2>/dev/null || true
  fi
  if [[ "${IOS_APP_LAUNCHED:-0}" == "1" && -n "${IOS_CLEANUP_DEVICE:-}" ]]; then
    xcrun simctl terminate "$IOS_CLEANUP_DEVICE" "$BUNDLE_ID" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 69
  fi
}

absolute_path() {
  local path="$1"
  if [[ "$path" = /* ]]; then
    printf '%s\n' "$path"
    return
  fi

  local dir
  local base
  dir="$(dirname "$path")"
  base="$(basename "$path")"
  (cd "$dir" && printf '%s/%s\n' "$PWD" "$base")
}

resolve_wav() {
  if [[ -n "$WAV_PATH" ]]; then
    if [[ ! -f "$WAV_PATH" ]]; then
      echo "Audio smoke file not found: $WAV_PATH" >&2
      exit 64
    fi
    absolute_path "$WAV_PATH"
    return
  fi

  Scripts/make-smoke-wav.sh "$SMOKE_TEXT" "$DEFAULT_WAV_PATH" >/dev/null
  absolute_path "$DEFAULT_WAV_PATH"
}

run_xcodebuild() {
  local -a args=(
    -project AdvancedListener.xcodeproj
    -scheme AdvancedListener
    -destination "$1"
    -configuration "$CONFIGURATION"
    -derivedDataPath "$DERIVED_DATA"
    build
  )

  if [[ -n "${CODE_SIGNING_ALLOWED:-}" ]]; then
    args+=("CODE_SIGNING_ALLOWED=$CODE_SIGNING_ALLOWED")
  fi

  xcodebuild "${args[@]}"
}

fail_if_app_reported_errors() {
  local log_path="$1"

  if [[ ! -s "$log_path" ]]; then
    echo "Smoke diagnostic log was not written: $log_path" >&2
    echo "App stdout/stderr log: $APP_STDOUT_LOG" >&2
    exit 1
  fi

  local recovered_vad_capability_error=false
  if jq -e 'select(.event == "live.transcription.manual_fallback_ready")' "$log_path" >/dev/null; then
    recovered_vad_capability_error=true
  fi

  if jq -e --argjson recovered_vad "$recovered_vad_capability_error" '
    select(
      .event == "connection.failed" or
      .event == "realtime.send.error" or
      .event == "realtime.receive.error" or
      .event == "realtime.server_error" or
      .event == "live.server_error" or
      .event == "phrase.server_error"
    ) |
    select(
      ($recovered_vad and .code == "invalid_value" and ((.error // "") | test("Turn detection is not supported"; "i"))) | not
    )
  ' "$log_path" >/tmp/advanced-listener-smoke-errors.$$; then
    echo "App reported smoke-test errors:" >&2
    cat /tmp/advanced-listener-smoke-errors.$$ >&2
    rm -f /tmp/advanced-listener-smoke-errors.$$
    exit 1
  fi
  rm -f /tmp/advanced-listener-smoke-errors.$$
}

require_event() {
  local log_path="$1"
  local jq_filter="$2"
  local description="$3"

  if ! jq -e "$jq_filter" "$log_path" >/dev/null; then
    echo "Missing expected smoke event: $description" >&2
    echo "Diagnostic log: $log_path" >&2
    exit 1
  fi
}

case "$MODE" in
  mac)
    require_command jq
    WAV_PATH="$(resolve_wav)"
    mkdir -p "$(dirname "$SMOKE_LOG")" "$(dirname "$APP_STDOUT_LOG")"
    rm -f "$SMOKE_LOG" "$APP_STDOUT_LOG"

    case "$MAC_VARIANT" in
      catalyst)
        DESTINATION="platform=macOS,variant=Mac Catalyst"
        PRODUCT_DIR="$DERIVED_DATA/Build/Products/${CONFIGURATION}-maccatalyst"
        ;;
      native)
        DESTINATION="platform=macOS"
        PRODUCT_DIR="$DERIVED_DATA/Build/Products/${CONFIGURATION}"
        ;;
      *)
        echo "Unknown MAC_VARIANT: $MAC_VARIANT. Use catalyst or native." >&2
        exit 64
        ;;
    esac
    APP_PATH="$PRODUCT_DIR/AdvancedListener.app"

    run_xcodebuild "$DESTINATION"

    local_env=(
      "ADVANCED_LISTENER_AUDIO_FILE=$WAV_PATH"
      "ADVANCED_LISTENER_AUTO_START=1"
      "ADVANCED_LISTENER_DIAGNOSTIC_LOG=1"
      "ADVANCED_LISTENER_SMOKE_LOG=$SMOKE_LOG"
    )
    if [[ -n "${SMOKE_SOURCE_LANGUAGE:-}" ]]; then
      local_env+=("ADVANCED_LISTENER_SOURCE_LANGUAGE=$SMOKE_SOURCE_LANGUAGE")
    fi
    if [[ -n "${SMOKE_TARGET_LANGUAGE:-}" ]]; then
      local_env+=("ADVANCED_LISTENER_TARGET_LANGUAGE=$SMOKE_TARGET_LANGUAGE")
    fi
    if [[ -n "${SMOKE_CONVERSATION_MODE:-}" ]]; then
      local_env+=("ADVANCED_LISTENER_CONVERSATION_MODE=$SMOKE_CONVERSATION_MODE")
    fi

    if [[ -n "${OPENAI_API_KEY:-}" ]]; then
      local_env+=(
        "ADVANCED_LISTENER_API_KEY=$OPENAI_API_KEY"
        "ADVANCED_LISTENER_KEYCHAIN_SERVICE=com.setharobinson.AdvancedListener.smoke.openai"
      )
    elif [[ "$SMOKE_USE_SAVED_KEYCHAIN" != "1" ]]; then
      local_env+=(
        "ADVANCED_LISTENER_API_KEY="
        "ADVANCED_LISTENER_KEYCHAIN_SERVICE=com.setharobinson.AdvancedListener.smoke.openai"
      )
    fi

    env "${local_env[@]}" "$APP_PATH/Contents/MacOS/AdvancedListener" >"$APP_STDOUT_LOG" 2>&1 &
    APP_PID=$!

    sleep "$SMOKE_SECONDS"
    if ! kill -0 "$APP_PID" 2>/dev/null; then
      echo "Mac smoke run exited early." >&2
      echo "App stdout/stderr log: $APP_STDOUT_LOG" >&2
      exit 1
    fi

    SMOKE_APP_PID="$APP_PID"
    cleanup
    if kill -0 "$SMOKE_APP_PID" 2>/dev/null; then
      echo "Mac smoke cleanup failed; AdvancedListener PID $SMOKE_APP_PID is still running." >&2
      exit 1
    fi
    APP_PID=""

    fail_if_app_reported_errors "$SMOKE_LOG"

    if [[ -z "${OPENAI_API_KEY:-}" && "$SMOKE_USE_SAVED_KEYCHAIN" != "1" ]]; then
      require_event "$SMOKE_LOG" 'select(.event == "launch.configuration")' "launch diagnostics"
      require_event "$SMOKE_LOG" 'select(.event == "listen.start.skipped" and .reason == "missing_api_key")' "missing API key skip"
      echo "Mac smoke run stayed alive for ${SMOKE_SECONDS}s. OPENAI_API_KEY was not set, so realtime transcript/translation validation was skipped."
      echo "Diagnostic log: $SMOKE_LOG"
      exit 0
    fi

    require_event "$SMOKE_LOG" 'select(.event == "audio.input.completed")' "file audio completed"
    require_event "$SMOKE_LOG" 'select(.event == "listen.session.opened" and .kind == "transcription")' "live transcription session"
    case "${SMOKE_TARGET_LANGUAGE:-}" in
      en|es|pt|fr|ja|ru|zh|de|ko|hi|id|vi|it)
        require_event "$SMOKE_LOG" 'select(.event == "listen.session.opened" and .kind == "translation")' "realtime translation sidecar"
        ;;
    esac
    require_event "$SMOKE_LOG" 'select((.event == "live.entry.created" or .event == "live.entry.updated" or .event == "live.entry.completed" or .event == "live.entry.finalized") and .lane == "source")' "source lane entry"
    require_event "$SMOKE_LOG" 'select(.event == "live.entry.finalized" and .lane == "translation")' "final translation lane entry"
    require_event "$SMOKE_LOG" 'select(.event == "live.translation.placeholder.created")' "translation placeholder"
    require_event "$SMOKE_LOG" 'select(.event == "live.reconciliation.completed")' "completed Sol reconciliation"
    echo "Mac smoke run passed for ${SMOKE_SECONDS}s."
    echo "Diagnostic log: $SMOKE_LOG"
    ;;

  ios)
    WAV_PATH="$(resolve_wav)"
    DEVICE="${SIM_DEVICE:-booted}"
    IOS_CLEANUP_DEVICE="$DEVICE"
    DESTINATION="${SIM_DESTINATION:-platform=iOS Simulator,name=iPhone 17 Pro,OS=26.0}"
    PRODUCT_DIR="$DERIVED_DATA/Build/Products/${CONFIGURATION}-iphonesimulator"
    APP_PATH="$PRODUCT_DIR/AdvancedListener.app"
    SIM_WAV_NAME="advanced-listener-smoke.wav"

    run_xcodebuild "$DESTINATION"

    xcrun simctl install "$DEVICE" "$APP_PATH"
    CONTAINER_PATH="$(xcrun simctl get_app_container "$DEVICE" "$BUNDLE_ID" data)"
    mkdir -p "$CONTAINER_PATH/Documents"
    cp "$WAV_PATH" "$CONTAINER_PATH/Documents/$SIM_WAV_NAME"

    SIMCTL_CHILD_ADVANCED_LISTENER_API_KEY="${OPENAI_API_KEY:-}" \
      SIMCTL_CHILD_ADVANCED_LISTENER_AUDIO_FILE="$SIM_WAV_NAME" \
      SIMCTL_CHILD_ADVANCED_LISTENER_AUTO_START=1 \
      SIMCTL_CHILD_ADVANCED_LISTENER_DIAGNOSTIC_LOG=1 \
      SIMCTL_CHILD_ADVANCED_LISTENER_SOURCE_LANGUAGE="${SMOKE_SOURCE_LANGUAGE:-}" \
      SIMCTL_CHILD_ADVANCED_LISTENER_TARGET_LANGUAGE="${SMOKE_TARGET_LANGUAGE:-}" \
      SIMCTL_CHILD_ADVANCED_LISTENER_CONVERSATION_MODE="${SMOKE_CONVERSATION_MODE:-}" \
      SIMCTL_CHILD_ADVANCED_LISTENER_KEYCHAIN_SERVICE="com.setharobinson.AdvancedListener.smoke.openai" \
      xcrun simctl launch --terminate-running-process "$DEVICE" "$BUNDLE_ID"
    IOS_APP_LAUNCHED=1

    sleep "$SMOKE_SECONDS"
    if xcrun simctl terminate "$DEVICE" "$BUNDLE_ID" >/dev/null 2>&1; then
      IOS_APP_LAUNCHED=0
      echo "iOS simulator smoke run stayed alive for ${SMOKE_SECONDS}s."
    else
      echo "iOS simulator smoke run was not running after ${SMOKE_SECONDS}s." >&2
      exit 1
    fi
    ;;

  *)
    echo "Unknown mode: $MODE. Use mac or ios." >&2
    exit 64
    ;;
esac
