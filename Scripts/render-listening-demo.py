#!/usr/bin/env python3
"""Render a landscape listening showcase with licensed music and real app timing.
Requires ffmpeg and Pillow. The soundtrack must be downloaded separately; see
 docs/MEDIA-CREDITS.md. No network calls, credentials, or uploads in this editor.
"""
import json
import math
from pathlib import Path
import subprocess
from PIL import Image, ImageDraw, ImageFont

ROOT=Path(__file__).resolve().parents[1]
WORK=ROOT/'build/listening-demo'
OUT=ROOT/'docs/media'
W,H,FPS=1920,1080,30
NAVY,TEAL,WHITE,MUTED='#091823','#57e3ca','#f5f8fb','#a6bbc7'
FONTS=Path('/System/Library/Fonts/Supplemental')

def font(size,bold=False):
    return ImageFont.truetype(str(FONTS/('Arial Bold.ttf' if bold else 'Arial.ttf')),size)

def run(*args):subprocess.run(args,check=True)

def base():
    im=Image.new('RGB',(W,H),NAVY);d=ImageDraw.Draw(im)
    for x in range(40,W,70):
        for y in range(40,H,70):d.ellipse((x,y,x+2,y+2),fill='#19323d')
    return im

def text(d,xy,words,size,color=WHITE,bold=False):
    d.text(xy,words,font=font(size,bold),fill=color,spacing=16)

def waveform(d,cx,cy,scale=1,phase=0):
    for i in range(17):
        height=scale*(25+125*math.exp(-((i-8)/5)**2)*(.48+.52*abs(math.sin(i*.75+phase))))
        x=cx+(i-8)*scale*20
        d.rounded_rectangle((x-5*scale,cy-height/2,x+5*scale,cy+height/2),radius=5*scale,fill=TEAL)

def card(ending=False,phase=0):
    im=base();d=ImageDraw.Draw(im)
    text(d,(120,100),'ADVANCED LISTENER',34,TEAL,True)
    waveform(d,1510,415,1.7,phase)
    if ending:
        text(d,(120,280),'Build Advanced Listener\nin Xcode.',84,bold=True)
        text(d,(125,535),'iPhone, iPad & Mac  /  Free source  /  MIT',34,MUTED)
        text(d,(125,620),'Bring your own OpenAI API key.',32)
        text(d,(125,675),'API usage can cost about US$5/hour or more.',29,MUTED)
        text(d,(125,810),'Created by Seth A. Robinson',27,TEAL)
        text(d,(125,890),'Music: “Life of Riley” by Kevin MacLeod (incompetech.com)',23,MUTED)
        text(d,(125,930),'CC BY 4.0 · creativecommons.org/licenses/by/4.0/ · excerpt, fades and volume ducking',21,MUTED)
    else:
        text(d,(120,300),'Listen quietly.\nTalk face to face.',100,bold=True)
        text(d,(125,610),'Live captions in two languages.',39,TEAL)
        text(d,(125,765),'English + Japanese  /  French + English  /  Sound on',31,MUTED)
        text(d,(125,925),'Real app capture. Prerecorded OpenAI voices. No edited captions.',24,MUTED)
    return im

COMMON=['-c:v','libx264','-preset','medium','-crf','23','-pix_fmt','yuv420p','-r',str(FPS),'-an']

def title(name, duration):
    encoder=subprocess.Popen(['ffmpeg','-v','error','-y','-f','rawvideo','-pix_fmt','rgb24','-s',f'{W}x{H}','-r',str(FPS),'-i','pipe:0','-vf',f'fade=t=in:d=0.25,fade=t=out:st={duration-.25}:d=0.25',*COMMON,str(WORK/f'{name}.mp4')],stdin=subprocess.PIPE)
    try:
        for frame in range(round(duration*FPS)):
            if name=='bridge':
                im=base();d=ImageDraw.Draw(im)
                text(d,(120,100),'2 PEOPLE MODE',34,TEAL,True)
                text(d,(120,320),'Now, face to face.\nFrench + English.',90,bold=True)
                text(d,(125,660),'A customer brings his father’s radio in for repair.',34,MUTED)
                waveform(d,1530,420,1.4,frame/FPS*2.5)
            else: im=card(name=='outro',frame/FPS*2.5)
            encoder.stdin.write(im.tobytes())
    finally: encoder.stdin.close();encoder.wait()
    if encoder.returncode:raise RuntimeError('Title encoding failed')

def render_scene(name):
    folder=WORK/name
    run('python3',str(ROOT/'Scripts/check-listening-demo.py'),str(folder/'diagnostics.jsonl'))
    timing=json.loads((folder/'timing.json').read_text())
    dialog=json.loads((folder/'dialog.json').read_text())
    trim=max(0,timing['audio_start_offset']-.5)
    events=[json.loads(line) for line in (folder/'diagnostics.jsonl').read_text().splitlines()]
    last_caption=max(e['timestamp'] for e in events if e['event']=='live.reconciliation.completed')-timing['recorded_at']
    length=math.ceil((max(timing['audio_start_offset']+timing['audio_elapsed'],last_caption)+4-trim)*FPS)/FPS
    pace=timing['audio_elapsed']/timing['audio_duration']
    offset=timing['audio_start_offset']-trim
    if name=='retro':
        im=base();d=ImageDraw.Draw(im)
        text(d,(42,45),'ADVANCED LISTENER',28,TEAL,True)
        text(d,(42,126),'Follow the\nconversation.',48,bold=True)
        text(d,(44,265),'They keep talking.\nYou read along.',25,MUTED)
        d.rounded_rectangle((42,350,472,395),radius=14,fill='#123b43')
        text(d,(65,360),'1 PERSON  /  SILENT',23,TEAL,True)
        d.rounded_rectangle((37,411,477,1045),radius=18,fill='#284b58')
        text(d,(530,53),'ENGLISH + JAPANESE',27,TEAL,True)
        text(d,(1375,56),'Enlarged from the app',24,MUTED)
        text(d,(548,110),'HEARD',24,bold=True);text(d,(1230,110),'TRANSLATION',24,bold=True)
        d.rounded_rectangle((523,149,1887,973),radius=18,fill='#284b58')
        text(d,(535,1008),'Real app · Actual timing · Fictional OpenAI voices',23,MUTED)
        im.save(folder/'layout.png')
        inputs=['-ss',str(trim),'-i',str(folder/'raw.mov'),'-loop','1','-i',str(folder/'layout.png')]
        filters=("[0:v]tpad=stop_mode=clone:stop_duration=8,fps=30,setpts=PTS-STARTPTS,split[full][detail];"
                 "[full]scale=430:-2:flags=lanczos[app];"
                 "[detail]crop=1668:1000:0:'min(1100,490+max(0,t-22)*35)',scale=1350:810:flags=lanczos[zoom];"
                 "[1:v][app]overlay=42:416[preview];[preview][zoom]overlay=530:156:shortest=1[v]")
    else:
        for language in ('fr','en'):
            im=base();d=ImageDraw.Draw(im)
            text(d,(70,28),'2 PEOPLE  /  FRENCH + ENGLISH',27,TEAL,True)
            d.rounded_rectangle((64,84,686,982),radius=18,fill='#284b58')
            text(d,(790,65),'Talk face to face.',64,bold=True)
            text(d,(794,155),'One device. A view for each person.',31,MUTED)
            text(d,(798,230),'FRENCH SPEAKER → ENGLISH' if language=='fr' else 'ENGLISH SPEAKER → FRENCH',26,TEAL,True)
            d.rounded_rectangle((783,278,1847,884),radius=18,fill='#284b58')
            text(d,(798,955),'Near side · Enlarged from the app' if language=='fr' else 'Far side · Rotated here for easy reading',25,MUTED)
            text(d,(70,1012),'Actual app orientation',24,MUTED)
            text(d,(798,1012),'Real app · Actual timing · New OpenAI voices',23,MUTED)
            im.save(folder/f'layout-{language}.png')
        switches=[offset+row['start']*pace for row in dialog]
        english=f'between(t,{switches[1]},{switches[2]})+gte(t,{switches[3]})'
        inputs=['-ss',str(trim),'-i',str(folder/'raw.mov'),'-loop','1','-i',str(folder/'layout-fr.png'),'-loop','1','-i',str(folder/'layout-en.png')]
        filters=("[0:v]tpad=stop_mode=clone:stop_duration=8,fps=30,setpts=PTS-STARTPTS,split=3[full][near][far];"
                 "[full]scale=610:-2:flags=lanczos[app];"
                 "[near]crop=1668:940:0:1440,scale=1050:592:flags=lanczos[n];"
                 "[far]crop=1668:940:0:60,hflip,vflip,scale=1050:592:flags=lanczos[f];"
                 f"[1:v][2:v]overlay=enable='{english}'[bg];[bg][app]overlay=70:90[preview];"
                 f"[preview][n]overlay=790:285[p];[p][f]overlay=790:285:enable='{english}':shortest=1[v]")
    run('ffmpeg','-v','error','-y',*inputs,'-filter_complex',filters,'-map','[v]','-t',str(length),*COMMON,str(WORK/f'{name}.mp4'))
    return {'length':length,'pace':pace,'offset':offset,'folder':folder}

def make_poster(movie, poster, timestamp):
    run('ffmpeg','-v','error','-y','-ss',str(timestamp),'-i',str(movie),'-frames:v','1',str(poster))
    with Image.open(poster) as frame:
        preview = frame.convert('RGB')
    draw = ImageDraw.Draw(preview)
    # Back the play control with a solid surface so it reads over either app pane.
    draw.rounded_rectangle((790, 470, 1130, 610), radius=70, fill=NAVY, outline=TEAL, width=6)
    draw.polygon([(839, 504), (839, 576), (897, 540)], fill=TEAL)
    draw.text((928, 540), 'Play', font=font(60, bold=True), fill=WHITE, anchor='lm')
    preview.save(poster)


def main():
    OUT.mkdir(parents=True,exist_ok=True)
    music=WORK/'life-of-riley.mp3'
    if not music.exists():raise RuntimeError('Download the licensed soundtrack in docs/MEDIA-CREDITS.md')
    retro=render_scene('retro');french=render_scene('french')
    intro,bridge,outro=3,3,6
    for name,duration in [('intro',intro),('bridge',bridge),('outro',outro)]:title(name,duration)
    parts=['intro','retro','bridge','french','outro']
    (WORK/'edit.txt').write_text(''.join(f"file '{name}.mp4'\n" for name in parts))
    run('ffmpeg','-v','error','-y','-f','concat','-safe','0','-i',str(WORK/'edit.txt'),'-c','copy',str(WORK/'picture.mp4'))
    french_start=intro+retro['length']+bridge
    total=french_start+french['length']+outro
    filters=(f"[1:a]atempo={1/retro['pace']},loudnorm=I=-16:TP=-2:LRA=8,aresample=48000,adelay={int((intro+retro['offset'])*1000)}:all=1,apad[v1];"
             f"[2:a]atempo={1/french['pace']},loudnorm=I=-16:TP=-2:LRA=8,aresample=48000,adelay={int((french_start+french['offset'])*1000)}:all=1,apad[v2];"
             "[v1][v2]amix=inputs=2:normalize=0,asplit[voice][side];"
             f"[3:a]atrim=0:{total},asetpts=PTS-STARTPTS,loudnorm=I=-24:TP=-6:LRA=8,aresample=48000,afade=t=in:d=0.7,afade=t=out:st={total-2.5}:d=2.5[music];"
             '[music][side]sidechaincompress=threshold=0.015:ratio=7:attack=10:release=450[ducked];'
             '[voice][ducked]amix=inputs=2:duration=longest:normalize=0,alimiter=limit=0.93[a]')
    run('ffmpeg','-v','error','-y','-i',str(WORK/'picture.mp4'),'-i',str(retro['folder']/'conversation.wav'),'-i',str(french['folder']/'conversation.wav'),'-i',str(music),'-filter_complex',filters,'-map','0:v','-map','[a]','-c:v','copy','-c:a','aac','-ar','48000','-ac','2','-b:a','128k','-t',str(total),'-map_metadata','-1','-movflags','+faststart',str(OUT/'listening-demo.mp4'))
    make_poster(OUT/'listening-demo.mp4', OUT/'listening-demo-poster.png', french_start+french['length']-3)
    info={'duration_seconds':total,'french_scene_start':french_start,'retro_duration':retro['length'],'french_duration':french['length'],'bytes':(OUT/'listening-demo.mp4').stat().st_size}
    (WORK/'edit-info.json').write_text(json.dumps(info,indent=2));print(json.dumps(info))

if __name__=='__main__':main()
