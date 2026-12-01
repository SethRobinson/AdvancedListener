#!/usr/bin/env python3
"""Check a staged demo for missing speech, language flips and API errors."""
import argparse
import difflib
import importlib.util
import json
from pathlib import Path
import re
import unicodedata

ROOT=Path(__file__).resolve().parents[1]

def normalize(text):
    return re.sub(r'[^\w]', '', unicodedata.normalize('NFKC', text).lower())

def check(path, reference=None):
    spec=importlib.util.spec_from_file_location('capture',ROOT/'Scripts/capture-listening-demo.py')
    capture=importlib.util.module_from_spec(spec);spec.loader.exec_module(capture)
    if reference is None and (path.parent/'dialog.json').exists(): reference=path.parent/'dialog.json'
    expected_dialog = capture.DIALOG if reference is None else [(r['voice'], r.get('language', 'en' if r['voice']=='Daniel' else 'ja'), r['text']) for r in json.loads(reference.read_text())]
    events=[json.loads(line) for line in path.read_text().splitlines()]
    turns={};snapshot={};languages={};failures=[]
    for e in events:
        if e['event'] in ('connection.failed','live.reconciliation.failed','live.transcription.recovery.failed'):
            failures.append(e['event'])
        if e['event']=='live.canonical.turn':
            key=e['id'];language=e['source_language']
            if key in languages and languages[key]!=language:failures.append('Source/translation language flipped during capture')
            languages[key]=language;snapshot[key]=e
        if e['event']=='live.reconciliation.completed':
            turns=snapshot;snapshot={}
    # Natural pauses can yield several canonical bubbles for one scripted utterance.
    # Group only adjacent same-language bubbles; never reorder or discard text.
    timing_path=path.parent/"timing.json"
    metadata=json.loads(timing_path.read_text()) if timing_path.exists() else {}
    grouped=[]
    for turn in turns.values():
        if metadata.get('mode')=='twoPerson':
            expected_side='sourceSpeaker' if turn['source_language']==metadata['source_language'] else 'targetSpeaker'
            expected_target=metadata['target_language'] if expected_side=='sourceSpeaker' else metadata['source_language']
            if turn['side']!=expected_side or turn['target_language']!=expected_target:
                failures.append('Two-person speaker lane or translation direction is incorrect')
        if turn['target_language']==turn['source_language'] or not turn.get('translated_text','').strip():
            failures.append('Missing or misrouted translation bubble')
        if grouped and grouped[-1]['source_language']==turn['source_language']:
            grouped[-1]['source_text']+=' '+turn['source_text']
            grouped[-1]['translated_text']+=' '+turn['translated_text']
        else:
            grouped.append(dict(turn))
    if len(grouped)!=len(expected_dialog):failures.append(f'Expected {len(expected_dialog)} alternating utterances; got {len(grouped)}')
    for index,(e,(_,language,expected)) in enumerate(zip(grouped,expected_dialog)):
        similarity=difflib.SequenceMatcher(None,normalize(expected),normalize(e['source_text'])).ratio()
        if e['source_language']!=language:failures.append(f'Turn {index+1}: wrong source language')
        if e['target_language']==language or not e.get('translated_text','').strip():failures.append(f'Turn {index+1}: missing or misrouted translation')
        if similarity<.88:failures.append(f'Turn {index+1}: source resemblance {similarity:.1%}')
        if '電車がいいですね' in normalize(expected) and '電車がいいですね' not in normalize(e['source_text']):failures.append('Opening Japanese phrase missing')
        print(f'Turn {index+1}: {e["source_language"]} -> {e["target_language"]}, source resemblance {similarity:.1%}: {e["source_text"]}')
    if not any(e['event']=='audio.input.completed' for e in events):failures.append('Input audio did not complete')
    if failures:raise RuntimeError('; '.join(failures))
    print(f'PASS: all {len(expected_dialog)} scripted utterances and translations, no missing opening phrase, language swaps or API failures')

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('log',type=Path,nargs='?',default=ROOT/'build/listening-demo/retro/diagnostics.jsonl')
    parser.add_argument('--reference', type=Path)
    args=parser.parse_args()
    check(args.log, args.reference)
