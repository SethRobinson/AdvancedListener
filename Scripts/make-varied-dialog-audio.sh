#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
OUT_DIR="${OUT_DIR:-$REPO_DIR/AdvancedListener/Resources/SmokeAudio}"
ONLY_RESOURCE_BASE="${ONLY_RESOURCE_BASE:-}"
TMP_PARENT="$(cd "${TMPDIR:-/tmp}" && pwd -P)"
RUN_DIR="$(mktemp -d "$TMP_PARENT/advanced-listener-dialog.XXXXXXXX")"
TMP_DIR="$RUN_DIR/audio"
mkdir "$TMP_DIR"
REFERENCE_JSON="$OUT_DIR/dialog-reference.json"
SMOKE_AUDIO_FILELIST="${SMOKE_AUDIO_FILELIST:-$REPO_DIR/AdvancedListener/Resources/SmokeAudio.xcfilelist}"
SMOKE_AUDIO_OUTPUT_FILELIST="${SMOKE_AUDIO_OUTPUT_FILELIST:-$REPO_DIR/AdvancedListener/Resources/SmokeAudio-output.xcfilelist}"
TTS_PROVIDER="${TTS_PROVIDER:-${ELEVENLABS_API_KEY:+elevenlabs}}"
TTS_PROVIDER="${TTS_PROVIDER:-say}"
ELEVENLABS_MODEL_ID="${ELEVENLABS_MODEL_ID:-eleven_multilingual_v2}"
ELEVENLABS_ENGLISH_VOICE_NAME="${ELEVENLABS_ENGLISH_VOICE_NAME:-George}"
ELEVENLABS_JAPANESE_VOICE_NAME="${ELEVENLABS_JAPANESE_VOICE_NAME:-Imoko}"
ELEVENLABS_ENGLISH_VOICE_ID="${ELEVENLABS_ENGLISH_VOICE_ID:-}"
ELEVENLABS_JAPANESE_VOICE_ID="${ELEVENLABS_JAPANESE_VOICE_ID:-}"
export TTS_PROVIDER ELEVENLABS_MODEL_ID ELEVENLABS_ENGLISH_VOICE_NAME ELEVENLABS_JAPANESE_VOICE_NAME ONLY_RESOURCE_BASE
export ELEVENLABS_ENGLISH_VOICE_ID ELEVENLABS_JAPANESE_VOICE_ID

cleanup() {
  [[ "$RUN_DIR" == "$TMP_PARENT"/advanced-listener-dialog.???????? && -d "$RUN_DIR" && ! -L "$RUN_DIR" ]] || return 1
  rm -rf -- "$RUN_DIR/audio"
  rmdir "$RUN_DIR"
}
trap cleanup EXIT

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 69
  fi
}

require_command ffmpeg
require_command jq
require_command python3
if [[ "$TTS_PROVIDER" == "elevenlabs" ]]; then
  require_command curl
  if [[ -z "${ELEVENLABS_API_KEY:-}" ]]; then
    echo "TTS_PROVIDER=elevenlabs requires ELEVENLABS_API_KEY in the environment." >&2
    exit 69
  fi
else
  require_command say
fi

mkdir -p "$OUT_DIR"

decode_turn() {
  python3 -c 'import base64, sys; sys.stdout.write(base64.b64decode(sys.stdin.read()).decode("utf-8"))'
}

python3 - "$REFERENCE_JSON" <<'PY'
import json
import os
import sys
from pathlib import Path

provider = os.environ.get("TTS_PROVIDER", "say")
only_resource_base = os.environ.get("ONLY_RESOURCE_BASE", "")
english_voice = os.environ.get("ELEVENLABS_ENGLISH_VOICE_NAME", "George") if provider == "elevenlabs" else "Daniel"
japanese_voice = os.environ.get("ELEVENLABS_JAPANESE_VOICE_NAME", "Imoko") if provider == "elevenlabs" else "Kyoko"

turns = [
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "Mika, I said I'm sorry about dinner, but you changed the reservation without telling me.",
        "expected_translation": "ミカ、夕食のことは謝っただろ。でも予約を変えたなら教えてほしかった。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "ケン、予約を変えたんじゃないわ。あなたが記念日を忘れて、お店が閉まっていたのよ。",
        "expected_translation": "Ken, I did not change the reservation. You forgot our anniversary, and the restaurant closed."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "I didn't forget the anniversary; I forgot what date today was, which is different and still bad.",
        "expected_translation": "記念日を忘れたんじゃない。今日が何日かを忘れたんだ。違うけど、悪いのは認める。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "その言い訳、紙みたいに薄いわ。しかもあなた、上司を連れて帰ってきたでしょ。",
        "expected_translation": "That excuse is paper thin. And besides, you brought your boss home."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "He was already in the car, and I couldn't exactly say, get out, my wife might kill me.",
        "expected_translation": "彼はもう車に乗ってたんだ。降りてくれ、妻に殺されるかも、なんて言えなかった。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "私が怒ったのは上司じゃない。あなたが夕飯を作ったって嘘ついたことよ。",
        "expected_translation": "I am not angry about your boss. I am angry that you lied and said you cooked dinner."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "I bought rotisserie chicken. That counts as cooking if you walk home fast enough.",
        "expected_translation": "ロティサリーチキンを買ったんだ。急いで持って帰れば料理したことになるだろ。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "歩いたのは配達員でしょ。あなたはソファでゲームしてただけじゃない。",
        "expected_translation": "The delivery guy did the walking. You were just sitting on the sofa playing games."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "I was turning off the game when the rice started smoking like a damn volcano.",
        "expected_translation": "ゲームを切ろうとしてたら、ご飯がくそ火山みたいに煙を出し始めたんだ。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "火を弱めるだけでいいのに、なんで鍋にタオルを投げるのよ。",
        "expected_translation": "All you had to do was turn down the heat. Why did you throw a towel onto the pot?"
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "Because you yelled, do something, and apparently my brain chose laundry.",
        "expected_translation": "君が何とかしてって叫んだからだ。どうやら僕の脳は洗濯を選んだらしい。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "洗濯と言えば、あなたの靴下、洗濯機の前で二日間ストライキしてるわ。",
        "expected_translation": "Speaking of laundry, your socks have been on strike in front of the washer for two days."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "Those socks are queued. Your bras occupy the whole drying rack like government property.",
        "expected_translation": "あの靴下は順番待ちだ。君のブラは物干し全体を国有地みたいに占領してる。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "ブラに文句を言う前に、あなたのパンツを床から拾いなさい、もう最悪。",
        "expected_translation": "Before you complain about my bras, pick your underwear up off the floor. Seriously, this is awful."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "Fine, but you moved my tool bag and now the balcony shelf is still crooked.",
        "expected_translation": "わかったよ。でも君が工具袋を動かしたから、ベランダの棚がまだ曲がってるんだ。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "工具袋は玄関にあったわ。私がどかしたのは、あなたの五万円のギターエフェクターよ。",
        "expected_translation": "The tool bag was by the door. What I moved was your fifty-thousand-yen guitar pedal."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "It was not fifty thousand yen; it was forty-eight thousand, and it was on sale.",
        "expected_translation": "五万円じゃない。四万八千円だ。それにセールだった。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "セールなら許されると思うな、この馬鹿。家計アプリを見てないの？",
        "expected_translation": "Do not think a sale makes it okay, you idiot. Have you even looked at the budget app?"
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "I saw it, which is why I transferred money back before you saw it.",
        "expected_translation": "見たよ。だから君が見る前にお金を戻したんだ。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "それを世間では隠蔽って呼ぶのよ。可愛い言い方をしてもダメ。",
        "expected_translation": "People call that a cover-up. Giving it a cute name does not make it better."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "You hid the credit card in a cookbook called Light Salads, so let's not act innocent.",
        "expected_translation": "君だってライトサラダって料理本にクレジットカードを隠しただろ。無実みたいな顔はやめよう。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "だってあなた、サラダの本なんか一生開かないでしょ。完璧な金庫よ。",
        "expected_translation": "Because you will never open a salad cookbook in your life. It is the perfect safe."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "I opened it once and found your emergency chocolate behind the kale chapter.",
        "expected_translation": "一度開いたら、ケールの章の後ろに君の非常用チョコを見つけたぞ。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "それは非常食よ。あなたが皿を洗わずに寝た夜の精神安定剤。",
        "expected_translation": "That is emergency food. It keeps me sane on nights when you go to bed without washing the dishes."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "I washed half the dishes before your mother called and interrogated me about my life plan.",
        "expected_translation": "君のお母さんが電話して僕の人生設計を尋問する前に、皿は半分洗ったよ。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "母はあなたが好きなの。だから三時間だけ質問したのよ。",
        "expected_translation": "My mother likes you. That is why she only questioned you for three hours."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "Three hours is not affection, Mika. That's a hostage situation with tea.",
        "expected_translation": "三時間は愛情じゃないよ、ミカ。あれはお茶付きの人質事件だ。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "お茶を出したのは礼儀よ。あなたは途中で寝たふりしたじゃない。",
        "expected_translation": "Serving tea was polite. You pretended to sleep halfway through."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "I wasn't pretending; her story about the neighbor's curtains knocked me unconscious.",
        "expected_translation": "ふりじゃなかった。隣人のカーテンの話で意識が飛んだんだ。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "その後であなた、私の母をラスボスって呼んだ。聞こえてたわよ。",
        "expected_translation": "After that, you called my mother the final boss. I heard you."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "I said she has final boss energy, which is honestly a compliment.",
        "expected_translation": "ラスボス級の迫力があるって言ったんだ。正直、褒め言葉だよ。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "ゲーム用語で褒めても無駄。謝るならちゃんと謝って。",
        "expected_translation": "Complimenting her with game words does not help. If you are sorry, apologize properly."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "Okay. I'm sorry I forgot the date, burned the rice, and invited my boss into the blast radius.",
        "expected_translation": "わかった。日付を忘れて、ご飯を焦がして、上司を爆心地に招いたことを謝る。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "それでいいの。私も、あなたのエフェクターを押し入れに隠してごめん。",
        "expected_translation": "That is better. I am sorry too for hiding your guitar pedal in the closet."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "Wait, you hid it in the closet? I tore apart the laundry room like an idiot.",
        "expected_translation": "待って、押し入れに隠したのか。僕は馬鹿みたいに洗濯室をひっくり返したんだぞ。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "知ってる。静かになったから、ちょっと面白かった。",
        "expected_translation": "I know. It got quiet, so it was a little funny."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "You are evil, and somehow I still want to make you pancakes tomorrow.",
        "expected_translation": "君は意地悪だ。それでもなぜか明日パンケーキを作ってあげたい。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "焦がしたら許さない。でも、チョコ入りなら考えてあげる。",
        "expected_translation": "I will not forgive you if you burn them. But if they have chocolate chips, I will consider it."
    },
    {
        "language": "en",
        "speaker": "husband",
        "local_voice": "Daniel",
        "local_rate": 184,
        "text": "Deal. And I'll book the anniversary redo myself, no boss, no smoke, no bullshit.",
        "expected_translation": "決まりだ。それから記念日のやり直しは僕が予約する。上司なし、煙なし、くだらない嘘もなし。"
    },
    {
        "language": "ja",
        "speaker": "wife",
        "local_voice": "Kyoko",
        "local_rate": 174,
        "text": "よし。じゃあ今日は仲直りして、まずそのクソ鍋を一緒に洗いましょう。",
        "expected_translation": "Good. Then let us make up tonight, and first let us wash that damn pot together."
    },
]

per_language_index = {"en": 0, "ja": 0}
manifest_turns = []
for order, turn in enumerate(turns):
    language = turn["language"]
    default_local_voice = "Daniel" if language == "en" else "Kyoko"
    default_local_rate = 184 if language == "en" else 174
    provider_voice = english_voice if language == "en" else japanese_voice
    turn["local_voice"] = turn.get("local_voice") or turn.pop("voice", default_local_voice)
    turn["local_rate"] = turn.get("local_rate") or turn.pop("rate", default_local_rate)
    turn["voice"] = provider_voice if provider == "elevenlabs" else turn["local_voice"]
    turn["voice_provider"] = provider
    per_language_index[language] += 1
    clip_index = per_language_index[language]
    resource_base = f"dialog-{language}-{clip_index:02d}"
    manifest_turns.append({
        "order": order,
        "clip_index": clip_index,
        "resource_base": resource_base,
        **turn,
    })

if per_language_index != {"en": 20, "ja": 20}:
    raise SystemExit(f"Expected 20 English and 20 Japanese turns, got {per_language_index}")

path = Path(sys.argv[1])
if only_resource_base and path.exists():
    existing = json.loads(path.read_text(encoding="utf-8"))
    existing_by_resource = {turn.get("resource_base"): turn for turn in existing.get("turns", [])}
    for turn in manifest_turns:
        if turn["resource_base"] == only_resource_base:
            continue
        prior = existing_by_resource.get(turn["resource_base"], {})
        if prior.get("voice"):
            turn["voice"] = prior["voice"]
        if prior.get("voice_provider"):
            turn["voice_provider"] = prior["voice_provider"]

providers = {turn.get("voice_provider") for turn in manifest_turns if turn.get("voice_provider")}
manifest_provider = next(iter(providers)) if len(providers) == 1 else "mixed"
manifest = {
    "name": "realistic-husband-wife-fight",
    "description": "Alternating English husband and Japanese wife argument turns for two-person listener smoke tests.",
    "voice_provider": manifest_provider,
    "turns": manifest_turns,
}

path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PY

render_source() {
  local language="$1"
  local voice="$2"
  local rate="$3"
  local resource_base="$4"
  local text="$5"
  local stem="$TMP_DIR/${resource_base}"
  local out="${stem}.aiff"

  if say -v "$voice" -r "$rate" "$text" -o "$out" 2>/dev/null; then
    :
  else
    say -r "$rate" "$text" -o "$out"
  fi

  echo "$out"
}

resolve_elevenlabs_voice_id() {
  local language="$1"
  local configured_id
  local configured_name
  local voices_json="$TMP_DIR/elevenlabs-voices.json"

  if [[ "$language" == "en" ]]; then
    configured_id="$ELEVENLABS_ENGLISH_VOICE_ID"
    configured_name="$ELEVENLABS_ENGLISH_VOICE_NAME"
  else
    configured_id="$ELEVENLABS_JAPANESE_VOICE_ID"
    configured_name="$ELEVENLABS_JAPANESE_VOICE_NAME"
  fi

  if [[ -n "$configured_id" ]]; then
    printf '%s' "$configured_id"
    return
  fi

  if [[ ! -s "$voices_json" ]]; then
    curl --fail --silent --show-error \
      -H "xi-api-key: ${ELEVENLABS_API_KEY}" \
      "https://api.elevenlabs.io/v1/voices" \
      -o "$voices_json"
  fi

  local resolved_id
  resolved_id="$(
    jq -r --arg name "$configured_name" '
      (.voices // [])
      | (
          map(select((.name // "" | ascii_downcase) == ($name | ascii_downcase)))
          + map(select((.name // "" | ascii_downcase | startswith($name | ascii_downcase))))
        )
      | .[0].voice_id // empty
    ' "$voices_json"
  )"

  if [[ -z "$resolved_id" ]]; then
    echo "Could not find ElevenLabs voice named '$configured_name' for language '$language'." >&2
    if [[ "$language" == "en" ]]; then
      echo "Set ELEVENLABS_ENGLISH_VOICE_ID or choose an English voice returned by the ElevenLabs account." >&2
    else
      echo "Set ELEVENLABS_JAPANESE_VOICE_ID or choose a Japanese voice returned by the ElevenLabs account." >&2
    fi
    exit 70
  fi

  printf '%s' "$resolved_id"
}

render_source_elevenlabs() {
  local language="$1"
  local voice="$2"
  local resource_base="$3"
  local text="$4"
  local voice_id
  local request_json="$TMP_DIR/${resource_base}-request.json"
  local mp3="$TMP_DIR/${resource_base}.mp3"

  voice_id="$(resolve_elevenlabs_voice_id "$language")"
  jq -cn \
    --arg text "$text" \
    --arg model "$ELEVENLABS_MODEL_ID" \
    '{
      text: $text,
      model_id: $model,
      voice_settings: {
        stability: 0.42,
        similarity_boost: 0.78,
        style: 0.35,
        use_speaker_boost: true
      }
    }' > "$request_json"

  curl --fail --silent --show-error \
    -X POST \
    -H "xi-api-key: ${ELEVENLABS_API_KEY}" \
    -H "Content-Type: application/json" \
    --data-binary "@$request_json" \
    "https://api.elevenlabs.io/v1/text-to-speech/${voice_id}?output_format=mp3_44100_128" \
    -o "$mp3"

  echo "$mp3"
}

render_quality() {
  local source="$1"
  local resource_base="$2"
  local quality="$3"
  local output="$OUT_DIR/${resource_base}-${quality}.wav"

  case "$quality" in
    clean)
      ffmpeg -hide_banner -loglevel error -y \
        -i "$source" \
        -ac 1 -ar 24000 -sample_fmt s16 \
        "$output"
      ;;
    room)
      ffmpeg -hide_banner -loglevel error -y \
        -i "$source" \
        -filter_complex "[0:a]volume=0.70,highpass=f=120,lowpass=f=6200,aecho=0.6:0.35:90|170:0.14|0.07,acompressor=threshold=-24dB:ratio=2.2:attack=15:release=150[out]" \
        -map "[out]" -ac 1 -ar 24000 -sample_fmt s16 \
        "$output"
      ;;
    noisy)
      ffmpeg -hide_banner -loglevel error -y \
        -i "$source" \
        -filter_complex "[0:a]volume=0.42,highpass=f=180,lowpass=f=4600,aecho=0.6:0.30:120|260:0.18|0.08[speech];anoisesrc=color=pink:amplitude=0.020:d=12[noise];[speech][noise]amix=inputs=2:duration=first:weights='1 0.65',alimiter=limit=0.92[out]" \
        -map "[out]" -ac 1 -ar 24000 -sample_fmt s16 \
        "$output"
      ;;
    *)
      echo "Unknown quality: $quality" >&2
      exit 70
      ;;
  esac
}

while IFS= read -r encoded_turn; do
  decoded_turn="$(printf '%s' "$encoded_turn" | decode_turn)"
  language="$(printf '%s' "$decoded_turn" | jq -r '.language')"
  voice="$(printf '%s' "$decoded_turn" | jq -r '.voice')"
  local_voice="$(printf '%s' "$decoded_turn" | jq -r '.local_voice')"
  local_rate="$(printf '%s' "$decoded_turn" | jq -r '.local_rate')"
  resource_base="$(printf '%s' "$decoded_turn" | jq -r '.resource_base')"
  text="$(printf '%s' "$decoded_turn" | jq -r '.text')"

  if [[ "$TTS_PROVIDER" == "elevenlabs" ]]; then
    source="$(render_source_elevenlabs "$language" "$voice" "$resource_base" "$text")"
  else
    source="$(render_source "$language" "$local_voice" "$local_rate" "$resource_base" "$text")"
  fi
  for quality in clean room noisy; do
    render_quality "$source" "$resource_base" "$quality"
  done
done < <(
  jq -r \
    --arg only "$ONLY_RESOURCE_BASE" \
    '.turns[] | select($only == "" or .resource_base == $only) | @base64' \
    "$REFERENCE_JSON"
)

if [[ "$OUT_DIR" == "$REPO_DIR/AdvancedListener/Resources/SmokeAudio" ]]; then
  (
    cd "$REPO_DIR"
    find AdvancedListener/Resources/SmokeAudio -maxdepth 1 -type f | sort | sed 's#^#$(SRCROOT)/#'
  ) > "$SMOKE_AUDIO_FILELIST"
  (
    cd "$REPO_DIR"
    find AdvancedListener/Resources/SmokeAudio -maxdepth 1 -type f \
      | sort \
      | sed 's#^AdvancedListener/Resources/SmokeAudio/#$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/SmokeAudio/#'
  ) > "$SMOKE_AUDIO_OUTPUT_FILELIST"
fi

echo "Generated husband/wife argument smoke audio in $OUT_DIR"
echo "Reference manifest: $REFERENCE_JSON"
if [[ "$OUT_DIR" == "$REPO_DIR/AdvancedListener/Resources/SmokeAudio" ]]; then
  echo "Xcode input file list: $SMOKE_AUDIO_FILELIST"
  echo "Xcode output file list: $SMOKE_AUDIO_OUTPUT_FILELIST"
fi
