"""Bake the Raven Guard from hand-plotted pixel clusters. No external assets."""
from math import cos, sin, atan2, hypot, pi, tau
from pathlib import Path
import json
import random

from PIL import Image, ImageDraw, ImageFilter, ImageChops

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'game/dev/itachi_astra'
INK, DARK, BLUE, SLATE, LIGHT, ICE, WHITE = '0d0a12 19152b 292643 484568 847da0 c8d3df fff4dc'.split()
WINE, RUBY, RED, HOT = '541330 9b183e df2342 ff604c'.split()
BRASS, GOLD, SUN = '884339 e59a53 ffe599'.split()


class Pen:
    def __init__(self, image, origin, angle=0, unit=1):
        self.image = image
        self.canvas = ImageDraw.Draw(image)
        self.origin = origin
        self.angle = angle
        self.unit = unit

    def xy(self, x, y):
        s, c = sin(self.angle), cos(self.angle)
        return self.origin[0]+self.unit*(x*c-y*s), self.origin[1]+self.unit*(x*s+y*c)

    def local(self, x, y, angle=0, unit=1):
        return Pen(self.image, self.xy(x, y), self.angle+angle, self.unit*unit)

    def __call__(self, color, *coords):
        points = [tuple(map(round, self.xy(x, y))) for x, y in zip(coords[::2], coords[1::2])]
        self.canvas.polygon(points, '#' + color)


def head(p):
    # Swept silver crown, charcoal raven visor and gilded beak.
    p(DARK, -10,5,-6,1,3,0,10,4,12,13,8,23,1,25,-8,20,-14,12)
    p(LIGHT, -7,18,-15,14,-12,13,-18,8,-11,9,-15,3,-7,5,-4,1,4,0,10,3,13,9,4,8)
    p(ICE, -12,5,-7,6,-1,1,5,1,11,5,12,8,6,5,-6,12,-4,8,-11,11,-15,9,-8,9)
    p(WHITE, -8,6,-2,2,4,0,9,3,3,2,-3,5,1,4,-4,7)
    p(SLATE, -12,13,-7,14,-2,10,-4,19,-10,23,-8,18,-13,20,-9,16)
    p(ICE, -13,13,-6,13,-11,15)
    p(INK, -6,9,2,7,10,9,15,7,12,13,15,17,7,22,-1,20,-5,15,-11,8)
    p(BRASS, -10,7,2,10,6,14,12,10,15,8,13,13,8,17,-3,14)
    p(SUN, -10,7,0,10,6,14,0,12)
    p(GOLD, 12,10,15,8,12,12,8,15)
    p(BLUE, -7,10,5,14,10,14,5,21,1,18,-1,22,-3,16)
    p(SLATE, -5,13,0,17,-1,20)
    p(INK, -5,11,7,14,4,17,0,16)
    p(RED, -2,13,6,14,3,16,1,15)
    p(WHITE, 1,14,5,14,3,15)
    p(GOLD, 8,13,12,12,17,17,16,20,14,18,5,17)
    p(SUN, 10,13,12,12,16,16,12,14,7,16)
    p(BRASS, 5,17,11,15,16,17,16,20,14,18)
    p(ICE, -7,7,2,4,10,6,6,12,5,8,-2,14,0,9,-4,11)
    p(WHITE, -4,8,2,5,7,6,4,7,-1,10,0,8)
    p(INK, -5,16,-2,18,-4,22,-7,19)
    p(GOLD, -5,16,-3,18,-5,20,-6,18)
    p(SUN, -5,17,-4,18,-5,18)


def plume(p, length, width, color=BLUE, edge=SLATE):
    # Feather vane in the local +x direction, notched at the trailing edge.
    l, w = length, width
    p(INK,0,-w*.6,l*.5,-w,l,0,l*.63,w*.7,l*.5,w*.4,l*.53,w,0,w*.6)
    p(color,0,-w*.5,l*.5,1-w,l-2,0,l*.43,w*.5,0,w*.3)
    p(edge,0,-w*.4,l*.49,1-w,l*.84,-1,l*.45,-w*.38)


def mantle(p, wind, beat):
    for i in range(6):
        angle = 1.76 + i*.145 + wind*.63 + beat*.074
        plume(p.local(1-i*2,28+i,angle), 60-i*5+sin(i+beat)*3, 9,
              [WINE,RUBY,DARK,BLUE,DARK,BLUE][i], [RUBY,RED,BLUE,SLATE,SLATE,LIGHT][i])
    # Silver braid and garnet ferrule.
    for i in range(7):
        q = p.local(-10-4*i, 15+i*(3-wind*4)+3*sin(i*.75+beat), -.5)
        q(DARK,-5,0,0,-4,5,-2,5,2,0,4)
        q(LIGHT,-4,0,1,-3,4,-1,1,3)
        q(ICE,-3,0,0,-2,3,-1,0,1)
    q(GOLD,-4,-2,-1,-1,-2,3,-5,2)
    plume(q.local(-4,1,2.9+wind*.55), 14, 4, RED, HOT)


def scarf(p, wind, beat):
    q = p.local(-7,24,wind*.42)
    a, b = beat*3, -beat*4
    q(WINE,2,0,-13,-3,-28,a-2,-49,b-2,-42,b+2,-48,b+5,-29,a+6,-15,5,1,7)
    q(RED,2,0,-13,-3,-28,a-2,-49,b-2,-38,b+2,-27,a+2,-12,1,-5,5)
    q(HOT,-10,-2,-23,a-1,-30,a-2,-46,b-2,-29,a,-20,a)
    p(WINE,-13,20,-4,22,10,20,14,19,12,29,3,36,-10,30)
    p(RED,-12,20,0,24,14,19,11,25,3,29,-12,25)
    p(HOT,-12,20,0,23,11,20,2,24)
    p(RUBY,-8,27,3,30,12,26,4,33)
    p(GOLD,-9,26,-3,29,1,29,-4,31)


def segment(p, end, r, s, far=False, plate=False):
    x,y = end
    l = hypot(x,y)
    q = p.local(0,0,atan2(y,x))
    q(INK,-2,-r+1,l*.55,-r,l+2,-s,l+3,s-1,l*.5,r+1,-2,r-1)
    q(DARK,-1,1-r,l*.55,1-r,l+1,1-s,l+2,s-2,l*.5,r,-1,r-2)
    q(BLUE if far else SLATE,0,1-r,l*.6,1-r,l,1-s,l*.6,-1,l*.38,-2,l*.55,1,0,0)
    q(BLUE,l*.3,3,l*.7,1,l-2,s-1,l*.54,s)
    if plate:
        q(LIGHT if not far else SLATE,2,1-r,l-2,1-s,l*.55,3-s)
        q(BRASS,3,-r,7,0,4,r,2,r,4,0,1,-r)
        q(GOLD,1,-r,4,-r,7,0,3,-2)
        q(RUBY,l-5,-s,l-2,-s,l-2,s,l-5,s)
        q(HOT,l-5,-s,l-3,-s,l-4,0)
    return p.local(x,y)


def leg(p, hip, knee, foot, far):
    x,y = hip
    k,h = knee
    a,b = foot
    q = segment(p.local(x,y),(k-x,h-y),10,7,far)
    segment(q,(a-k,b-h-6),7,4,far,True)
    q(DARK,-6,-5,3,-7,8,-2,5,6,-5,5)
    q(BLUE if far else SLATE,-4,-5,3,-6,7,-2,3,3,-1,-1)
    q(BRASS if far else GOLD,0,-5,4,-6,7,-2,4,-3)
    q = p.local(a,b)
    q(INK,-5,-10,4,-10,6,-6,13,-3,14,0,-6,0)
    q(BLUE,-4,-9,3,-9,5,-5,11,-3,12,-2,-4,-2)
    q(SLATE,2,-6,11,-3,4,-3)
    q(BRASS if far else GOLD,-4,-2,6,-2,12,-3,11,-1,-4,-1)


def cuirass(p):
    p(INK,-13,32,-7,25,7,24,15,35,13,46,9,52,15,66,5,74,-4,68,-20,77,-14,54,-11,49)
    p(BLUE,-11,27,9,29,14,36,10,46,6,55,-12,55,-6,46)
    p(SLATE,-7,33,10,31,14,36,10,43,6,40,0,42)
    p(LIGHT,9,32,13,35,10,39)
    for y in (40,45,50):
        p(DARK,-10,y-4,5,y+2,12,y-1,6,y+5,-10,y+1)
        p(BRASS,-6,y-3,6,y+2,12,y-1,6,y+3)
        p(GOLD,6,y+2,12,y-1,10,y+1)
    p(SLATE,-12,52,-3,56,-7,67,-18,74)
    p(BLUE,-12,55,-6,56,-9,65,-18,74)
    p(WINE,3,55,10,52,14,65,7,73,2,66)
    p(RED,5,55,10,53,14,65,8,70)
    p(GOLD,9,55,13,65,9,68,11,64)
    p(INK,-14,51,10,52,11,58,-14,60)
    p(RUBY,-14,52,10,53,10,56,-14,58)
    p(RED,-14,52,5,54,-14,55)
    p(GOLD,1,55,6,51,10,55,6,60)
    p(WINE,4,55,6,53,8,55,6,58)
    p(SUN,4,54,6,51,9,54,6,53)


def arm(p, elbow, hand, far, weapon='', angle=0):
    x,y = elbow
    a,b = hand
    q = segment(p,(x,y),8,6,far)
    g = segment(q,(a-x,b-y),6,4,far,True).local(0,0,angle)
    if weapon:
        l = 48 if weapon == 'tanto' else 25
        g(INK,-11,-1,6,-2,10,-5,l,-2,13,5,6,2,-11,1)
        g(GOLD,5,-5,7,-4,7,4,5,5)
        g(RUBY,8,-1,11,-5,l,-2,12,4,8,2)
        g(RED,9,0,l,-2,12,4)
        g(WHITE,10,3,l,-2,12,4)
        g(HOT,10,-4,l,-2,13,-2)
        g(GOLD,-13,0,-10,-3,-7,0,-10,3)
        g(INK,-11,0,-10,-1,-9,0,-10,1)
    g(INK,-4,-4,2,-5,5,-2,4,4,-3,5,-5,1)
    g(SLATE,-3,-3,2,-4,4,-2,1,2,-4,1)
    g(LIGHT,-2,-3,2,-4,3,-2,0,-2)
    g(GOLD,-3,0,3,1,2,2,-3,1)
    if not far:
        for i in range(3):
            plume(p.local(4-i,-4+4*i,2.88-i*.2),18+i,6,BLUE,SLATE)
        p(BRASS,-10,-6,-2,-10,6,-6,8,1,1,7,-6,4)
        p(GOLD,-10,-6,-2,-10,6,-6,8,1,4,-2)
        p(DARK,-9,-5,-3,-6,5,-3,7,1,1,6,-5,3)
        p(RED,-6,-4,1,-2,4,0,0,4,-1,0)
        p(SUN,-8,-7,-2,-10,2,-8,-2,-8)


def pose(key, i, n):
    canvas = Image.new('RGBA',(320,306))
    # Top hair texel at y=0, boot at y=108. Outline adds one at each end.
    p = Pen(canvas,(144,92))
    t = i/(n-1)
    phase = tau*i/n
    beat = sin(phase)
    run = key == 'walk'
    dash = 'dash' in key
    melee = 'melee' in key
    air = key.startswith('air_') or key in ('jump','fall','wall')
    aim = key.startswith('aim')
    shot = key.startswith('shoot')
    low = key in ('crouch','slide','land')
    wind = .85 if dash else .58 if run or air else .24 if melee or shot else .04
    lift = 0 if aim or shot else round(1-cos(phase))
    lean = 4
    if run:
        lift, lean = [6,9,6,4][i%4], 14
    if low:
        lift = round(26*(1-t if key=='land' else 1 if key=='slide' else t))
        lean += lift*.35
    if dash:
        lift,lean = 22+3*beat,24
    if melee:
        lean = 5+12*(1-t)
        lift = 3+7*(1-t)
    if air and not dash:
        lift += 4
    if key == 'death':
        lift,lean = t*7,-t*6
    hip = (-lean*.42, lift+56)
    top = p.local(lean*.58,lift)
    chest = top.local(0,0,lean/56)
    mantle(chest,wind,beat)
    for far in (True,False):
        sign = 1 if far else -1
        a,b = sign*18,108
        k,h = sign*13+5,79+lift*.4
        if run:
            j = (i if far else i+4)%8
            a,b = [(24,108),(9,108),(-6,108),(-21,108),(-36,102),(-39,88),(-17,82),(10,93)][j]
            k,h = [(13,82),(13,84),(6,81),(-6,82),(-17,82),(-14,79),(6,73),(17,73)][j]
        elif air:
            if far:
                a,b,k,h = 12,94-8*beat,21,71-7*beat
            else:
                a,b,k,h = -27,99+6*beat,-9,84
        elif low or dash or melee:
            a += sign*lift*.52
            k += lift*.55
        if key == 'death':
            a += t*6
            k += t*7
            h = min(99,h+t*3)
        leg(p,(hip[0]+sign*4,hip[1]),(k,h),(a,b),far)
    near_el, near_hand = (-10,17),(-1,32)
    far_el, far_hand = (8,16),(22,10)
    weapon,angle = 'kunai',2.36+.08*beat
    if run:
        stride = cos(phase)
        near_el, near_hand = (18*stride,14),(10+25*stride,9-12*stride)
        far_el, far_hand = (-18*stride,14),(8-25*stride,8+13*stride)
        angle = 3.08-.75*stride
    if low:
        near_el,near_hand = (-11,14),(4,18)
        angle = 2.96
    if dash or air:
        near_el,near_hand = (-19,5),(-34,1+beat*3)
        far_el,far_hand = (17,4),(30,-3+beat*3)
        angle = 3+.12*beat
    if key == 'wall':
        near_el, near_hand = (13,8),(24,-8+beat*2)
        far_el, far_hand = (8,-11),(13,-26)
        weapon = ''
    if aim or shot:
        angle = {'up':-2,'high':-1,'low':1,'down':2}.get(key.split('_')[-1],0)*pi/4
        extension = 32+3*beat if aim else 42-19*t*t
        if angle == pi/2:
            extension -= 6
        reach = extension*cos(angle)
        rise = extension*sin(angle)
        offset = 12 + 14*abs(sin(angle))
        near_el = (reach*.48-rise*.23+offset*.44, rise*.5+9)
        near_hand = (reach+offset,rise+4+2*beat)
        far_el,far_hand = (-5,19),(-18,22)
        if shot:
            weapon = ''
            near_hand = (reach+offset,rise+4+14*t*t)
    if melee:
        weapon,angle = 'tanto',-.32+1.95*t
        near_el, near_hand = (21-20*t,4+10*t),(46-40*t,1+17*t)
        far_el,far_hand = (-16,11),(-30,4)
    if key == 'ult':
        weapon = ''
        near_el, near_hand = (8+10*beat,10),(21+18*t,-8+11*t)
        far_el,far_hand = (16,0),(20,-14-8*beat)
    if key == 'death':
        weapon = ''
        near_el,near_hand = (-14,13),(-23,23-14*t)
        far_el,far_hand = (9,12),(22,14)
    arm(chest.local(7,33),far_el,far_hand,True)
    cuirass(chest)
    head(top)
    scarf(top,wind,beat)
    arm(chest.local(-6,35,-lean/56),near_el,near_hand,False,weapon,angle)
    if key == 'death':
        # Rotate about the belt, lowering the fallen silhouette to the floor.
        canvas = canvas.rotate(89*t, center=(144,148+lift),resample=Image.Resampling.NEAREST)
    alpha = canvas.getchannel('A')
    out = Image.new('RGBA',canvas.size,'#'+INK)
    out.putalpha(alpha.filter(ImageFilter.MaxFilter(3)))
    out.alpha_composite(canvas)
    l,u,r,d = out.getbbox()
    assert l>2 and u>2 and r<318 and d<304, (key,i,out.getbbox())
    if not air and key!='death':
        assert d == 202, (key,i,d)
    return out.crop((l-3,u-3,r+3,d+3)), 144-l+3, (202 if air else d)-u+3


def portrait():
    image = Image.new('RGBA',(384,225),'#22162d')
    d = ImageDraw.Draw(image)
    rng = random.Random(77)
    for radius in range(212,0,-1):
        v = (212-radius)/212
        d.ellipse((253-radius,109-radius,253+radius,109+radius),fill=(int(53+173*v),23+int(21*v),52+int(20*v)))
    d.ellipse((187,16,359,188),fill='#ff8254')
    d.ellipse((190,17,353,181),fill='#ffbe76')
    d.ellipse((194,17,343,164),fill='#f96748')
    for i in range(60):
        x,y = rng.randrange(384),rng.randrange(220)
        d.line((x,y,x+rng.randrange(4,63),y),fill='#8f2a46',width=rng.randrange(1,4))
    for i in range(11):
        x,y = rng.randrange(384),rng.randrange(10,220)
        q = Pen(image,(x,y),rng.uniform(-.55,.55),rng.uniform(.5,1.4))
        q(DARK,-18,-7,-9,-7,0,0,8,-8,16,-10,11,-6,13,-6,3,1,4,5,-1,3,-5,4,-4,1,-13,-3,-10,-3)
    q = Pen(image,(176,2),-.095,6.4)
    mantle(q,.37,-.42)
    cuirass(q)
    head(q)
    # Etched visor, eye glint and fine strands readable on a selection card.
    for i in range(6):
        x = i*1.3-6
        q(WHITE,x,6-i*.56,x+4,4-i*.48,x+5,4-i*.48)
    q(INK,-2.4,13.1,5.3,13.8,4.4,16,1.8,15.8)
    q(RED,-1,13.4,5,14,4,15.7,2,15.5)
    q(HOT,1,13.6,4.5,14,3.7,15.4,2.6,15.3)
    q(WHITE,2.2,13.8,3.2,13.95,3,15.3)
    q(SUN,10,13,12,12,16,16,12,13)
    q(WHITE,10,13,12,12,14.5,14.5,12,12.55)
    q(BRASS,-9,8,3,13,1,13)
    q(GOLD,-5,20,-4,19,-4,24,-5,25)
    scarf(q,-.17,.85)
    arm(q.local(-6,36),(-14,14),(0,30),False)
    for i in range(40):
        x,y = rng.randrange(384),rng.randrange(225)
        if x<100 or x>278 or y>190:
            d.line((x,y,x+3,y-2),fill='#ffcb80',width=2)
    image.save(OUT/'ui/itachi.png')


def bake():
    (OUT/'ui').mkdir(parents=True,exist_ok=True)
    counts = dict(idle=12,walk=8,jump=6,fall=6,crouch=6,wall=6,slide=6,land=6,
                  dash=10,air_dash=10,melee=8,air_melee=8,ult=16,death=12)
    for suffix in ('','_up','_high','_low','_down'):
        counts['aim'+suffix] = 12
        counts['shoot'+suffix] = 8
    clips = {}
    sheet = Image.new('RGBA',(2048,4096))
    x=y=h=0
    for key,n in counts.items():
        clips[key] = []
        for i in range(n):
            frame,px,py = pose(key,i,n)
            if x+frame.width > sheet.width:
                x,y,h = 0,y+h,0
            clips[key].append([x,y,frame.width,frame.height,px,py])
            sheet.paste(frame,(x,y))
            x += frame.width
            h = max(h,frame.height)
    assert y+h<=sheet.height
    sheet = sheet.crop((0,0,2048,y+h))
    alpha = sheet.getchannel('A')
    mask = Image.new('RGBA',sheet.size,'white')
    mask.putalpha(ImageChops.subtract(alpha.filter(ImageFilter.MaxFilter(3)),alpha))
    atlas = Image.new('RGBA',(sheet.width,sheet.height*2))
    atlas.paste(sheet)
    atlas.paste(mask,(0,sheet.height))
    atlas.save(OUT/'cast.png',optimize=True)
    # Revoada is a burst, not a second stance. The viewer can scrub both sets.
    for key in list(clips):
        if key not in ('ult','death'):
            clips['ult_'+key] = clips[key]
    rows = ''.join(f'\t"{k}": {json.dumps(v)},\n' for k,v in clips.items())
    (OUT/'atlas.gd').write_text('extends RefCounted\n\n# Generated by tools/itachi_astra_cast.py. x, y, w, h, sole pivot x/y.\nconst DENSITY := 2.0\nconst CLIPS := {\n'+rows+'}\n')
    portrait()


if __name__ == '__main__':
    bake()
