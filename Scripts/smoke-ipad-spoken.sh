#!/usr/bin/env bash
# Exercise the installed Debug app on a physical device using its saved API key.
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-interpreter}
case "$mode" in interpreter|en|ja) ;; *) echo 'Usage: smoke-ipad-spoken.sh interpreter|en|ja' >&2; exit 64;; esac
scenario=${2:-dialog}
case "$scenario" in dialog|quick-reply|sustained) ;; *) echo 'Expected dialog, quick-reply or sustained' >&2; exit 64;; esac
device=${DEVICE_ID:?Set DEVICE_ID to your connected device identifier (xcrun devicectl list devices)}
bundle=com.rtsoft.AdvancedListener
run="spoken-$mode-$(date +%s)-$$"
mkdir -p build
launch="build/$run-launch.json"
fixture="spoken-smoke-fixture.wav"
log="build/$run.jsonl"
cleanup() {
  if [[ -s "$launch" ]]; then
    Scripts/terminate-device-listen.sh "$device" "$launch"
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
# Leave time for startup, playback of each translation, and an open-mic echo tail.
audio=AdvancedListener/Resources/SmokeAudio
english="$audio/dialog-en-01-clean.wav"
japanese="$audio/dialog-ja-01-clean.wav"
gap=3
if [[ "$scenario" == quick-reply ]]; then
  english="build/$run-en.aiff"
  japanese="build/$run-ja.aiff"
  say -v Daniel -o "$english" 'Did you say fifteen or fifty?'
  say -v Kyoko -o "$japanese" '五十です。十五ではありません。'
  gap=0.15
fi
if [[ "$scenario" == sustained ]]; then
  # Ten alternating turns, including clean, room and noisy examples.
  sequence="build/$run-inputs.txt"
  : > "$sequence"
  for pair in 01-clean 02-room 03-noisy 04-clean 05-room; do
    for language in en ja; do
      printf "file '%s/%s/dialog-%s-%s.wav'\n" "$PWD" "$audio" "$language" "$pair" >> "$sequence"
    done
  done
  ffmpeg -y -loglevel error -f concat -safe 0 -i "$sequence" -af 'adelay=3500:all=1,apad=pad_dur=5' -ar 24000 -ac 1 "build/$fixture"
else
  ffmpeg -y -loglevel error -i "$english" -i "$japanese" \
    -filter_complex "[0:a]aresample=24000,adelay=3500:all=1,apad=pad_dur=$gap[a];[1:a]aresample=24000,apad=pad_dur=5[b];[a][b]concat=n=2:v=0:a=1[out]" \
    -map '[out]' -ac 1 -c:a pcm_s16le "build/$fixture"
fi
xcrun devicectl device copy to --device "$device" --domain-type appDataContainer --domain-identifier "$bundle" \
  --source "build/$fixture" --destination "Documents/$fixture"
envjson=$(jq -cn --arg mode "$mode" --arg log "~/Documents/$run.jsonl" --arg fixture "$fixture" \
  '{ADVANCED_LISTENER_AUTO_START:"1", ADVANCED_LISTENER_SOURCE_LANGUAGE:"en", ADVANCED_LISTENER_TARGET_LANGUAGE:"ja",
    ADVANCED_LISTENER_LIVE_SPEECH:$mode, ADVANCED_LISTENER_DUPLEX_TEST_AUDIO:$fixture,
    ADVANCED_LISTENER_SMOKE_LOG:$log, ADVANCED_LISTENER_SMOKE_LOG_TEXT:"1", ADVANCED_LISTENER_CONVERSATION_MODE:"twoPerson"}')
xcrun devicectl device process launch --device "$device" --terminate-existing --json-output "$launch" --environment-variables "$envjson" "$bundle"
duration=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "build/$fixture")
sleep "$(awk -v d="$duration" 'BEGIN { print int(d) + 13 }')"
for attempt in 1 2 3; do
  if xcrun devicectl device copy from --device "$device" --domain-type appDataContainer --domain-identifier "$bundle" \
       --source "Documents/$run.jsonl" --destination "$log"; then break; fi
  [[ "$attempt" != 3 ]] || exit 1
  rm -f "$log"
  sleep 1
done
echo "$log"
jq -se --arg mode "$mode" --arg scenario "$scenario" '
  any(.[]; .event=="live.speech.fixture_finished") and
  any(.[]; .event=="live.speech.played" and (.output==(if $mode=="interpreter" then "bilingual" else $mode end))) and
  (all(.[]; .event!="connection.failed" and .event!="live.speech.playback_failed" and .event!="audio.input.stalled")) and
  ([.[]|select(.event=="live.speech.caption")|.text]|join("") |
     (if $scenario=="quick-reply" then
        (($mode=="ja" or test("fifty|50";"i")) and ($mode=="en" or test("十五|15|５０|五十")))
      elif $mode=="ja" then test("[ぁ-んァ-ヶ]") elif $mode=="en" then test("reservation|anniversary|restaurant";"i")
      else test("[ぁ-んァ-ヶ]") and test("reservation|anniversary|restaurant";"i") end))
' "$log"
