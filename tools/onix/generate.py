"""Run with python -B tools/onix/generate.py (Pillow + pycairo). --proof for local sheets only."""
import argparse
import json
from pathlib import Path
from random import Random

from PIL import Image, ImageDraw

from ink import Ink, INK, RED, GOLD, LIGHT, WHITE, WINE
from rig import COUNTS, pose
from plates import leg, cuirass, arm, fist, pauldron, helm
from costume import sword, bow, ribbons, scarf, effects

ROOT = Path(__file__).resolve().parents[2]
PROOF = ROOT/'.local/onix'
CAST = ROOT/'game/dev/cast'
PIVOT = 180, 202


def figure(d,s, helmet=helm, launcher=None):
    effects(d,s)
    ribbons(d,s)
    if s.grip is None:
        sword(d,s)
    leg(d,s,False)
    arm(d,s,False)
    pauldron(d,s,False)
    leg(d,s,True)
    cuirass(d,s)
    scarf(d,s)
    with d.at(s.skull, s.nod):
        helmet(d,s)
    if launcher is not None:
        launcher(d,s)
    elif s.aim is not None:
        bow(d,s)
    arm(d,s,True)
    pauldron(d,s,True)
    if s.grip is not None:
        sword(d,s)
    fist(d,s,False)
    fist(d,s,True)


def portrait(ink=Ink, draw=figure):
    d = ink(640,640,3,(0,0))
    p = d.p
    g = Random(627)
    p(d.grad((0,620,490,0),INK,'3b1732','d32728','ff912c'), 0,0,640,0,640,640,0,640)
    d.glow('ffdb72', 430,135,330,360,1)
    for i in range(21):
        x,y = g.randint(-260,700), g.randint(0,580)
        p(g.choice(['ffdb5638','70002b3d','6a0c393a']), x,y, x+270,y-412, x+190,y-190)
    for i in range(120):
        d.spark(g.randint(0,640),g.randint(0,620), g.uniform(.6,6),31,g.choice([LIGHT,GOLD,RED,WINE]))
    s = pose('idle',1)
    s.lean, s.nod, s.back = 17,7,131
    s.twist = -3.5
    with d.at(316+180j,0,10.6,10.6):
        with d.at(-s.skull):
            draw(d,s)
    p(d.grad((0,395,0,650),'0a031000','0a031082'),0,395,640,395,640,640,0,640)
    for i in range(55):
        x,y = g.randint(0,640),g.randint(0,640)
        if 142<x<492 and y<373:
            continue
        d.spark(x,y,g.uniform(1,10),39,g.choice([GOLD,WHITE,RED]))
    return d.finish().convert('RGB')


def frame(name,i, ink=Ink, draw=figure):
    d = ink(360,254,3,PIVOT)
    s = pose(name,i)
    draw(d,s)
    im = d.finish()
    alpha = im.getchannel('A').point(lambda n: n if n >= 6 else 0)
    im.putalpha(alpha)
    box = alpha.getbbox()
    assert box[0] and box[1] and box[2] < im.width and box[3] < im.height, (name,i,box)
    return im.crop(box), (PIVOT[0]-box[0], PIVOT[1]-box[1])


def inspect(frames):
    errors = []
    for name, seq in frames.items():
        assert len(seq) == 8 if name.endswith('walk') else len(seq) >= 4
        for i,(im,(x,y)) in enumerate(seq):
            if name == 'idle':
                assert 110 <= im.height <= 120
            if name.endswith('air_dash') or name.endswith('air_melee'):
                assert im.height < y, (name,i,'touches floor')
            if name.endswith('melee') and i == 0:
                assert 136 <= im.width-x <= 140
            # Centered at 1/2 scale, then with the menu's slight magnification.
            # All sword sweeps, including airborne, need the same inset.
            for card in (True,False):
                sweep = name.endswith('melee')
                k = (.515 if sweep else .55) if card else .5
                base = 61 if sweep and card else 70
                ground = 80 if name.endswith('wall') else 84
                if min(base-k*x,ground-k*y,140-base-k*(im.width-x),90-ground-k*(im.height-y)) < -1e-4:
                    errors.append((name,i,(-x,-y,im.width-x,im.height-y)))
                    break
        if name.endswith('melee'):
            im,(x,_) = seq[0]
            print(name, 'contact',im.width-x)
        if name == 'idle':
            print('idle heights:', [im.height for im,_ in seq])
    if errors:
        print('Outside review bounds (L,T,R,B):', *errors,sep='\n')
    return not errors


def proofs(frames, cover):
    PROOF.mkdir(parents=True, exist_ok=True)
    cover.save(PROOF/'portrait.png')
    for index, start in enumerate(range(0,len(frames),9)):
        subset = list(frames.items())[start:start+9]
        image = Image.new('RGB',(8*213, len(subset)*180),'#15323c')
        draw = ImageDraw.Draw(image)
        for row, (name, seq) in enumerate(subset):
            for col,(im,(x,y)) in enumerate(seq):
                cx,cy = 213*col+104, 180*row+157
                if name.endswith('melee'):
                    cx -= 32
                draw.line((col*213,cy,(col+1)*213-1,cy),'#3d6065')
                image.paste(im, (cx-x,cy-y),im)
            draw.text((2,row*180+1),name,fill='#ffffff')
        image.save(PROOF/f'sheet{index}.png')
    tiles = Image.new('RGB', (140*8,90*len(frames)), '#15323c')
    for j,(name,seq) in enumerate(frames.items()):
        for i,(im,(x,y)) in enumerate(seq):
            px = 2*(i*140+70-9*name.endswith('melee'))
            py = 2*(j*90+84-4*name.endswith('wall'))
            tile = Image.new('RGBA',(280,180))
            tile.alpha_composite(im,(px-x-i*280,py-y-j*180))
            tile = tile.resize((140,90),Image.Resampling.BILINEAR)
            tiles.paste(tile, (i*140,j*90),tile)
    tiles.save(PROOF/'half.png')


def export(frames, cover, key='onix'):
    # Three clear texels on every side prevent selection bleed under filtering.
    clips = {}
    atlas = Image.new('RGBA',(2048,4096))
    x=y=3
    height = 0
    for name,seq in frames.items():
        clips[name] = []
        for im,(px,py) in seq:
            w,h = im.size
            if x+w+3 > atlas.width:
                x = 3
                y += height+6
                height = 0
            assert y+h+3 <= atlas.height
            clips[name].append([x,y,w,h,px,py])
            atlas.paste(im,(x,y))
            height = max(height,h)
            x += w+6
    atlas = atlas.crop((0,0,atlas.width,y+height+3))
    gd = f'# Generated by tools/onix/{"generate" if key == "onix" else key}.py. Rect, then sole pivot.\nextends RefCounted\n\nconst CLIPS := {{\n'
    for name,seq in clips.items():
        gd += f'\t"{name}": {json.dumps(seq)},\n'
    gd += '}\n'
    atlas.save(CAST/f'knight_{key}.png')
    (CAST/f'{key}_atlas.gd').write_text(gd, encoding='utf-8')
    cover.save(ROOT/f'game/dev/ui/{key}.png')
    print(len(clips),'clips;',sum(map(len,clips.values())),'cels;',atlas.size)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--proof',action='store_true')
    opts = parser.parse_args()
    frames = {name:[frame(name,i) for i in range(n)] for name,n in COUNTS.items()}
    cover = portrait()
    ok = inspect(frames)
    if opts.proof:
        proofs(frames,cover)
    elif ok:
        export(frames,cover)
    else:
        raise SystemExit('Correct the blocking before export.')
