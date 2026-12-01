#!/usr/bin/env bash
set -euo pipefail

RUN_ID="${RUN_ID:-$(date +%Y%m%d-%H%M%S)-$$}"
DEVICE_ID="${DEVICE_ID:?Set DEVICE_ID to your connected device identifier (xcrun devicectl list devices)}"
DEVICE_NAME="${DEVICE_NAME:-$DEVICE_ID}"
BUNDLE_ID="${BUNDLE_ID:-com.rtsoft.AdvancedListener}"
CONFIGURATION="${CONFIGURATION:-Debug}"
DERIVED_DATA="${DERIVED_DATA:-build/DeviceSmokeDerivedData}"
SMOKE_LOG="${SMOKE_LOG:-build/ipad-one-person-poor-audio-events.jsonl}"
APP_STDOUT_LOG="${APP_STDOUT_LOG:-build/ipad-one-person-poor-audio-devicectl.log}"
LAUNCH_JSON="${LAUNCH_JSON:-build/ipad-one-person-poor-audio-launch.json}"
REMOTE_LOG_NAME="${REMOTE_LOG_NAME:-advanced-listener-one-person-poor-audio-${RUN_ID}.jsonl}"
STARTUP_SECONDS="${STARTUP_SECONDS:-8}"
SMOKE_SECONDS="${SMOKE_SECONDS:-65}"
SMOKE_CAPTURE_PROFILE="${SMOKE_CAPTURE_PROFILE:-measurement}"

APP_PID=""

cleanup() {
  if [[ -n "${APP_PID:-}" ]]; then
    xcrun devicectl device process terminate --device "$DEVICE_ID" --pid "$APP_PID" >/dev/null 2>&1 || true
    APP_PID=""
  fi
}
trap cleanup EXIT INT TERM

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 69
  fi
}

event_count() {
  local filter="$1"
  jq -sr "[.[] | select(${filter})] | length" "$SMOKE_LOG"
}

entry_count() {
  local lane="$1"
  local language="$2"

  jq -sr \
    --arg lane "$lane" \
    --arg language "$language" \
    '[.[] | select(.event == "live.entry.finalized" and .lane == $lane and .language == $language and .side == "sourceSpeaker") | .id] | unique | length' \
    "$SMOKE_LOG"
}

assert_min_count() {
  local actual="$1"
  local minimum="$2"
  local description="$3"

  if (( actual < minimum )); then
    echo "Expected at least ${minimum} ${description}, saw ${actual}." >&2
    echo "Diagnostic log: $SMOKE_LOG" >&2
    exit 1
  fi
}

fail_if_app_reported_errors() {
  local error_file="/tmp/advanced-listener-ipad-one-person-errors.$$"
  local recovered_vad_capability_error=false
  if jq -e 'select(.event == "live.transcription.manual_fallback_ready")' "$SMOKE_LOG" >/dev/null; then
    recovered_vad_capability_error=true
  fi
  if jq -e --argjson recovered_vad "$recovered_vad_capability_error" '
    select(.event == "connection.failed" or .event == "realtime.send.error" or .event == "realtime.receive.error" or .event == "realtime.server_error" or .event == "live.server_error" or .event == "phrase.server_error" or .event == "speaker_test.audio.failed") |
    select(($recovered_vad and .code == "invalid_value" and ((.error // "") | test("Turn detection is not supported"; "i"))) | not)
  ' "$SMOKE_LOG" >"$error_file"; then
    echo "App reported smoke-test errors:" >&2
    cat "$error_file" >&2
    rm -f "$error_file"
    exit 1
  fi
  rm -f "$error_file"
}

require_command jq
require_command xcrun

mkdir -p "$(dirname "$SMOKE_LOG")" "$(dirname "$APP_STDOUT_LOG")" "$(dirname "$LAUNCH_JSON")"
rm -f "$SMOKE_LOG" "$APP_STDOUT_LOG" "$LAUNCH_JSON"

APP_PATH="$DERIVED_DATA/Build/Products/${CONFIGURATION}-iphoneos/AdvancedListener.app"

echo "Building AdvancedListener for ${DEVICE_NAME} (${DEVICE_ID})..."
xcodebuild \
  -project AdvancedListener.xcodeproj \
  -scheme AdvancedListener \
  -destination "id=${DEVICE_ID}" \
  -configuration "$CONFIGURATION" \
  -derivedDataPath "$DERIVED_DATA" \
  build

echo "Installing ${APP_PATH}..."
xcrun devicectl device install app --device "$DEVICE_ID" "$APP_PATH"

ENVIRONMENT_JSON="$(
  jq -cn \
    --arg smokeLog "~/Documents/${REMOTE_LOG_NAME}" \
    --arg apiKey "${OPENAI_API_KEY:-}" \
    --arg captureProfile "$SMOKE_CAPTURE_PROFILE" \
    '{
      ADVANCED_LISTENER_AUTO_START: "1",
      ADVANCED_LISTENER_AUDIO_CAPTURE_PROFILE: $captureProfile,
      ADVANCED_LISTENER_DIAGNOSTIC_LOG: "1",
      ADVANCED_LISTENER_SMOKE_LOG: $smokeLog,
      ADVANCED_LISTENER_SPEAKER_TEST_AUDIO: "1",
      ADVANCED_LISTENER_SPEAKER_TEST_AUDIO_SEQUENCE: "one-person-japanese-poor",
      ADVANCED_LISTENER_SOURCE_LANGUAGE: "ja",
      ADVANCED_LISTENER_TARGET_LANGUAGE: "en",
      ADVANCED_LISTENER_CONVERSATION_MODE: "standard"
    } + (
      if $apiKey == "" then
        {}
      else
        {
          ADVANCED_LISTENER_API_KEY: $apiKey,
          ADVANCED_LISTENER_KEYCHAIN_SERVICE: "com.setharobinson.AdvancedListener.device-smoke.openai"
        }
      end
    )'
)"

echo "Launching ${BUNDLE_ID} on ${DEVICE_NAME}..."
xcrun devicectl device process launch \
  --device "$DEVICE_ID" \
  --terminate-existing \
  --environment-variables "$ENVIRONMENT_JSON" \
  --json-output "$LAUNCH_JSON" \
  --log-output "$APP_STDOUT_LOG" \
  "$BUNDLE_ID"

APP_PID="$(jq -r '[.. | objects | (.processIdentifier? // .pid? // empty)] | map(tostring) | .[0] // ""' "$LAUNCH_JSON")"
if [[ -z "$APP_PID" ]]; then
  echo "Could not determine launched app PID from $LAUNCH_JSON" >&2
  exit 1
fi

echo "Waiting ${STARTUP_SECONDS}s for realtime sessions to connect..."
sleep "$STARTUP_SECONDS"

echo "Waiting ${SMOKE_SECONDS}s while the iPad plays poor Japanese speaker-test audio..."
sleep "$SMOKE_SECONDS"

COPY_DESTINATION="$(dirname "$SMOKE_LOG")/${REMOTE_LOG_NAME}"
rm -f "$COPY_DESTINATION"

xcrun devicectl device copy from \
  --device "$DEVICE_ID" \
  --domain-type appDataContainer \
  --domain-identifier "$BUNDLE_ID" \
  --source "Documents/${REMOTE_LOG_NAME}" \
  --destination "$COPY_DESTINATION"

if [[ ! -f "$COPY_DESTINATION" ]]; then
  echo "Could not find copied device log at ${COPY_DESTINATION}" >&2
  exit 1
fi
mv "$COPY_DESTINATION" "$SMOKE_LOG"
cleanup

if [[ ! -s "$SMOKE_LOG" ]]; then
  echo "Smoke diagnostic log was not copied: $SMOKE_LOG" >&2
  exit 1
fi

fail_if_app_reported_errors

if ! jq -e 'select(.event == "speaker_test.audio.completed" and .sequence == "one-person-japanese-poor")' "$SMOKE_LOG" >/dev/null; then
  echo "Bundled iPad poor-audio sequence did not complete." >&2
  echo "Diagnostic log: $SMOKE_LOG" >&2
  exit 1
fi

transcription_session_count="$(event_count '.event == "listen.session.opened" and .kind == "transcription"')"
translation_session_count="$(event_count '.event == "listen.session.opened" and .kind == "translation"')"
reconciliation_completed_count="$(event_count '.event == "live.reconciliation.completed"')"
translation_placeholder_count="$(event_count '.event == "live.translation.placeholder.created"')"
provisional_translation_ui_count="$(event_count '(.event == "live.entry.created" or .event == "live.entry.updated") and .reason == "realtime_translation_delta"')"
mismatch_warning_count="$(event_count '.event == "live.language.mismatch_warning"')"
japanese_source_count="$(entry_count source ja)"
english_translation_count="$(entry_count translation en)"
expected_transcription_session_count=1
if jq -e 'select(.event == "live.transcription.manual_fallback_ready")' "$SMOKE_LOG" >/dev/null; then
  expected_transcription_session_count=2
fi

if (( transcription_session_count != expected_transcription_session_count )); then
  echo "Expected ${expected_transcription_session_count} transcription session openings including any server-VAD capability fallback, saw ${transcription_session_count}." >&2
  exit 1
fi
if (( translation_session_count != 2 )); then
  echo "Expected one realtime translation sidecar per configured language, saw ${translation_session_count}." >&2
  exit 1
fi
assert_min_count "$reconciliation_completed_count" 3 "completed Sol reconciliations"
assert_min_count "$translation_placeholder_count" 3 "animated translation placeholders"
if (( provisional_translation_ui_count != 0 )); then
  echo "Expected realtime translator deltas to stay hidden, saw ${provisional_translation_ui_count} provisional translation UI entries." >&2
  exit 1
fi
if (( mismatch_warning_count != 0 )); then
  echo "Expected no one-person language mismatch warnings, saw ${mismatch_warning_count}." >&2
  exit 1
fi
assert_min_count "$japanese_source_count" 3 "Japanese source entries"
assert_min_count "$english_translation_count" 3 "English translation entries"

if (( japanese_source_count + 1 < english_translation_count )); then
  echo "Japanese source entries fell too far behind translations: source=${japanese_source_count}, translation=${english_translation_count}." >&2
  echo "Diagnostic log: $SMOKE_LOG" >&2
  exit 1
fi

echo "Japanese source entries: ${japanese_source_count}"
echo "English translation entries: ${english_translation_count}"
echo "Completed Sol reconciliations: ${reconciliation_completed_count}"
echo "iPad one-person poor-audio smoke run passed."
echo "Diagnostic log: $SMOKE_LOG"
