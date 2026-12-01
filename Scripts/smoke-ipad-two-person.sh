#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN_ID="${RUN_ID:-$(date +%Y%m%d-%H%M%S)-$$}"
DEVICE_ID="${DEVICE_ID:?Set DEVICE_ID to your connected device identifier (xcrun devicectl list devices)}"
DEVICE_NAME="${DEVICE_NAME:-$DEVICE_ID}"
BUNDLE_ID="${BUNDLE_ID:-com.rtsoft.AdvancedListener}"
CONFIGURATION="${CONFIGURATION:-Debug}"
DERIVED_DATA="${DERIVED_DATA:-build/DeviceSmokeDerivedData}"
SMOKE_LOG="${SMOKE_LOG:-build/ipad-two-person-events.jsonl}"
APP_STDOUT_LOG="${APP_STDOUT_LOG:-build/ipad-two-person-devicectl.log}"
LAUNCH_JSON="${LAUNCH_JSON:-build/ipad-two-person-launch.json}"
REMOTE_LOG_NAME="${REMOTE_LOG_NAME:-advanced-listener-two-person-smoke-${RUN_ID}.jsonl}"
STARTUP_SECONDS="${STARTUP_SECONDS:-8}"
SMOKE_SECONDS="${SMOKE_SECONDS:-60}"
SMOKE_FAIL_FAST_POLL_SECONDS="${SMOKE_FAIL_FAST_POLL_SECONDS:-5}"
SMOKE_POST_PLAYBACK_SETTLE_SECONDS="${SMOKE_POST_PLAYBACK_SETTLE_SECONDS:-20}"
SMOKE_SOURCE_LANGUAGE="${SMOKE_SOURCE_LANGUAGE:-en}"
SMOKE_TARGET_LANGUAGE="${SMOKE_TARGET_LANGUAGE:-ja}"
SMOKE_CAPTURE_PROFILE="${SMOKE_CAPTURE_PROFILE:-measurement}"
SMOKE_CONVERSATION_CONTEXT="${SMOKE_CONVERSATION_CONTEXT:-A tense conversation between husband Ken and wife Mika about a dinner reservation and their anniversary.}"
SMOKE_NAMES_TERMS="${SMOKE_NAMES_TERMS:-Mika, Ken}"
SMOKE_REFERENCE_MANIFEST="${SMOKE_REFERENCE_MANIFEST:-AdvancedListener/Resources/SmokeAudio/dialog-reference.json}"
SMOKE_SCORE_LOG="${SMOKE_SCORE_LOG:-1}"
SMOKE_SCORE_JSON="${SMOKE_SCORE_JSON:-${SMOKE_LOG%.jsonl}-score.json}"
SMOKE_MIN_SOURCE_ACCURACY="${SMOKE_MIN_SOURCE_ACCURACY:-55}"
SMOKE_MIN_TURN_SOURCE_ACCURACY="${SMOKE_MIN_TURN_SOURCE_ACCURACY:-45}"
SMOKE_SEMANTIC_JUDGE="${SMOKE_SEMANTIC_JUDGE:-0}"
SMOKE_REQUIRE_SEMANTIC_JUDGE="${SMOKE_REQUIRE_SEMANTIC_JUDGE:-0}"
SMOKE_MIN_SEMANTIC_ACCEPTABLE="${SMOKE_MIN_SEMANTIC_ACCEPTABLE:-95}"
SMOKE_MAX_STABLE_P95="${SMOKE_MAX_STABLE_P95:-3.0}"
SMOKE_MAX_ENTRY_GAP_SECONDS="${SMOKE_MAX_ENTRY_GAP_SECONDS:-35}"
SMOKE_MAX_AUDIO_CHUNK_GAP_SECONDS="${SMOKE_MAX_AUDIO_CHUNK_GAP_SECONDS:-12}"
SMOKE_FAIL_ON_FIRST_WORD_DROP="${SMOKE_FAIL_ON_FIRST_WORD_DROP:-1}"
if [[ -z "${SMOKE_SPEAKER_TEST_AUDIO_SEQUENCE:-}" ]]; then
  SMOKE_SPEAKER_TEST_AUDIO_SEQUENCE="two-person-${SMOKE_SOURCE_LANGUAGE}-${SMOKE_TARGET_LANGUAGE}"
fi
SMOKE_EXPECTED_PLAYED_COUNT="${SMOKE_EXPECTED_PLAYED_COUNT:-0}"
SMOKE_LATE_PLAYED_INDEX="${SMOKE_LATE_PLAYED_INDEX:-30}"
SMOKE_MIN_LATE_LIVE_ENTRY_EVENTS="${SMOKE_MIN_LATE_LIVE_ENTRY_EVENTS:-0}"
SMOKE_MIN_LATE_AUDIO_CHUNKS="${SMOKE_MIN_LATE_AUDIO_CHUNKS:-0}"
SMOKE_MIN_LATE_SOURCE_SIDE_ENTRY_EVENTS="${SMOKE_MIN_LATE_SOURCE_SIDE_ENTRY_EVENTS:-0}"
SMOKE_MIN_LATE_TARGET_SIDE_ENTRY_EVENTS="${SMOKE_MIN_LATE_TARGET_SIDE_ENTRY_EVENTS:-0}"
SMOKE_MIN_SOURCE_SIDE_SOURCE_ENTRIES="${SMOKE_MIN_SOURCE_SIDE_SOURCE_ENTRIES:-2}"
SMOKE_MIN_SOURCE_SIDE_TRANSLATION_ENTRIES="${SMOKE_MIN_SOURCE_SIDE_TRANSLATION_ENTRIES:-2}"
SMOKE_MIN_TARGET_SIDE_SOURCE_ENTRIES="${SMOKE_MIN_TARGET_SIDE_SOURCE_ENTRIES:-1}"
SMOKE_MIN_TARGET_SIDE_TRANSLATION_ENTRIES="${SMOKE_MIN_TARGET_SIDE_TRANSLATION_ENTRIES:-1}"
SMOKE_DISALLOW_RECONNECTS="${SMOKE_DISALLOW_RECONNECTS:-0}"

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

entry_count() {
  local lane="$1"
  local language="$2"
  local side="$3"

  jq -sr \
    --arg lane "$lane" \
    --arg language "$language" \
    --arg side "$side" \
    '[.[] | select(.event == "live.entry.finalized" and .lane == $lane and .language == $language and .side == $side) | .id] | unique | length' \
    "$SMOKE_LOG"
}

event_count() {
  local filter="$1"
  jq -sr "[.[] | select(${filter})] | length" "$SMOKE_LOG"
}

event_count_since() {
  local since_timestamp="$1"
  local filter="$2"
  jq -sr \
    --argjson since "$since_timestamp" \
    "[.[] | select((.timestamp // 0) >= \$since and (${filter}))] | length" \
    "$SMOKE_LOG"
}

session_count() {
  local side="$1"
  local source="$2"
  local target="$3"

  jq -sr \
    --arg side "$side" \
    --arg source "$source" \
    --arg target "$target" \
    '[.[] | select(.event == "listen.session.opened" and .kind == "transcription" and .side == $side and .source_language == $source and .target_language == $target)] | length' \
    "$SMOKE_LOG"
}

translation_session_count_for() {
  local side="$1"
  local source="$2"
  local target="$3"

  jq -sr \
    --arg side "$side" \
    --arg source "$source" \
    --arg target "$target" \
    '[.[] | select(.event == "listen.session.opened" and .kind == "translation" and .side == $side and .source_language == $source and .target_language == $target)] | length' \
    "$SMOKE_LOG"
}

entry_texts() {
  local lane="$1"
  local language="$2"
  local side="$3"

  jq -sr \
    --arg lane "$lane" \
    --arg language "$language" \
    --arg side "$side" \
    '[.[] | select((.event == "live.entry.created" or .event == "live.entry.updated" or .event == "live.entry.finalized") and .lane == $lane and .language == $language and .side == $side and (.text // "") != "") | .text] | unique | join("\n")' \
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

assert_text_contains_regex() {
  local text="$1"
  local regex="$2"
  local description="$3"

  if ! printf '%s\n' "$text" | grep -Eiq "$regex"; then
    echo "Expected ${description} to match /${regex}/." >&2
    echo "Actual text:" >&2
    printf '%s\n' "$text" >&2
    echo "Diagnostic log: $SMOKE_LOG" >&2
    exit 1
  fi
}

assert_exact_count() {
  local actual="$1"
  local expected="$2"
  local description="$3"

  if (( actual != expected )); then
    echo "Expected exactly ${expected} ${description}, saw ${actual}." >&2
    echo "Diagnostic log: $SMOKE_LOG" >&2
    exit 1
  fi
}

copy_device_log_to() {
  local destination="$1"

  mkdir -p "$(dirname "$destination")"
  rm -f "$destination"
  xcrun devicectl device copy from \
    --device "$DEVICE_ID" \
    --domain-type appDataContainer \
    --domain-identifier "$BUNDLE_ID" \
    --source "Documents/${REMOTE_LOG_NAME}" \
    --destination "$destination" >/dev/null 2>&1
}

fail_if_app_reported_errors() {
  local log_path="${1:-$SMOKE_LOG}"
  [[ -s "$log_path" ]] || return 0

  local recovered_vad_capability_error=false
  if jq -e 'select(.event == "live.transcription.manual_fallback_ready")' "$log_path" >/dev/null; then
    recovered_vad_capability_error=true
  fi
  if jq -e --argjson recovered_vad "$recovered_vad_capability_error" '
    select(.event == "connection.failed" or .event == "realtime.send.error" or .event == "realtime.receive.error" or .event == "realtime.server_error" or .event == "live.server_error" or .event == "phrase.server_error" or .event == "speaker_test.audio.failed") |
    select(($recovered_vad and .code == "invalid_value" and ((.error // "") | test("Turn detection is not supported"; "i"))) | not)
  ' "$log_path" >/tmp/advanced-listener-ipad-smoke-errors.$$; then
    if [[ "$log_path" != "$SMOKE_LOG" ]]; then
      mkdir -p "$(dirname "$SMOKE_LOG")"
      cp "$log_path" "$SMOKE_LOG"
      log_path="$SMOKE_LOG"
    fi
    echo "App reported smoke-test errors:" >&2
    cat /tmp/advanced-listener-ipad-smoke-errors.$$ >&2
    echo "Diagnostic log: $log_path" >&2
    rm -f /tmp/advanced-listener-ipad-smoke-errors.$$
    exit 1
  fi
  rm -f /tmp/advanced-listener-ipad-smoke-errors.$$
}

wait_for_smoke_run() {
  local elapsed=0
  local poll_interval="$SMOKE_FAIL_FAST_POLL_SECONDS"
  local partial_log
  local playback_completed_at=-1

  if (( poll_interval <= 0 )); then
    sleep "$SMOKE_SECONDS"
    return
  fi

  partial_log="$(dirname "$SMOKE_LOG")/.${REMOTE_LOG_NAME}.partial"
  rm -f "$partial_log"
  while (( elapsed < SMOKE_SECONDS )); do
    local sleep_for="$poll_interval"
    if (( elapsed + sleep_for > SMOKE_SECONDS )); then
      sleep_for=$((SMOKE_SECONDS - elapsed))
    fi
    sleep "$sleep_for"
    elapsed=$((elapsed + sleep_for))

    if copy_device_log_to "$partial_log" && [[ -s "$partial_log" ]]; then
      fail_if_app_reported_errors "$partial_log"
      if jq -e --arg sequence "$SMOKE_SPEAKER_TEST_AUDIO_SEQUENCE" 'select(.event == "speaker_test.audio.completed" and .sequence == $sequence)' "$partial_log" >/dev/null; then
        if (( playback_completed_at < 0 )); then
          playback_completed_at=$elapsed
        elif (( elapsed - playback_completed_at >= SMOKE_POST_PLAYBACK_SETTLE_SECONDS )); then
          break
        fi
      fi
    fi
  done
  rm -f "$partial_log"
}

require_command jq
if (( SMOKE_SCORE_LOG == 1 )); then
  require_command python3
fi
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
    --arg speakerSequence "$SMOKE_SPEAKER_TEST_AUDIO_SEQUENCE" \
    --arg sourceLanguage "$SMOKE_SOURCE_LANGUAGE" \
    --arg targetLanguage "$SMOKE_TARGET_LANGUAGE" \
    --arg captureProfile "$SMOKE_CAPTURE_PROFILE" \
    --arg conversationContext "$SMOKE_CONVERSATION_CONTEXT" \
    --arg namesTerms "$SMOKE_NAMES_TERMS" \
    '{
      ADVANCED_LISTENER_AUTO_START: "1",
      ADVANCED_LISTENER_AUDIO_CAPTURE_PROFILE: $captureProfile,
      ADVANCED_LISTENER_DIAGNOSTIC_LOG: "1",
      ADVANCED_LISTENER_SMOKE_LOG: $smokeLog,
      ADVANCED_LISTENER_SMOKE_LOG_TEXT: "1",
      ADVANCED_LISTENER_SPEAKER_TEST_AUDIO: "1",
      ADVANCED_LISTENER_SPEAKER_TEST_AUDIO_SEQUENCE: $speakerSequence,
      ADVANCED_LISTENER_SOURCE_LANGUAGE: $sourceLanguage,
      ADVANCED_LISTENER_TARGET_LANGUAGE: $targetLanguage,
      ADVANCED_LISTENER_CONVERSATION_MODE: "twoPerson",
      ADVANCED_LISTENER_CONVERSATION_CONTEXT: $conversationContext,
      ADVANCED_LISTENER_NAMES_TERMS: $namesTerms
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

echo "Waiting ${SMOKE_SECONDS}s while the iPad plays bundled ${SMOKE_SPEAKER_TEST_AUDIO_SEQUENCE} speaker-test audio..."
wait_for_smoke_run
cleanup

COPY_DESTINATION="$(dirname "$SMOKE_LOG")/${REMOTE_LOG_NAME}"
rm -f "$COPY_DESTINATION"

if ! copy_device_log_to "$COPY_DESTINATION"; then
  echo "Could not copy device log Documents/${REMOTE_LOG_NAME} from ${DEVICE_NAME}." >&2
  exit 1
fi

if [[ ! -f "$COPY_DESTINATION" ]]; then
  echo "Could not find copied device log at ${COPY_DESTINATION}" >&2
  exit 1
fi
mv "$COPY_DESTINATION" "$SMOKE_LOG"

if [[ ! -s "$SMOKE_LOG" ]]; then
  echo "Smoke diagnostic log was not copied: $SMOKE_LOG" >&2
  exit 1
fi

fail_if_app_reported_errors

if ! jq -e --arg sequence "$SMOKE_SPEAKER_TEST_AUDIO_SEQUENCE" 'select(.event == "speaker_test.audio.completed" and .sequence == $sequence)' "$SMOKE_LOG" >/dev/null; then
  echo "Bundled iPad speaker-test audio did not complete." >&2
  echo "Diagnostic log: $SMOKE_LOG" >&2
  exit 1
fi

played_count="$(
  jq -sr \
    --arg sequence "$SMOKE_SPEAKER_TEST_AUDIO_SEQUENCE" \
    '[.[] | select(.event == "speaker_test.audio.played" and .sequence == $sequence)] | length' \
    "$SMOKE_LOG"
)"
source_side_source_count="$(entry_count source "$SMOKE_SOURCE_LANGUAGE" sourceSpeaker)"
source_side_translation_count="$(entry_count translation "$SMOKE_TARGET_LANGUAGE" sourceSpeaker)"
target_side_source_count="$(entry_count source "$SMOKE_TARGET_LANGUAGE" targetSpeaker)"
target_side_translation_count="$(entry_count translation "$SMOKE_SOURCE_LANGUAGE" targetSpeaker)"
translation_session_count="$(event_count '.event == "listen.session.opened" and .kind == "translation"')"
transcription_session_count="$(event_count '.event == "listen.session.opened" and .kind == "transcription"')"
source_descriptor_count="$(session_count sourceSpeaker "$SMOKE_SOURCE_LANGUAGE" "$SMOKE_TARGET_LANGUAGE")"
source_translation_descriptor_count="$(translation_session_count_for sourceSpeaker "$SMOKE_SOURCE_LANGUAGE" "$SMOKE_TARGET_LANGUAGE")"
target_translation_descriptor_count="$(translation_session_count_for targetSpeaker "$SMOKE_TARGET_LANGUAGE" "$SMOKE_SOURCE_LANGUAGE")"
reconciliation_completed_count="$(event_count '.event == "live.reconciliation.completed"')"
translation_placeholder_count="$(event_count '.event == "live.translation.placeholder.created"')"
provisional_translation_ui_count="$(event_count '(.event == "live.entry.created" or .event == "live.entry.updated") and .reason == "realtime_translation_delta"')"
mismatch_warning_count="$(event_count '.event == "live.language.mismatch_warning"')"
reconnect_event_count="$(event_count '(.event | startswith("listen.reconnect."))')"
stream_ended_count="$(event_count '.event == "live.stream.ended" or .event == "live.session.closed"')"
expected_transcription_session_count=1
if jq -e 'select(.event == "live.transcription.manual_fallback_ready")' "$SMOKE_LOG" >/dev/null; then
  expected_transcription_session_count=2
fi

if (( translation_session_count != 2 )); then
  echo "Expected exactly two realtime translation sidecars in 2 People mode, saw ${translation_session_count}." >&2
  echo "Diagnostic log: $SMOKE_LOG" >&2
  exit 1
fi
if (( source_translation_descriptor_count != 1 || target_translation_descriptor_count != 1 )); then
  echo "Expected one correctly oriented realtime translator per speaker side, saw source=${source_translation_descriptor_count}, target=${target_translation_descriptor_count}." >&2
  echo "Diagnostic log: $SMOKE_LOG" >&2
  exit 1
fi
if (( transcription_session_count != expected_transcription_session_count )); then
  echo "Expected ${expected_transcription_session_count} transcription session openings including any server-VAD capability fallback, saw ${transcription_session_count}." >&2
  echo "Diagnostic log: $SMOKE_LOG" >&2
  exit 1
fi
if (( source_descriptor_count != expected_transcription_session_count )); then
  echo "Expected ${expected_transcription_session_count} sourceSpeaker transcription descriptor openings covering ${SMOKE_SOURCE_LANGUAGE} and ${SMOKE_TARGET_LANGUAGE}, saw ${source_descriptor_count}." >&2
  echo "Diagnostic log: $SMOKE_LOG" >&2
  exit 1
fi
assert_min_count "$reconciliation_completed_count" 2 "completed Sol reconciliations"
assert_min_count "$translation_placeholder_count" 2 "animated translation placeholders"
if (( provisional_translation_ui_count != 0 )); then
  echo "Expected realtime translator deltas to stay hidden, saw ${provisional_translation_ui_count} provisional translation UI entries." >&2
  echo "Diagnostic log: $SMOKE_LOG" >&2
  exit 1
fi
if (( mismatch_warning_count != 0 )); then
  echo "Expected no user-facing language mismatch warnings during normal 2 People routing, saw ${mismatch_warning_count}." >&2
  jq -c 'select(.event == "live.language.mismatch_warning")' "$SMOKE_LOG" >&2
  echo "Diagnostic log: $SMOKE_LOG" >&2
  exit 1
fi
if (( SMOKE_EXPECTED_PLAYED_COUNT > 0 )); then
  assert_exact_count "$played_count" "$SMOKE_EXPECTED_PLAYED_COUNT" "speaker-test played events for ${SMOKE_SPEAKER_TEST_AUDIO_SEQUENCE}"
fi
if (( SMOKE_DISALLOW_RECONNECTS == 1 )); then
  if (( reconnect_event_count != 0 || stream_ended_count != 0 )); then
    echo "Expected no reconnects or live stream endings during two-person smoke, saw ${reconnect_event_count} reconnect events and ${stream_ended_count} stream/session endings." >&2
    jq -c 'select((.event | startswith("listen.reconnect.")) or .event == "live.stream.ended" or .event == "live.session.closed")' "$SMOKE_LOG" >&2
    echo "Diagnostic log: $SMOKE_LOG" >&2
    exit 1
  fi
fi
if (( SMOKE_MIN_LATE_LIVE_ENTRY_EVENTS > 0 ||
      SMOKE_MIN_LATE_AUDIO_CHUNKS > 0 ||
      SMOKE_MIN_LATE_SOURCE_SIDE_ENTRY_EVENTS > 0 ||
      SMOKE_MIN_LATE_TARGET_SIDE_ENTRY_EVENTS > 0 )); then
  late_timestamp="$(
    jq -sr \
      --arg sequence "$SMOKE_SPEAKER_TEST_AUDIO_SEQUENCE" \
      --argjson lateIndex "$SMOKE_LATE_PLAYED_INDEX" \
      '[.[] | select(.event == "speaker_test.audio.played" and .sequence == $sequence and (((.index // "-1") | tonumber) >= $lateIndex)) | .timestamp] | min // empty' \
      "$SMOKE_LOG"
  )"
  if [[ -z "$late_timestamp" ]]; then
    echo "Could not find a speaker-test playback at or after index ${SMOKE_LATE_PLAYED_INDEX}." >&2
    echo "Diagnostic log: $SMOKE_LOG" >&2
    exit 1
  fi

  late_live_entry_events="$(event_count_since "$late_timestamp" '.event == "live.entry.created" or .event == "live.entry.updated" or .event == "live.entry.finalized"')"
  late_audio_chunks="$(event_count_since "$late_timestamp" '.event == "live.audio.chunk"')"
  assert_min_count "$late_live_entry_events" "$SMOKE_MIN_LATE_LIVE_ENTRY_EVENTS" "live entry events at/after playback index ${SMOKE_LATE_PLAYED_INDEX}"
  assert_min_count "$late_audio_chunks" "$SMOKE_MIN_LATE_AUDIO_CHUNKS" "live audio chunk diagnostics at/after playback index ${SMOKE_LATE_PLAYED_INDEX}"
  if (( SMOKE_MIN_LATE_SOURCE_SIDE_ENTRY_EVENTS > 0 )); then
    late_source_side_entry_events="$(event_count_since "$late_timestamp" '(.event == "live.entry.created" or .event == "live.entry.updated" or .event == "live.entry.finalized") and .side == "sourceSpeaker"')"
    assert_min_count "$late_source_side_entry_events" "$SMOKE_MIN_LATE_SOURCE_SIDE_ENTRY_EVENTS" "source-speaker live entry events at/after playback index ${SMOKE_LATE_PLAYED_INDEX}"
  fi
  if (( SMOKE_MIN_LATE_TARGET_SIDE_ENTRY_EVENTS > 0 )); then
    late_target_side_entry_events="$(event_count_since "$late_timestamp" '(.event == "live.entry.created" or .event == "live.entry.updated" or .event == "live.entry.finalized") and .side == "targetSpeaker"')"
    assert_min_count "$late_target_side_entry_events" "$SMOKE_MIN_LATE_TARGET_SIDE_ENTRY_EVENTS" "target-speaker live entry events at/after playback index ${SMOKE_LATE_PLAYED_INDEX}"
  fi
fi

assert_min_count "$source_side_source_count" "$SMOKE_MIN_SOURCE_SIDE_SOURCE_ENTRIES" "${SMOKE_SOURCE_LANGUAGE} source entries on the source speaker side"
assert_min_count "$source_side_translation_count" "$SMOKE_MIN_SOURCE_SIDE_TRANSLATION_ENTRIES" "${SMOKE_TARGET_LANGUAGE} translation entries on the source speaker side"
assert_min_count "$target_side_source_count" "$SMOKE_MIN_TARGET_SIDE_SOURCE_ENTRIES" "${SMOKE_TARGET_LANGUAGE} source entries on the target speaker side"
assert_min_count "$target_side_translation_count" "$SMOKE_MIN_TARGET_SIDE_TRANSLATION_ENTRIES" "${SMOKE_SOURCE_LANGUAGE} translation entries on the target speaker side"

if (( SMOKE_SCORE_LOG == 1 )); then
  if [[ ! -f "$SMOKE_REFERENCE_MANIFEST" ]]; then
    echo "Missing smoke reference manifest: $SMOKE_REFERENCE_MANIFEST" >&2
    echo "Run Scripts/make-varied-dialog-audio.sh before scoring two-person smoke logs." >&2
    exit 1
  fi

  score_args=(
    "$SCRIPT_DIR/score-two-person-smoke-log.py"
    --log "$SMOKE_LOG"
    --reference "$SMOKE_REFERENCE_MANIFEST"
    --sequence "$SMOKE_SPEAKER_TEST_AUDIO_SEQUENCE"
    --source-language "$SMOKE_SOURCE_LANGUAGE"
    --target-language "$SMOKE_TARGET_LANGUAGE"
    --score-json "$SMOKE_SCORE_JSON"
    --min-source-accuracy "$SMOKE_MIN_SOURCE_ACCURACY"
    --min-turn-source-accuracy "$SMOKE_MIN_TURN_SOURCE_ACCURACY"
    --min-semantically-acceptable "$SMOKE_MIN_SEMANTIC_ACCEPTABLE"
    --max-entry-gap "$SMOKE_MAX_ENTRY_GAP_SECONDS"
    --max-audio-chunk-gap "$SMOKE_MAX_AUDIO_CHUNK_GAP_SECONDS"
    --max-stable-p95 "$SMOKE_MAX_STABLE_P95"
  )
  if (( SMOKE_SEMANTIC_JUDGE == 1 || SMOKE_REQUIRE_SEMANTIC_JUDGE == 1 )); then
    score_args+=(--semantic-judge)
  fi
  if (( SMOKE_REQUIRE_SEMANTIC_JUDGE == 1 )); then
    score_args+=(--require-semantic-judge)
  fi
  if (( SMOKE_FAIL_ON_FIRST_WORD_DROP == 1 )); then
    score_args+=(--fail-on-first-word-drop)
  fi
  python3 "${score_args[@]}"
fi

echo "iPad two-person smoke run passed."
echo "Speaker-test played events: ${played_count}"
echo "Completed Sol reconciliations: ${reconciliation_completed_count}"
echo "Reconnect events: ${reconnect_event_count}; stream/session endings: ${stream_ended_count}"
echo "Diagnostic log: $SMOKE_LOG"
if (( SMOKE_SCORE_LOG == 1 )); then
  echo "Score summary: $SMOKE_SCORE_JSON"
fi
