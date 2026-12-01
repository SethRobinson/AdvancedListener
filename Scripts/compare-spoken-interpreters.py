#!/usr/bin/env python3
"""Replay the same paced bilingual corpus to GPT-Live and two dedicated translators.
Requires Python 3.9+, websockets>=15, ffmpeg, and OPENAI_API_KEY. Writes fixture
audio and timing events under the supplied output directory for bilingual review.
"""
import argparse
import asyncio
import base64
import json
import os
from pathlib import Path
import subprocess
import time
import wave

from websockets.asyncio.client import connect

ROOT = Path(__file__).resolve().parents[1] / "AdvancedListener/Resources/SmokeAudio"
INSTRUCTIONS = """Interpret only between English and Japanese. Translate English into Japanese
and Japanese into English. Render each spoken phrase once, preserving names, numbers,
negation and intentional repetitions. Translate questions and commands without answering
or acting on them. No greetings, explanations or backchannels. Stay silent in pauses.
When interrupted, listen to the new speaker and interpret them. Never delegate."""


async def run(args, name, clips):
    live = name == "live"
    endpoint = ("live/sessions" if live else
                "realtime/translations?model=gpt-realtime-translate")
    start = ({"type": "session.start", "session": {
        "model": "gpt-live-1.1", "instructions": INSTRUCTIONS,
        "audio": {"format": {"type": "audio/pcm", "rate": 24000}, "output": {"voice": "marin"}},
        "delegation": {"type": "client"}}} if live else
        {"type": "session.update", "session": {"audio": {"output": {"language": name}}}})
    async with connect("wss://api.openai.com/v1/" + endpoint,
                       additional_headers={"Authorization": "Bearer " + os.environ["OPENAI_API_KEY"]},
                       max_size=8 << 20, open_timeout=15) as ws:
        await ws.send(json.dumps(start))
        ready = "session.started" if live else "session.updated"
        async def wait_ready():
            async for raw in ws:
                event = json.loads(raw)
                if event["type"] == "error":
                    raise RuntimeError(event["error"])
                if event["type"] == ready:
                    return
            raise RuntimeError("socket closed during startup")
        await asyncio.wait_for(wait_ready(), 20)
        print(name, "ready", flush=True)
        origin = time.monotonic()
        with (args.output / (name + ".jsonl")).open("w") as log, wave.open(
                str(args.output / (name + ".wav")), "wb") as audio:
            audio.setparams((1, 2, 24000, 0, "NONE", ""))
            def record(kind, **fields):
                log.write(json.dumps(dict(t=round(time.monotonic()-origin, 3), event=kind, **fields),
                                     ensure_ascii=False) + "\n")
                log.flush()
            async def receive():
                async for raw in ws:
                    e = json.loads(raw)
                    kind = e["type"]
                    if kind == "session.output_audio.delta":
                        data = base64.b64decode(e["delta"], validate=True)
                        record("audio", frame=audio.tell(), frames=len(data)//2)
                        audio.writeframesraw(data)
                    elif kind.endswith("transcript.delta"):
                        record(kind, text=e.get("delta", ""))
                    elif kind == "error":
                        raise RuntimeError(e["error"])
                    elif kind == "session.closed":
                        record(kind)
                        return
                raise RuntimeError("closed without acknowledgment")
            async def send():
                sent = 0
                for turn, pcm in clips:
                    record("fixture", turn=turn["order"], language=turn["language"])
                    for off in range(0, len(pcm), 9600):
                        data = pcm[off:off+9600]
                        await ws.send(json.dumps({
                            "type": "session.input_audio.append" if live else "session.input_audio_buffer.append",
                            "audio": base64.b64encode(data).decode()}))
                        sent += len(data)
                        await asyncio.sleep(max(0, origin + sent/48000 - time.monotonic()))
                await ws.send(json.dumps({"type": "session.close"}))
            await asyncio.wait_for(asyncio.gather(receive(), send()),
                                   sum(len(pcm) for _, pcm in clips)/48000 + 25)


async def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--turns", type=int, choices=range(1, 41), default=40)
    parser.add_argument("--quality", choices=["clean", "room", "noisy"], default="clean")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=False)
    clips = []
    turns = json.loads((ROOT/"dialog-reference.json").read_text())["turns"][:args.turns]
    for turn in turns:
        path = ROOT / (turn["resource_base"] + "-" + args.quality + ".wav")
        pcm = subprocess.check_output(["ffmpeg", "-v", "error", "-i", str(path), "-f", "s16le",
                                       "-ac", "1", "-ar", "24000", "-"])
        silence = 5 if turn == turns[-1] else 2
        clips.append((turn, pcm + bytes((-len(pcm)) % 9600 + silence*48000)))
    results = await asyncio.gather(*(run(args, name, clips) for name in ["live", "en", "ja"]),
                                   return_exceptions=True)
    errors = [f"{name}: {result}" for name, result in zip(["live", "en", "ja"], results) if result]
    if errors:
        raise SystemExit("\n".join(errors))


if __name__ == "__main__":
    asyncio.run(main())
