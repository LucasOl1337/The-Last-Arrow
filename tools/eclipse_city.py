"""Bake the Eclipse play plane at 120 px/tile. The static mesh, the atlas
of breakable cells and the spawn tests all use the same grid from maps.gd.
Run with python3 -I tools/eclipse_city.py [1 3 4 5]."""
from pathlib import Path
from random import Random
import re, sys, math
from PIL import Image, ImageDraw, ImageFilter, ImageEnhance, ImageOps

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT/'tools/eclipse_src'
OUT = ROOT/'game/dev/maps/eclipse'
GRID = (ROOT/'game/sim/maps.gd').read_text()
MATERIALS = Image.open(SRC/'pedra.png').convert('RGB')
# Vertical sample and repeat period of each carved frieze (x, y, width, height).
CUTS = [(48, 29, 292, 154), (117, 186, 312, 169), (50, 357, 306, 175),
        (108, 534, 237, 173), (17, 711, 399, 174)]
STAGES = (1, 3, 4, 5)
LIGHT = ['#ffdeb0','#ffac64','#bfeef5','#93ffeb','#f6d488']
STONE = ['#202939','#301d2b','#1c2a3a','#152c37','#1f1a2d']
T = 120
W,H = T*32,T*18
RES = Image.Resampling.LANCZOS


def stage_material(n):
    if n == 3 and (SRC/'pedra_rosacea.png').is_file():
        im = Image.open(SRC/'pedra_rosacea.png').convert('RGB')
        # Clean two-bay gothic cathedral frieze (calm slate + restrained teal/gold inlay).
        return im.crop((208, 0, 668, im.height))
    if n == 5 and (SRC/'pedra_eclipse.png').is_file():
        im = Image.open(SRC/'pedra_eclipse.png').convert('RGB')
        # Calm celestial obsidian-basalt ashlar with subtle antique-gold corona rim.
        return im.crop((220, 0, 880, im.height))
    x, y, w, h = CUTS[n - 1]
    return MATERIALS.crop((x, y, x + w, y + h))


def stage_lower_material(n, material):
    if n in (3, 5):
        # Lower masonry courses without repeating the bright top walking cornice inside pillars.
        h = material.height
        return material.crop((0, round(h * 0.28), material.width, h))
    return material


def pattern(source, width, height, aspect):
    n = max(1, round(width/(height*aspect)))
    strip = Image.new('RGB', (width,height))
    for j in range(n):
        x = round(j*width/n)
        strip.paste(source.resize((round((j+1)*width/n)-x,height), RES), (x,0))
    return strip


def debris(material, kind, rim, rng, n):
    if n in (3, 5):
        # Cohesive architectural fragile stone matching each stage's carved masonry.
        base_crop = material.crop((0, round(material.height * 0.14), min(material.width, round(material.height * 1.15)), material.height))
        tile = ImageEnhance.Brightness(base_crop.resize((T, T), RES)).enhance(0.84 if kind == 'x' else 0.78).convert('RGBA')
        d = ImageDraw.Draw(tile, 'RGBA')
        edge_col = '#13202e' if n == 3 else '#140f20'
        glow_outer = '#2898b0' if n == 3 else '#b56e28'
        glow_mid = '#78e8ff' if n == 3 else '#f5be63'
        glow_core = '#e8ffff' if n == 3 else '#fff5c8'
        if kind == 'x':
            # Subtle fragile fractured stone: clean beveled slab with crisp luminous hairline cracks.
            d.rectangle((0, 0, T - 1, T - 1), outline=edge_col, width=4)
            d.line((4, 3, T - 4, 3), rim, 4)
            d.rectangle((6, 9, T - 7, T - 9), outline='#0d121ecc', width=2)
            s = rng.randrange(36, 82)
            paths = [
                [(s, 4), (s - 12, 34), (s + 4, 52), (s - 8, 82), (s + 6, T - 4)],
                [(s - 12, 34), (16, 48), (4, 42)],
                [(s + 4, 52), (96, 62), (T - 4, 54)],
            ]
            for path in paths:
                for w, c in [(7, '#0c0d18d8'), (4, glow_outer), (2, glow_core)]:
                    d.line(path, c, w, joint='curve')
            d.polygon([(s - 6, 3), (s + 6, 3), (s - 2, 12)], '#0c0d18')
        else:
            # Breakable keystone masonry: recessed dark stone frame, corner fault lines, glowing seal.
            d.rectangle((0, 0, T - 1, T - 1), outline=edge_col, width=5)
            d.rectangle((8, 8, T - 9, T - 9), fill='#152130aa' if n == 3 else '#181224aa', outline='#4a647a' if n == 3 else '#7a5c3d', width=2)
            d.rectangle((16, 16, T - 17, T - 17), outline=edge_col, width=3)
            # Four clean stress fractures radiating from the central carved seal.
            for pt in [(18, 18), (T - 18, 18), (18, T - 18), (T - 18, T - 18)]:
                mid = ((60 + pt[0]) // 2 + rng.randint(-4, 4), (60 + pt[1]) // 2 + rng.randint(-4, 4))
                d.line([(60, 60), mid, pt], '#0b0c16e0', 6)
                d.line([(60, 60), mid, pt], glow_outer, 2)
            # Carved diamond keystone seal in the center.
            for r, c in [(22, '#0c0d18'), (17, glow_outer), (11, glow_mid), (5, glow_core)]:
                d.polygon([(60, 60 - r), (60 + r, 60), (60, 60 + r), (60 - r, 60)], c)
            d.line((4, 3, T - 4, 3), rim, 3)
        return tile
    tile = material.resize((T,T),RES).convert('RGBA')
    d = ImageDraw.Draw(tile)
    if kind=='x':
        # Porcelain fissures and a luminous split rim, never the metal cross-brace.
        d.rectangle((0,0,T-1,T-1),outline='#3a151b',width=4)
        d.line((3,3,T-3,3),'#ffc28a',6)
        s = rng.randrange(32,80)
        for path in [[(s,0),(s-18,29),(s+6,39),(s-10,66),(s+12,75),(s-4,T)],
                     [(s-10,66),(28,72),(9,60),(0,70)],[(s+6,39),(88,46),(103,31),(T,40)]]:
            for w,c in [(14,'#1a101a'),(8,'#d04422'),(3,'#fff4ac')]: d.line(path,c,w,joint='curve')
        d.polygon([(s-8,0),(s+8,0),(s-4,13)],'#1a101a')
    else:
        d.rectangle((0,0,T-1,T-1),fill='#291e2b',outline='#110e19',width=4)
        for i in range(5):
            x=i*22+7
            d.rectangle((x,5,x+17,T-7),fill='#684236',outline='#976044',width=2)
        for pts in [[(7,7),(112,112)],[(7,112),(112,7)]]:
            d.line(pts,'#1c1824',21);d.line(pts,'#bb7850',12);d.line(pts,'#533644',6)
        for x,y in [(10,10),(110,10),(10,110),(110,110)]:d.ellipse((x-5,y-5,x+5,y+5),rim)
        for r,c in [(30,'#1e1221'),(24,'#de7350'),(16,'#351723'),(8,'#ffe9a3')]:
            d.polygon([(60,60-r),(60+r,60),(60,60+r),(60-r,60)],c)
    return tile


def stage(n):
    level=f'eclipse_{n}'
    rows=re.findall(r'"([.#xb=-]{32})"', GRID.split(f'"{level}": [',1)[1].split(']',1)[0])
    assert len(rows)==18
    rim,stone=LIGHT[n-1],STONE[n-1]
    rng=Random(1650+n)
    material=stage_material(n)
    lower_mat=stage_lower_material(n, material)
    w,h=material.size
    # The art is a soft distant plane. Reserve edge contrast for playable ground.
    sky=Image.open(SRC/f'ceu{n}.png').convert('RGB')
    sky=ImageEnhance.Contrast(sky).enhance([.89,.76,.84,.95,.89][n-1])
    sky=ImageEnhance.Color(sky).enhance(.94)
    sky=ImageOps.fit(sky,(1672,950),method=RES)
    sky.save(OUT/f'{level}_bg.webp',quality=96,method=5)
    plane=Image.new('RGBA',(W,H)); trim=Image.new('RGBA',plane.size)
    pieces=Image.new('RGBA',(8*T,4*T)); count=0
    pen=ImageDraw.Draw(trim)
    def at(i,j):return rows[j%18][i%32]
    def run(i,j):
        end=i+1
        while end<32 and at(end,j)==at(i,j):end+=1
        return end
    def chain(x,y,depth):
        for i in range(0,depth,19):
            r=5 if i%2 else 9
            pen.ellipse((x-r,y+i-5,x+r,y+i+21),'#0b1020a7','#151827cd',4)
            pen.arc((x-r+2,y+i-3,x+r-1,y+i+19),110,255,'#f5c69199',2)
        pen.polygon([(x,y+depth+32),(x-11,y+depth+8),(x,y+depth-10),(x+11,y+depth+8)],stone)
        pen.polygon([(x,y+depth+22),(x-5,y+depth+6),(x,y+depth-4),(x+5,y+depth+6)],rim)
    def pendant(cx,top,wide):
        # Tattered pennants under the keep and under the nave galleries.
        l=rng.randint(88,167); edge='#711f2dde' if n==1 else '#1d396ce0'
        pen.polygon([(cx-wide,top),(cx+wide,top),(cx+wide-6,top+l-29),(cx+wide-17,top+l-56),
                     (cx+wide-18,top+l-32),(cx+4,top+l),(cx-7,top+l-40),(cx-14,top+l-12),(cx-wide,top+l-35)],edge)
        pen.line([(cx-wide+6,top),(cx-wide+9,top+l-46)],'#ffcb7899',3)
        pen.line([(cx+wide-6,top),(cx+wide-11,top+l-50)],'#ffcb7899',3)
        pen.line([(cx,top),(cx,top+l-40)],'#eeb879ad',3)
        pen.polygon([(cx,top+12),(cx+12,top+34),(cx,top+56),(cx-12,top+34)],rim)
    for j,row in enumerate(rows):
        for i,k in enumerate(row):
            if k in 'xb':
                pieces.paste(debris(material,k,rim,rng,n),(count%8*T,count//8*T));count+=1
                continue
            if k not in '#-' or (i and at(i-1,j)==k):continue
            a,b=i*T,j*T
            end=run(i,j); span=(end-i)*T; right=a+span-1
            if k=='-':
                # Unidirectional, exactly one fifth of a tile thick, lit undersides.
                d=ImageDraw.Draw(plane)
                if n in (3, 5):
                    body_col = '#223346' if n == 3 else '#292238'
                    inlay_col = '#4c8ca3' if n == 3 else '#8f6c3e'
                    d.rounded_rectangle((a,b,right,b+24),6,stone)
                    d.rectangle((a+4,b+4,right-4,b+18),body_col)
                    for x in range(a+10,right-14,60):
                        d.rectangle((x,b+7,x+44,b+14),inlay_col)
                    d.line((a+4,b+2,right-4,b+2),rim,4)
                    d.line((a+4,b+22,right-4,b+22),'#0b0d18',3)
                else:
                    d.rounded_rectangle((a,b,right,b+23),7,stone)
                    for x in range(a+3,right-5,40):
                        d.polygon([(x,b+4),(x+36,b+4),(x+31,b+16),(x+4,b+16)],rim)
                        d.line((x+3,b+9,x+32,b+9),'#694840',5)
                    d.line((a+5,b+2,right-5,b+2),'#fff7d9',3)
                for x in range(a+60,right,120):pen.line([(x-13,b+40),(x,b+31),(x+13,b+40)],rim,4)
                continue
            # Three heights on exposed edges: bevel, patterned fascia and lip.
            strip=pattern(material,span,T,w/h).convert('RGBA')
            lower_strip=pattern(lower_mat,span,T,lower_mat.width/lower_mat.height).convert('RGBA') if n in (3,5) else strip
            d=ImageDraw.Draw(strip,'RGBA')
            for c in range(i,end):
                x=(c-i)*T
                if at(c,j-1)=='#':
                    src_tile = lower_strip.crop((x,0,x+T,T))
                    strip.paste(ImageEnhance.Brightness(src_tile).enhance(.68 if n in (3,5) else .62),(x,0))
                else:
                    if n in (3, 5):
                        d.line((x,1,x+T-1,1),rim,4)
                        d.line((x,5,x+T-1,5),'#0e1120aa',2)
                    else:
                        d.rectangle((x,0,x+T-1,10),stone)
                        d.line((x,2,x+T-1,2),rim,5)
                        for q in range(3):
                            o=x+q*40; d.line((o+1,8,o+37,8),'#977868',4)
                if at(c,j+1)!='#':
                    d.rectangle((x,T-7,x+T-1,T-1),'#0d0c1a')
                    d.line((x,T-9,x+T-1,T-9),'#4c5c6e' if n==3 else ('#685242' if n==5 else '#785752'),2)
                    mid=a+x+60; base=b+T-3
                    if n==4:
                        # Unequal tapered hanging roots, well behind the hard rim.
                        for branch in range(8):
                            u=mid+rng.randrange(-56,56); length=rng.randrange(18,100)
                            pen.polygon([(u-10,base),(u+10,base),(u+5,base+length*.6),(u-5,base+length)],'#112d35c0')
                            pen.line((u-5,base,u-5,base+length*.65),'#43917fab',3)
                    elif n==5:
                        # Restrained celestial keystone corbel (no cluttered triangles on every tile).
                        if (c - i) % 2 == 0 and span >= 240:
                            pen.polygon([(mid-20,base),(mid+20,base),(mid,base+24)],'#191326cc')
                            pen.line([(mid-17,base),(mid,base+21),(mid+17,base)],'#cfa05ebb',2)
                    if at(c,j+1)=='.' and at(c,j+2)=='.':
                        if n in [1,3] and (c==i or c==end-1) and span>=240:pendant(mid,base,32 if n==3 else 35)
                        elif n in [1,4,5] and rng.random()<(.26 if n==5 else .38):chain(mid,base,rng.randrange(65,148))
            for xx,sign in [(0,1),(span-1,-1)]:
                d.line((xx,2,xx,118),stone,7 if n in (3,5) else 8)
                d.line((xx+sign*5,8,xx+sign*5,107),'#7da0b5' if n==3 else ('#b89464' if n==5 else '#ae8766'),2 if n in (3,5) else 3)
            # Clip chipped stone corners a few pixels inside the tile.
            for xx,sign in [(0,1),(span-1,-1)]:
                d.polygon([(xx,T-20),(xx,T),(xx+sign*18,T),(xx+sign*7,T-8)],(0,0,0,0))
            plane.paste(strip,(a,b))
    shade=Image.new('RGBA',plane.size,'#110e23')
    shade.putalpha(plane.getchannel('A').filter(ImageFilter.GaussianBlur(13)).point(lambda a:a*.72))
    final=Image.new('RGBA',plane.size); final.alpha_composite(shade,(0,13));final.alpha_composite(trim);final.alpha_composite(plane)
    final.save(OUT/f'{level}_blocks.png',compress_level=5)
    if count:
        assert count<=31
        pieces.crop((0,0,8*T,math.ceil(count/8)*T)).save(OUT/f'{level}_break.png')
    print(level,count,flush=True)


if __name__=='__main__':
    OUT.mkdir(exist_ok=True,parents=True)
    for num in (map(int,sys.argv[1:]) if sys.argv[1:] else STAGES):stage(num)
