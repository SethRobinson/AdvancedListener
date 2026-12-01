#!/usr/bin/env python3
"""Record real 1 Person or 2 People listening with staged speech. Uses paid OpenAI APIs.
Requires an environment API key (or explicit --keychain-service), ffmpeg,
and a prebuilt simulator app. Captures and private diagnostics stay in build/.
"""
import argparse
import difflib
import re
import unicodedata
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import time
import wave

ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / 'build/listening-demo'
BUNDLE = 'com.rtsoft.AdvancedListener'
SCENES = {
    'retro': {
        'source': 'ja', 'target': 'en', 'mode': 'standard',
        'context': 'A fictional couple argues about his retro computers taking over their home. She asks for a divorce and makes him choose. He chooses the machines.',
        'dialog': [
            ('cedar', 'en', "Don't unplug the beige computer. It forgets the time when it gets cold."),
            ('marin', 'ja', 'もう離婚したい。私とその機械、どっちを選ぶの？'),
            ('cedar', 'en', 'The machines. This room feels right when all their little lights are on.'),
        ],
    },
    'french': {
        'source': 'fr', 'target': 'en', 'mode': 'twoPerson',
        'context': 'At a radio repair shop, a French-speaking repairer and an English-speaking customer discuss restoring his father’s old radio while preserving its scratched tuning knob.',
        'dialog': [
            ('coral', 'fr', 'Vous voulez vraiment faire réparer ce vieux poste ?'),
            ('ash', 'en', "Yes. It only picks up one station, but it's the one my father listened to."),
            ('coral', 'fr', 'Alors, on garde aussi le bouton abîmé ?'),
            ('ash', 'en', 'Yes. He marked his favorite station with that scratch.'),
        ],
    },
}
DIALOG = SCENES['retro']['dialog']


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--app', type=Path, default=ROOT / 'build/DemoCapture/Build/Products/Debug-iphonesimulator/AdvancedListener.app')
    parser.add_argument('--keychain-service')
    parser.add_argument('--scene', choices=SCENES, default='retro')
    parser.add_argument('--voices-dir', type=Path)
    parser.add_argument('--large-captions', action='store_true')
    args = parser.parse_args()
    global WORK
    WORK = WORK / args.scene
    scene = SCENES[args.scene]
    args.voices_dir = args.voices_dir or ROOT / "build/demo-voices" / args.scene
    key = os.environ.get('OPENAI_API_KEY') or os.environ.get('ADVANCED_LISTENER_API_KEY')
    if not key and args.keychain_service:
        key = subprocess.check_output(['security', 'find-generic-password', '-s', args.keychain_service, '-w'], text=True).strip()
    if not key:
        raise RuntimeError('Supply OPENAI_API_KEY through the environment')
    if not args.app.exists():
        raise RuntimeError('Build the simulator app first or specify --app')
    WORK.mkdir(parents=True, exist_ok=True)
    pcm = bytearray(bytes(24000 * 2 * 3))
    manifest = []
    generated = json.loads((args.voices_dir / 'manifest.json').read_text())
    for i, (voice, language, text) in enumerate(scene["dialog"]):
        if generated[i]['text'] != text or generated[i]['voice'] != voice:
            raise RuntimeError('Regenerate OpenAI demo voices to match the current script')
        normalize=lambda s: re.sub(r'[^\w]','',unicodedata.normalize('NFKC',s).lower())
        similarity=difflib.SequenceMatcher(None,normalize(text),normalize(generated[i]['generated_transcript'])).ratio()
        if similarity < .88: raise RuntimeError(f'OpenAI voice turn {i+1} did not follow the script; regenerate it')
        wav = args.voices_dir / f'turn-{i}.wav'
        with wave.open(str(wav)) as audio:
            data = audio.readframes(audio.getnframes())
        manifest.append({'voice': voice, 'language': language, 'text': text, 'start': len(pcm)/48000, 'duration': len(data)/48000})
        pcm.extend(data)
        pcm.extend(bytes(24000 * 2 * 3))
    pcm.extend(bytes(24000 * 2 * 4))
    speech = WORK / 'conversation.wav'
    with wave.open(str(speech), 'wb') as audio:
        audio.setparams((1, 2, 24000, 0, 'NONE', 'not compressed'))
        audio.writeframes(pcm)
    (WORK / 'dialog.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2))
    duration = len(pcm)/48000
    print(f'Prepared {duration:.1f}s staged conversation', flush=True)
    runtimes = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'runtimes', '--json']))['runtimes']
    compatible = [r for r in runtimes if r.get('isAvailable') and r['name'].startswith('iOS ') and any(d['productFamily']=='iPad' for d in r.get('supportedDeviceTypes', []))]
    runtime = max(compatible, key=lambda r: tuple(map(int,r['version'].split('.'))))
    devices = [d for d in runtime['supportedDeviceTypes'] if d['productFamily']=='iPad']
    device = next((d for d in devices if '11-inch' in d['name']), devices[0])
    device_id = None
    recorder = None
    logpath = None
    env = {k:v for k,v in os.environ.items() if not k.startswith(('SIMCTL_CHILD_', 'ADVANCED_LISTENER_', 'OPENAI_', 'ELEVENLABS_'))}
    try:
        device_id = subprocess.check_output(['xcrun','simctl','create','Advanced Listener Video Demo',device['identifier'],runtime['identifier']], text=True).strip()
        run('xcrun','simctl','boot',device_id)
        run('xcrun','simctl','bootstatus',device_id,'-b', stdout=subprocess.DEVNULL)
        run('xcrun','simctl','ui',device_id,'appearance','light')
        run('xcrun','simctl','status_bar',device_id,'override','--time','9:41','--dataNetwork','wifi','--wifiMode','active','--wifiBars','3','--batteryState','charged','--batteryLevel','100')
        run('xcrun','simctl','install',device_id,str(args.app))
        container = Path(subprocess.check_output(['xcrun','simctl','get_app_container',device_id,BUNDLE,'data'],text=True).strip())
        documents = container / 'Documents'
        documents.mkdir(exist_ok=True)
        shutil.copyfile(speech,documents / 'conversation.wav')
        logpath = documents / 'demo.jsonl'
        # Larger captions improve readability in the movie’s enlarged live view.
        preferences = container / 'Library/Preferences' / (BUNDLE + '.plist')
        run('defaults', 'write', str(preferences), 'transcriptFontSize', '-float', '24')
        settings = {'API_KEY':key,'KEYCHAIN_SERVICE':'com.rtsoft.AdvancedListener.video-demo', 'AUDIO_FILE':str(documents / 'conversation.wav'), 'AUTO_START':'1','SOURCE_LANGUAGE':scene['source'],'TARGET_LANGUAGE':scene['target'],'CONVERSATION_MODE':scene['mode'],'SMOKE_LOG':str(logpath),'SMOKE_LOG_TEXT':'1','CONVERSATION_CONTEXT':scene['context']}
        if args.large_captions: settings["DEMO_LARGE_CAPTIONS"] = "1"
        for name,value in settings.items():
            env['SIMCTL_CHILD_ADVANCED_LISTENER_'+name] = value
        run('xcrun','simctl','launch','--stdout='+str(WORK/'app-stdout.log'),'--stderr='+str(WORK/'app-stderr.log'),device_id,BUNDLE,env=env,stdout=subprocess.DEVNULL)
        time.sleep(1) # Let the app launch before starting the encoder.
        recorder = subprocess.Popen(['xcrun','simctl','io',device_id,'recordVideo','--codec=h264','--force',str(WORK/'raw.mov')],stderr=subprocess.PIPE,text=True)
        for line in recorder.stderr:
            if 'Recording started' in line:
                break
        else:
            raise RuntimeError('Recorder failed to start')
        recorded_at = time.time()
        deadline = time.monotonic()+duration+65
        completed_at = None
        while time.monotonic()<deadline:
            time.sleep(1)
            events = [json.loads(line) for line in logpath.read_text().splitlines()] if logpath.exists() else []
            if any(e['event']=='connection.failed' for e in events):
                raise RuntimeError('App connection failed; inspect ignored diagnostic log')
            if any(e['event']=='audio.input.completed' for e in events):
                completed_at = completed_at or time.monotonic()
                if time.monotonic()-completed_at>10:
                    break
        else:
            raise RuntimeError('Audio did not complete before deadline')
        run('xcrun','simctl','io',device_id,'screenshot',str(WORK/'final.png'),stdout=subprocess.DEVNULL)
        recorder.send_signal(signal.SIGINT)
        recorder.wait(timeout=30)
        recorder = None
        start = next(e['timestamp'] for e in events if e['event']=='audio.input.started')
        end = next(e['timestamp'] for e in events if e['event']=='audio.input.completed')
        (WORK/'timing.json').write_text(json.dumps({'recorded_at':recorded_at,'audio_start_offset':start-recorded_at,'audio_elapsed':end-start,'audio_duration':duration,'scene':args.scene,'mode':scene['mode'],'source_language':scene['source'],'target_language':scene['target']},indent=2))
        print('Real listening capture complete',flush=True)
    finally:
        # Register cleanup before any launch; copy failure must not leave Listen active.
        if device_id:
            subprocess.run(['xcrun','simctl','terminate',device_id,BUNDLE],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        if recorder and recorder.poll() is None:
            recorder.send_signal(signal.SIGINT)
            try:
                recorder.wait(timeout=30)
            except subprocess.TimeoutExpired:
                recorder.kill()
                recorder.wait()
        try:
            if logpath and logpath.exists():
                shutil.copyfile(logpath,WORK/'diagnostics.jsonl')
        finally:
            if device_id:
                for action in ('shutdown','delete'):
                    subprocess.run(['xcrun','simctl',action,device_id],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)

if __name__=='__main__':
    signal.signal(signal.SIGTERM,lambda *_: (_ for _ in ()).throw(KeyboardInterrupt()))
    main()
