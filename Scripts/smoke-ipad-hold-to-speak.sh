#!/usr/bin/env bash
set -euo pipefail

RUN_ID="${RUN_ID:-$(date +%Y%m%d-%H%M%S)-$$}"
DEVICE_ID="${DEVICE_ID:?Set DEVICE_ID to your connected device identifier (xcrun devicectl list devices)}"
DEVICE_NAME="${DEVICE_NAME:-$DEVICE_ID}"
BUNDLE_ID="${BUNDLE_ID:-com.rtsoft.AdvancedListener}"
CONFIGURATION="${CONFIGURATION:-Debug}"
DERIVED_DATA="${DERIVED_DATA:-build/DeviceSmokeDerivedData}"
SMOKE_LOG="${SMOKE_LOG:-build/ipad-hold-to-speak-events.jsonl}"
APP_STDOUT_LOG="${APP_STDOUT_LOG:-build/ipad-hold-to-speak-devicectl.log}"
LAUNCH_JSON="${LAUNCH_JSON:-build/ipad-hold-to-speak-launch.json}"
REMOTE_LOG_NAME="${REMOTE_LOG_NAME:-advanced-listener-hold-to-speak-${RUN_ID}.jsonl}"
SMOKE_SECONDS="${SMOKE_SECONDS:-75}"
SMOKE_CAPTURE_PROFILE="${SMOKE_CAPTURE_PROFILE:-measurement}"
SMOKE_SOURCE_LANGUAGE="${SMOKE_SOURCE_LANGUAGE:-ja}"
SMOKE_TARGET_LANGUAGE="${SMOKE_TARGET_LANGUAGE:-en}"
SMOKE_HOLD_DIRECTIONS="${SMOKE_HOLD_DIRECTIONS:-source,target}"
SMOKE_EXPECT_FALLBACK="${SMOKE_EXPECT_FALLBACK:-0}"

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
  local error_file="/tmp/advanced-listener-ipad-hold-errors.$$"
  if jq -e 'select(.event == "connection.failed" or .event == "realtime.send.error" or .event == "realtime.receive.error" or .event == "realtime.server_error" or .event == "phrase.server_error" or .event == "phrase.audio.fallback_failed" or .event == "phrase.audio.playback_failed" or .event == "hold_test.audio.failed")' "$SMOKE_LOG" >"$error_file"; then
    echo "App reported hold smoke-test errors:" >&2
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
    --arg sourceLanguage "$SMOKE_SOURCE_LANGUAGE" \
    --arg targetLanguage "$SMOKE_TARGET_LANGUAGE" \
    --arg directions "$SMOKE_HOLD_DIRECTIONS" \
    '{
      ADVANCED_LISTENER_AUDIO_CAPTURE_PROFILE: $captureProfile,
      ADVANCED_LISTENER_DIAGNOSTIC_LOG: "1",
      ADVANCED_LISTENER_SMOKE_LOG: $smokeLog,
      ADVANCED_LISTENER_HOLD_TEST_AUDIO: "1",
      ADVANCED_LISTENER_HOLD_TEST_DIRECTIONS: $directions,
      ADVANCED_LISTENER_SOURCE_LANGUAGE: $sourceLanguage,
      ADVANCED_LISTENER_TARGET_LANGUAGE: $targetLanguage,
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

echo "Waiting ${SMOKE_SECONDS}s while the iPad runs hold-to-speak directions ${SMOKE_HOLD_DIRECTIONS}..."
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

if ! jq -e 'select(.event == "hold_test.audio.completed")' "$SMOKE_LOG" >/dev/null; then
  echo "Hold-to-speak automation did not complete." >&2
  echo "Diagnostic log: $SMOKE_LOG" >&2
  exit 1
fi

source_started="$(event_count '.event == "phrase.started" and .side == "sourceSpeaker"')"
target_started="$(event_count '.event == "phrase.started" and .side == "targetSpeaker"')"
source_transcript="$(event_count '(.event == "phrase.transcript.delta" or .event == "phrase.transcript.completed") and .side == "sourceSpeaker"')"
source_translation="$(event_count '(.event == "phrase.translation.completed" or .event == "phrase.translation.realtime_completed") and .side == "sourceSpeaker"')"
target_transcript="$(event_count '(.event == "phrase.transcript.delta" or .event == "phrase.transcript.completed") and .side == "targetSpeaker"')"
target_translation="$(event_count '(.event == "phrase.translation.completed" or .event == "phrase.translation.realtime_completed") and .side == "targetSpeaker"')"
committed_transcription_sessions="$(event_count '.event == "realtime.connect.ready" and .mode == "transcription" and .model == "gpt-transcribe"')"
spoken_output="$(event_count '.event == "phrase.audio.fallback_played" or .event == "phrase.audio.realtime_played"')"
fallback_output="$(event_count '.event == "phrase.audio.fallback_played"')"
unfinished_directions="$(event_count '.event == "hold_test.audio.direction_completed" and .finished != "true"')"

expected_direction_count=0
if [[ ",$SMOKE_HOLD_DIRECTIONS," == *,source,* ]]; then
  expected_direction_count=$((expected_direction_count + 1))
  assert_min_count "$source_started" 1 "source hold phrase starts"
  assert_min_count "$source_transcript" 1 "source hold source transcripts"
  assert_min_count "$source_translation" 1 "source hold translations"
fi
if [[ ",$SMOKE_HOLD_DIRECTIONS," == *,target,* ]]; then
  expected_direction_count=$((expected_direction_count + 1))
  assert_min_count "$target_started" 1 "target hold phrase starts"
  assert_min_count "$target_transcript" 1 "target hold source transcripts"
  assert_min_count "$target_translation" 1 "target hold translations"
fi
assert_min_count "$committed_transcription_sessions" "$expected_direction_count" "committed phrase transcription sessions"
assert_min_count "$spoken_output" "$expected_direction_count" "hold spoken outputs"
if (( SMOKE_EXPECT_FALLBACK == 1 )); then
  assert_min_count "$fallback_output" "$expected_direction_count" "fallback TTS outputs"
fi

if (( unfinished_directions != 0 )); then
  echo "At least one hold direction did not finish cleanly." >&2
  echo "Diagnostic log: $SMOKE_LOG" >&2
  exit 1
fi

echo "iPad hold-to-speak smoke run passed."
echo "Diagnostic log: $SMOKE_LOG"
