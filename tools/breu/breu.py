"""Breu • tinta e articulações em coordenadas de textura, +X para frente, solo em Y=0.

python -I tools/breu/breu.py [--prova]      (Pillow, pycairo)
As fontes recortadas em src são suficientes, não é necessário gerar pinturas.
"""
from contextlib import contextmanager
from dataclasses import dataclass, replace
from functools import lru_cache
from io import BytesIO
from math import atan2, cos, degrees, hypot, pi, radians, sin, sqrt
from pathlib import Path
import json
import random
import sys

import cairo
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
SRC, PROOF = HERE / 'src', ROOT / '.local/breu'
DEV = ROOT / 'game/dev'
S = 4
ORIGIN = (148, 175)
K, B, W, L, Y, R = '0c0910', '302326', 'fff7de', 'ffed6b', 'ffbe00', 'da5a09'


def add(a, b):
    return a[0]+b[0], a[1]+b[1]


def sub(a, b):
    return a[0]-b[0], a[1]-b[1]


def ray(length, angle):
    angle = radians(angle)
    return length*cos(angle), length*sin(angle)


def turn(pt, angle):
    x, y = ray(1, angle)
    return pt[0]*x-pt[1]*y, pt[0]*y+pt[1]*x


def bearing(v):
    return degrees(atan2(v[1], v[0]))


def joint(a, b, length, bend, bias=.5):
    """Place the bend on a chosen side, allowing foreshortening."""
    x, y = sub(b, a)
    dist = max(.01, hypot(x, y))
    side = bend*sqrt(max(0, length*length - .25*dist*dist))/dist
    return a[0]+x*bias-y*side, a[1]+y*bias+x*side


@contextmanager
def at(p=(0, 0), rot=0, sx=1, sy=1):
    c.save()
    c.translate(*p)
    c.rotate(radians(rot))
    c.scale(sx, sy)
    try:
        yield
    finally:
        c.restore()


@lru_cache(None)
def rgb(color):
    return tuple(v/255 for v in bytes.fromhex(color))


def ink(color):
    c.set_source_rgba(*rgb(color))


def poly(fill, pts, edge=None, pen=1):
    c.new_path()
    for p in pts:
        if len(p) == 6:
            c.curve_to(*p)
        else:
            c.line_to(*p)
    if fill:
        c.close_path()
        ink(fill)
        c.fill_preserve()
    if edge:
        ink(edge)
        c.set_line_width(pen)
        c.stroke()
    c.new_path()


def line(color, pen, *pts):
    poly(None, pts, color, pen)


def dot(p, r, color=K):
    ink(color)
    c.new_path()
    c.arc(*p, r, 0, pi*2)
    c.fill()


@lru_cache(None)
def art(name, shade):
    pic = Image.open(SRC / (name + '.png')).convert('RGBA')
    if shade != 1:
        pic = ImageEnhance.Brightness(pic).enhance(shade)
    s = BytesIO()
    pic.save(s, 'PNG')
    s.seek(0)
    return cairo.ImageSurface.create_from_png(s)


def place(name, p, w, h, angle=0, pivot=(.5, .5), shade=1):
    pic = art(name, shade)
    with at(p, angle, w/pic.get_width(), h/pic.get_height()):
        c.set_source_surface(pic, -pivot[0]*pic.get_width(), -pivot[1]*pic.get_height())
        c.get_source().set_filter(cairo.FILTER_GOOD)
        c.paint()


def link(name, a, b, p, q, width, shade=1):
    """Map two painted sockets onto two moving joints without scaling the girth."""
    pic = art(name, shade)
    h = width * pic.get_height()/pic.get_width()
    axis = width*(q[0]-p[0]), h*(q[1]-p[1])
    v = sub(b, a)
    with at(a, bearing(v)-90, 1, hypot(*v)/hypot(*axis)):
        if name == 'tatuagem':
            c.rectangle(-width, -width, width*2, width+h*.635)
            c.clip()
        place(name, (0,0), width, h, 90-bearing(axis), p, shade)


def blade(p, angle, fury, length=94):
    """Long two-tone silhouette; hatching is fixed in the local frame."""
    with at(p, angle, length/94, 1):
        line(K, 6, (-15, 0), (14, 0))
        line('935130', 3, (-15, -.25), (14, -.25))
        for x in range(-13, 10, 3):
            line('f0b864', .85, (x, -1.4), (x+1.2, 1.4))
        poly(Y, [(-19, 0), (-15, -4), (-12, -3), (-12, 3), (-15, 4)], K, 1.6)
        dot((-15, 0), 1.35)
        poly(W, [(9,-7.7), (81,-6), (94,0), (81,6), (9,7.7)], K, 2.2)
        poly('6a6360', [(10,-5.6), (81,-5.3), (93,0), (10,0)])
        poly('151318', [(10,-6), (64,-4.5), (55,-3.5), (80,-4), (92,0), (77,2.5),
                       (31,3), (40,3.6), (11,5.1)])
        poly(Y if fury else 'aa7240', [(13,-1.3), (85,0), (13,1.3)])
        line(W, .9, (22,-5.6), (70,-5.1))
        gen = random.Random(28)
        for _ in range(62):
            x, y = gen.uniform(15,79), gen.choice([-4,4])+gen.uniform(-1.5,1.5)
            poly(gen.choice([W, K, K, '9b8060']), [(x,y), (x+.45,y+.15), (x+gen.uniform(.5,4), y-1.6)])
        poly(K, [(12,-6), (28,-5), (34,0), (28,5), (12,6)], 'e5a442', .85)
        for i in (20,25,30):
            poly(L if fury else Y, [(i-1.7,-2.5), (i+1.5,0), (i-1.7,2.5), (i-1,0)])
        poly(Y, [(7,-3), (10,-6), (6,-13), (11,-12), (15,-6), (15,6), (11,12), (6,13), (10,6), (7,3)], K, 1.5)
        line(W, 1, (8,-12), (12,-6), (12,6), (8,12))
        dot((11,0), 4); dot((11,0), 2, Y); dot((10.5,-.6), .8, W)
        if fury:
            for sign in (-1,1):
                with at(sy=sign):
                    poly(Y, [(13,5),(78,5),(89,2),(80,8),(54,9),(61,7),(24,10),(33,8),(14,11)])
                    poly(W, [(18,5),(86,4),(36,7)])
                    line(R, 1, (24,11), (68,9))


def arbalest(p, angle, fire):
    """Graphic profile for five aim directions; two curved limbs bracket the tip."""
    with at(p, angle):
        poly('874327', [(-12,-3),(-10,-7),(21,-7),(22,-2),(6,0),(3,6),(-2,6),(0,0)], K, 2)
        line('efad4c', 1.4, (-9,-4), (20,-4))
        for sign in (-1,1):
            with at((18,-5), sy=sign):
                line(W, 1, (-10,17), (-2 if fire else -23,0))
                poly('2f2429', [(0,0),(2,6),(-2,10),(-6,11),(-10,18),(-13,18),(-10,10),(-7,8),(-4,1)], K, 1.7)
                line(W, 1.6, (1,2),(-.3,7),(-7,10),(-10,16))
                dot((-10.7,17.1), 1.6, Y)
                poly(Y, [(-5,1),(4,0),(3,5),(-4,6)], K, 1)
        dot((17,-5), 4, K); dot((17,-5), 2.6, Y); dot((17,-5), 1.3, K)
        if fire == 0:
            line(K, 3.3, (-7,-8), (28,-8))
            line(W, 1.4, (-7,-8), (28,-8))
            poly(Y, [(24,-11),(32,-8),(24,-5)], K, 1)
            poly(Y, [(-11,-11), (-4,-11), (0,-8),(-7,-8)])
        if fire == 1:
            poly(Y, [(20,-7),(31,-12),(28,-9),(40,-8),(32,-5),(34,-2)])
            poly(W, [(21,-7),(36,-8),(28,-5)])
            line(L, 1.3, (29,-15),(35,-17))
            line(W, 1, (31,-2),(38,1))


def leg(hip, foot, far, bend):
    # Foot socket is 7 texels above its contact patch. Boots roll onto the toe.
    x, y, angle = foot
    ankle = add((x,y), turn((0,-7), angle))
    knee = joint(hip, ankle, 26, -bend, .49)
    shade = .67 if far else 1.17
    line(K, 11, hip, knee, ankle)
    dot(hip, 9)
    link('coxa', hip, knee, (.40,.15), (.64,.90), 23, shade)
    place('bota', (x,y), 22, 13, angle, (.26,1), shade)
    link('greva', knee, ankle, (.60,.145), (.39,.91), 16, shade)


def armor(shoulder, hand, bend, roll, fury):
    elbow = joint(shoulder, hand, 20, bend)
    line(K, 10, shoulder, elbow)
    with at(elbow, bearing(sub(shoulder,elbow))):
        poly('493738', [(0,-4),(17,-5),(17,4),(0,4)])
        for x in (0,5,10):
            poly('211d23', [(x,-5),(x+6,-6),(x+5,6),(x,5)], K, 1)
            line('b39d85', .95, (x+2,-4),(x+1,0),(x+2,4))
    dot(elbow, 5.6)
    dot(elbow, 4.4, '716357'); dot(elbow, 3.5)
    link('manopla', elbow, hand, (.19,.105), (.73,.83), 26, 1.28)
    place('ombreira', shoulder, 30 if fury else 27, 36 if fury else 32, roll, (.40,.45), 1.4)
    if fury:
        with at(shoulder, roll):
            for i in (0,1,2):
                with at((6-i, -12+7*i)):
                    poly(Y, [(0,0),(7,0),(16,-5),(9,3),(3,4)], K, 1.3)
                    line(W, 1, (1,.3),(12,-2))


def arm(shoulder, hand, bend, fury, elbow=None):
    if not elbow:
        elbow = joint(shoulder, hand, 21.5, bend)
    line(K, 10.5, shoulder, elbow, hand)
    dot(elbow, 5.8, '863617')
    with at(elbow,bearing(sub(hand,shoulder))):
        poly('b4572b', [(-2,3),(-3,4),(0,6),(4,4),(3,1)])
        for j in range(-2,3):
            line(K,.45,(j,4.9-abs(j)*.25),(j+1,2.8-abs(j)*.23))
    link('tatuagem', shoulder, elbow, (.50,.255), (.42,.86), 20.5 if not fury else 22, 1.03)
    link('punho', elbow, hand, (.26,.09), (.73,.87), 22.5, 1.12)
    if fury:
        with at(shoulder, bearing(sub(elbow, shoulder))-90):
            for j in range(3):
                poly(L, [(-8+j*2,4+j*2), (-4+j, -7+j*3, 6, -6+j*3,9,-3+j*3),
                         (4,-4+j*3, -4+j, -2+j*3, -8+j*2,4+j*2)], K, .6)


def head(p, angle, expression, fury):
    roar = expression == 'grito'
    with at(p, angle):
        poly('75301c', [(-9,3),(-6,-9),(5,-8),(5,4)], K, 1.2)
        for a in range(4):
            line('d27944', .53, (-6+a, -3),(-3+a,2))
        # Eye and cheek are deliberately overpainted to read even on a 0.5 card.
        place(expression, (0,0), 24.5, 28.2 if roar else 25.2, 0, (.405,.745 if roar else .81), 1.18)
        if expression != 'dor':
            y = -11.1 if roar else -8.95
            poly(K, [(4.4,y-2.2),(11.5,y-.25),(12,y+1.5),(7,y+.8)])
            poly(Y, [(8.2,y+.7),(9.8,y+1),(6.6,y+7.7)])
            poly(L, [(6,y-.8),(10.2,y-.4),(10.7,y+1.1),(8.2,y+.85)])
            dot((9.5,y+.06), .65, W)
            if fury:
                poly(Y, [(-7,y-2.1),(10,y-.5),(10.6,y+1.2)])
                line(W, 1.2, (5,y-.4),(10,y+.3))
        dot((0,-2.6), 1.6, K); dot((.15,-2.7), 1.16, Y); dot((.15,-2.9), .59)


def ribbon(anchor, swing, phase, size):
    """Cloth with a traveling wave: knots, thick fold of black ink, frayed ends."""
    a, b = sin(phase), cos(phase)
    with at(anchor, swing, size, 1):
        for i in (1,0):
            with at((0,i*5), -14*i, 1-.24*i, 1-.4*i):
                t = (-60,-8+b*6)
                pts = [(3,-4),(-14,-13,-23,-11+a*5,-33,-7+a*5),
                       (-43,-3+a*6,-53,-11+b*6,*t),(-51,-4+b*6),(-69,-3+b*5),(-51,1+b*6),
                       (-57,4+b*6),(-32,10+a*6,-20,-2+a*5,-8,5),(2,5)]
                poly(Y if not i else 'ea8500', pts, K, 1.8)
                poly(K, [(1,2),(-16,-11,-30,7+a*5,-49,1+b*5),(-36,7+a*5,-19,-6,0,5)])
                poly(L, [(1,-4),(-19,-14,-24,2+a*6,-43,-5+b*4),(-29,-3+a*4,-20,-12,1,-4)])
                for j in range(8):
                    line(K,.45,(-16+j,-5+.35*j),(-20+j,-6+.15*j))
                poly(K, [(-49,-2+b*5),(-37,1+a*5),(-55,-2+b*5)])
                line(Y, 1, (-64,-7+b*6),(-67,-8+b*6))


def mane(p, phase, tilt, height):
    # Ink erupts into a jagged second silhouette, not a tint over the base drawing.
    with at(p, tilt, 1, height):
        for i, (x, y) in enumerate([(-25,-47),(-48,-40),(-65,-28),(-75,-13),(-66,4),(-52,21),(-33,33)]):
            g = phase+1.83*i
            x, y = x + sin(g)*5, y + cos(g)*4
            angle = bearing((x, y))
            n = hypot(x,y)
            with at((0,0),angle):
                poly(Y, [(0,-8),(n*.7,-9),(n*.56,-5),(n,0),(n*.82,2),(n*.88,5),(n*.5,4),(0,12)], K, 1.7)
                poly(K, [(0,-10),(n*.4,-12),(n*.28,-7),(n*.87,-1),(n*.51,0),(n*.6,3),(0,9)])
                poly(W, [(n*.42,4), (n*.72,1), (n*.61,4)])
                poly(Y, [(n+2,0),(n+6,-1),(n+9,0),(n+4,1.8)])
                line(Y, .9, (n*.83,-5),(n+3,-2))
                line(W, .85, (n*.42,-6),(n*.75,-2))


def streak(arm_y, phase, fury):
    gen = random.Random(19+phase)
    for j in range(15):
        y = arm_y+gen.uniform(-16,32)
        x = gen.uniform(-120,-47)
        l = min(64, -x-18)*gen.uniform(.3,1.25)
        poly(gen.choice((K, Y, Y, W if fury else B)), [(x,y),(x+l,y-gen.uniform(.4,2)),(x+l*.7,y+1)])


def cut_arc(index, fury, air):
    # Short dry brush crescents, progressively dropping past the hand.
    gen = random.Random(270+index)
    start, end = [(-89,-10), (-72,3),(-51,18),(-22,37),(8,53)][index]
    cx = 21
    cy = (-66 if not air else -76) + [0,3,6,5,4][index]
    with at((cx,cy), sy=(.89 if index==4 or (air and index<3) else 1)):
        for k in range(24):
            thick = (9,6,2)[min(k,2)] if k<3 else gen.uniform(.3,1.5)
            r = (108,108,110)[k] if k<3 else gen.uniform(96,117)
            a = start if k<3 else gen.uniform(start-17,end-10)
            b = end if k<3 else gen.uniform(a+6,end+5)
            tint = (K,Y,W)[k] if k<3 else gen.choice((K,Y,Y,W,L if fury else K))
            pts=[]
            for reverse in (False,True):
                for j in range(21):
                    f = (20-j if reverse else j)/20
                    ang = radians(a+(b-a)*f)
                    rad = r+(1 if reverse else -1)*thick*(.07+sin(f*pi*.68))
                    pts.append((rad*cos(ang),rad*.72*sin(ang)))
            poly(tint, pts)


@dataclass(frozen=True)
class Pose:
    hip: tuple
    lean: float
    near: tuple
    far: tuple
    sword: tuple                    # fist x, y, blade angle [, projected length]
    free: tuple                     # other fist x, y
    gaze: float = 0
    tie: float = -15
    cloth: float = .84
    face: str = 'calmo'
    bend: float = 1
    other: float = .88
    twist: float = 0
    roll: float = -16
    knee: tuple = (.68, .83)
    elbow: tuple = ()
    bow: tuple = ()
    blur: int = -1
    arc: int = -1
    air: bool = False
    crown: tuple = (0, 1)
    wind: float = 0


def compose(p, fury):
    body = lambda x,y: add(p.hip,turn((x,y), p.lean))
    neck = body(4,-39)
    shoulder = body(-10+p.twist,-29)
    far = body(13-p.twist*.42,-29)
    anchor = body(-6,-36)
    s = p.sword[:2]
    if p.blur >= 0:
        streak(shoulder[1],p.blur,fury)
    if p.arc >= 0:
        cut_arc(p.arc, fury, p.air)
    if fury:
        mane(anchor, p.wind, *p.crown)
    ribbon(anchor,p.tie,p.wind,p.cloth)
    leg(body(5,-1),p.far,True,p.knee[1])
    armor(far,p.free,p.other,p.roll,fury)
    leg(body(-5,-1),p.near,False,p.knee[0])
    skirt = -78 if p.lean < -60 else p.lean*.48+3*sin(p.wind)
    place('sol',p.hip,31,26,skirt,(.5,.15),1.12)
    place('aco',body(0,-1),44,49,p.lean,(.46,.835),1.18)
    head(neck,p.gaze,p.face,fury)
    if p.bow:
        arbalest(p.free, *p.bow)
    blade(s,p.sword[2],fury,*p.sword[3:])
    arm(shoulder,s,p.bend,fury,p.elbow)


def paint(p, fury):
    global c
    surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, 320*S, 216*S)
    c = cairo.Context(surface)
    c.scale(S,S)
    c.translate(*ORIGIN)
    c.set_line_join(cairo.LINE_JOIN_ROUND)
    c.set_line_cap(cairo.LINE_CAP_ROUND)
    compose(p,fury)
    surface.flush()
    img = Image.frombuffer('RGBa', (320*S,216*S), surface.get_data(), 'raw', 'BGRa',0,1).convert('RGBA')
    return img


def idle(fury):
    frames = []
    for i in range(6):
        t = i*pi/3
        a, b = sin(t), cos(t)
        frames.append(Pose((0,-55+.6*a),10+.55*a,(-18,0,0),(16,0,0),
                           (-9+.6*a, -45+.6*a,157+.52*b), (34,-56+.7*b),
                           4+b, 3+2*b, .91, 'dentes' if fury else 'calmo', wind=t,
                           crown=(-5, .95)))
    return frames


def run(fury):
    # Foot phases: plant, compression, pass, suspension. The two hands counter-swing.
    feet = [(19,0,-6),(-2,0,0),(-22,-7,26),(-41,-17,41),
            (-41,-27,60),(-27,-28,66),(-6,-22,51),(13,-11,8)]
    hands = [(-16,-61,172),(-10,-53,167),(0,-52,161),(12,-59,163),
             (18,-64,167),(11,-57,166),(0,-54,163),(-12,-58,170)]
    guard = [(44,-77),(41,-64),(30,-59),(16,-58),(11,-60),(17,-55),(30,-64),(44,-77)]
    frames=[]
    for i in range(8):
        j = i%4
        z = int(fury)
        frames.append(Pose((-3,[-52,-48,-53,-57][j]), [29,33,30,27][j]+5*z,
                           feet[i],feet[(i+4)%8],hands[i],guard[i], [6,9,8,6][j],
                           [3,9,2,-6][j],1.14,'dentes', twist=-4*cos(i*pi/4),
                           roll=-24 + 6*cos(i*pi/4), knee=(.86,.86),
                           crown=(-9,.94),wind=i*pi/2))
    return frames


def jump():
    return [
        Pose((0,-44),29,(-18,0,0),(18,0,0),(-12,-40,162),(37,-60),-8,5,.88),
        Pose((1,-54),22,(-19,-10,40),(17,-7,12),(-9,-50,157),(43,-81),-13,-13,.9),
        Pose((1,-59),14,(-24,-16,42),(13,-26,24),(-12,-55,152),(36,-105),-12,-26,1),
        Pose((1,-61),10,(-29,-23,56),(9,-37,29),(-17,-57,150),(32,-112),-9,-33,.97,'dentes'),
        Pose((1,-60),13,(-31,-28,61),(11,-36,26),(-21,-61,154),(44,-99),-4,-24,1,'dentes'),
        Pose((1,-57),17,(-36,-27,65),(15,-32,24),(-23,-66,158),(51,-83),2,-9,1.03)]


def fall():
    return [
        Pose((0,-55),20,(-35,-25,59),(17,-30,18),(-23,-71,162),(50,-76),5,3,1),
        Pose((0,-56),11,(-31,-24,55),(21,-19,15),(-32,-78,165),(52,-78),10,18,.99),
        Pose((0,-56),3,(-26,-24,53),(21,-14,9),(-34,-88,168,91),(49,-85),13,25,.93,'dentes'),
        Pose((0,-56),-3,(-23,-18,47),(18,-10,8),(-34,-96,183,90),(44,-91),14,32,.94,'dentes'),
        Pose((0,-56),-7,(-19,-14,35),(16,-6,6),(-32,-100,196,90),(42,-96),13,38,.91,'dentes')]


def crouch():
    return [
        Pose((0,-49),19,(-18,0,0),(16,0,0),(-9,-40,161),(34,-53),6,-4),
        Pose((-4,-39),31,(-21,-4,12),(16,0,0),(-8,-34,164),(37,-47),6,2),
        Pose((-8,-29),44,(-26,-6,22),(17,0,0),(-7,-22,172),(37,-29),4,12),
        Pose((-9,-27),48,(-28,-8,28),(17,0,0),(-5,-19,174),(38,-23),4,6),
        Pose((-9,-29),45,(-28,-8,28),(17,0,0),(-6,-21,173),(38,-28),3,-6)]


def land():
    return [
        Pose((0,-51),6,(-18,0,0),(17,0,0),(-28,-76,169),(46,-73),12,32,1,'dentes'),
        Pose((-3,-34),37,(-24,-5,17),(18,0,0),(-10,-34,165),(46,-34),26,28,1,'dentes'),
        Pose((-7,-25),58,(-31,-8,30),(18,0,0),(11,-14,178),(45,-14),29,18,1.03,'dentes'),
        Pose((-7,-26),56,(-30,-7,27),(18,0,0),(8,-14,177),(44,-16),24,4,1,'dentes'),
        Pose((-3,-38),33,(-24,-4,12),(18,0,0),(-2,-27,168),(40,-36),11,-12,1),
        Pose((0,-51),16,(-18,0,0),(16,0,0),(-9,-41,160),(36,-53),5,-6,.95)]


def wall():
    frames=[]
    for i in range(4):
        a, b = sin(i*pi/2), cos(i*pi/2)
        frames.append(Pose((-10,-51+a), 6+b, (15,-14,17),(17,-34,-36),
                           (-22,-53+a,155+b), (28,-102), -5+b,9+5*a, .88,'dentes',
                           other=.62, knee=(.52,.35), roll=-23,wind=i*pi/2,crown=(-5,.88)))
    return frames


def dash(air):
    if air:
        return [
            Pose((0,-56),27,(-32,-26,45),(12,-31,26),(-21,-64,163),(46,-68),2,3,1.16),
            Pose((-4,-57),47,(-42,-34,55),(3,-35,52),(-17,-69,174),(56,-72),5,6,1.23),
            Pose((-8,-58),68,(-52,-46,64),(-14,-38,62),(-19,-74,181),(64,-67),7,4,1.32),
            Pose((-8,-55),74,(-56,-52,78),(-28,-35,64),(-21,-72,181),(66,-62),6,1,1.35),
            Pose((-7,-54),67,(-55,-51,77),(-28,-31,64),(-22,-68,181),(63,-58),6,-1,1.33),
            Pose((-3,-53),48,(-47,-38,65),(-12,-25,58),(-19,-61,173),(53,-58),4,-6,1.22),
            Pose((1,-54),25,(-37,-27,60),(9,-24,33),(-19,-58,163),(44,-61),3,-8,1.05)]
    return [
        Pose((-4,-39),35,(-22,-3,10),(15,0,0),(-14,-41,165),(39,-45),6,9,1.07),
        Pose((-5,-42),55,(-37,-9,32),(13,-4,8),(-18,-48,174),(53,-45),8,7,1.18),
        Pose((-8,-39),68,(-50,-16,59),(-5,-11,34),(-20,-51,182),(61,-41),9,3,1.3),
        Pose((-7,-38),71,(-54,-21,68),(-15,-12,42),(-20,-53,183),(64,-39),9,1,1.35),
        Pose((-7,-38),62,(-50,-15,54),(-6,-11,39),(-21,-49,177),(59,-41),8,0,1.31),
        Pose((-4,-32),47,(-38,-10,40),(13,-2,6),(-12,-33,168),(44,-27),6,-5,1.17),
        Pose((-4,-34),34,(-23,-5,19),(18,0,0),(-8,-28,169),(38,-32),5,-4,.98)]


def sweep(air):
    # First exposure is already live; during recovery the blade turns through the picture plane.
    keys = [
        (1,-48,33,(44,-66,-10), (24,-49),9),
        (4,-46,38,(48,-57,1), (24,-46),10),
        (6,-43,42,(49,-48,12), (21,-45),10),
        (7,-40,47,(45,-36,20), (23,-43),9),
        (5,-39,48,(39,-28,24,65), (26,-44),7),
        (3,-42,42,(24,-24,142,36), (31,-45),2),
        (0,-49,27,(4,-34,158,74), (35,-49),-2),
        (0,-54,12,(-8,-44,157), (34,-55),0)]
    frames=[]
    for i,(x,y,lean,s,free,twist) in enumerate(keys):
        if air:
            # The center of mass is suspended; never plant a boot during recovery.
            lift = [-10,-12,-15,-16,-16,-14,-9,-3][i]
            near = ([-34,-35,-38,-40,-39,-37,-34,-32][i],-23-6*sin(i*.5),51)
            far = (13+5*sin(i*.6),-29+6*sin(i*.45),22)
            s = (s[0],s[1]+lift,*s[2:])
            free = add(free,(0,lift))
            y += lift
        else:
            near = [(-29,-4,14),(-32,-6,22),(-34,-8,29),(-36,-8,30),
                    (-36,-8,30),(-32,-6,22),(-24,-4,14),(-18,0,0)][i]
            far = (26 if i<6 else 21 if i==6 else 16,0,0)
        frames.append(Pose((x,y),lean,near,far,s,free,5+i if i<5 else 5, 8-2*i,
                           1.09 if i<6 else .95,'grito' if i<4 else 'dentes' if i<7 else 'calmo',
                           twist=twist,arc=i if i<5 else -1,air=air,crown=(-6,.88)))
    return frames


def death():
    return [
        Pose((0,-52),-9,(-18,0,0),(16,0,0),(-23,-52,152),(29,-65),-17,-8,.87,'dor'),
        Pose((-4,-40),-18,(-21,0,0),(19,0,0),(-35,-41,160),(23,-50),-23,-17,.8,'dor'),
        Pose((-9,-24),-26,(-25,0,0),(23,0,0),(-36,-24,171,85),(18,-32),-12,-26,.76,'dor'),
        Pose((-13,-19),-48,(-4,0,0),(23,0,0),(-24,-13,180,89),(8,-21),10,5,.73,'dor',elbow=(-43,-11)),
        Pose((-8,-18),-76,(14,0,0),(32,0,0),(-13,-13,181),(2,-15),-32,16,.74,'dor',elbow=(-32,-9)),
        Pose((-6,-17),-88,(31,-2,-13),(40,-3,-23),(-5,-13,181),(3,-12),-62,18,.69,'dor',elbow=(-22,-8))]


def ranged(aim):
    angle, target, gaze = {
        '': (0,(54,-83),3), '_high': (-45,(43,-106),-24),
        '_up': (-90,(33,-109),-43), '_low': (45,(43,-62),18),
        '_down': (90,(25,-46),33)}[aim]
    def draw(t, kick=0, fire=0):
        lerp = lambda a,b: a+(b-a)*t
        hand = add((lerp(37,target[0]),lerp(-60,target[1])),ray(-kick,angle))
        return Pose((-1-.4*kick,-54+2*t),lerp(11,5+angle*.065)-.68*kick,
                    (-18,0,0),(16,0,0),(-10-3*t-.6*kick,-44-4*t,157-2*t),hand,
                    lerp(6,gaze)-kick*.72, 4+kick,.94,'dentes' if fire else 'calmo',
                    other=.63 if angle<0 else .85,roll=lerp(-17,angle*.3-15),
                    bow=(lerp(24,angle)-kick,fire))
    return ([draw(.15),draw(.51),draw(.88),draw(1)],
            [draw(1,1,1),draw(1,6,2),draw(1,3,2),draw(.75,1,2),draw(.32,0,2)])


def actions():
    for fury in (False, True):
        for name, poses in [('idle',idle(fury)),('walk',run(fury)),('jump',jump()),
                            ('fall',fall()),('land',land()),('crouch',crouch()),('wall',wall()),
                            ('dash',dash(False)),('melee',sweep(False)),('air_dash',dash(True)),
                            ('air_melee',sweep(True))]:
            if name == 'jump':
                poses = [replace(p,crown=(-10,.90)) for p in poses]
            if name.endswith('dash'):
                poses = [replace(p,blur=i if 0<i<6 else -1,air=name.startswith('air'),
                                 face='dentes',crown=(-10,.85)) for i,p in enumerate(poses)]
            yield ('ult_' if fury else '')+name, poses
        if not fury:
            yield 'death',death()
            for aim in ('','_high','_up','_low','_down'):
                hold, shoot = ranged(aim)
                yield 'aim'+aim,hold
                yield 'shoot'+aim,shoot


def finish(img):
    # Solid one-texel ink rim from the alpha silhouette, then downsample once.
    box = img.getbbox()
    assert box[0] > 1 and box[1] > 1 and box[2] < img.width-1 and box[3] < img.height-1, box
    x,y = box[0]//S-2, box[1]//S-2
    w,h = box[2]//S+3-x, box[3]//S+3-y
    pic = img.crop((x*S,y*S,(x+w)*S,(y+h)*S))
    rim = Image.new('RGBA',pic.size,'#'+K)
    rim.putalpha(pic.getchannel('A').filter(ImageFilter.MaxFilter(7)))
    rim.alpha_composite(pic)
    small = rim.resize((w,h),Image.Resampling.LANCZOS)
    alpha = small.getchannel('A').point(lambda v: 0 if v<31 else 255 if v>222 else v)
    rgb = small.convert('RGB').filter(ImageFilter.UnsharpMask(.82,95,7))
    rgb.putalpha(alpha)
    box = alpha.getbbox()
    return rgb.crop(box), ORIGIN[0]-x-box[0], ORIGIN[1]-y-box[1]


def check(name,i,pic,px,py):
    sweep = name.endswith('melee')
    k = .515 if sweep else .55
    base, floor = (63 if sweep else 72),(141 if name.endswith('wall') else 145)
    extents = (-px,-py,pic.width-px,pic.height-py)
    ok = (base-px*k >= 2 and floor-py*k >= 61 and
          base+extents[2]*k <= 142 and floor+extents[3]*k <= 151)
    if not ok:
        print('cartão',name,i,extents)
    if i==0 and (name.endswith('idle') or sweep):
        print(name,extents)
    return ok


def proofs(pages):
    for j in range(0,len(pages),6):
        lines=list(pages.items())[j:j+6]
        w,h = 267,180
        canvas = Image.new('RGB',(8*w,h*len(lines)),'#22303a')
        d = ImageDraw.Draw(canvas)
        for n,(label,row) in enumerate(lines):
            d.rectangle((0,n*h,8*w,n*h+h-1),fill='#304052' if n%2 else '#61515b')
            for k,(pic,px,py) in enumerate(row):
                x,y = k*w+(115 if label.endswith('melee') else 132),n*h+162
                d.line((k*w,y,(k+1)*w,y),fill='#847469')
                d.line((x,y-5,x,y+4),fill='#dfcb9d')
                canvas.paste(pic,(x-px,y-py),pic)
            d.text((4,n*h+1),label,font=ImageFont.load_default(size=12))
        canvas.save(PROOF / f'folha{j//6}.png')
    sample=Image.new('RGB',(6*142, 6*92),'#15323c')
    d=ImageDraw.Draw(sample)
    for i,(label,row) in enumerate(pages.items()):
        p,px,py=row[0 if label.endswith('melee') else len(row)//2]
        x,y = i%6*142,i//6*92
        d.rectangle((x,y,x+141,y+91),outline='#56747b')
        d.text((x+3,y+2),label,fill='#b1bcb6')
        p=p.resize((round(p.width*.5),round(p.height*.5)), Image.Resampling.BILINEAR)
        sample.paste(p,(x+(61 if label.endswith('melee') else 72)-round(px*.5),y+84-round(py*.5)),p)
    sample.save(PROOF / 'cartoes.png')


def atlas(pages):
    rects, stamps = {}, []
    x,y,depth = 4,4,0
    for label,row in pages.items():
        rects[label]=[]
        for pic,px,py in row:
            w,h=pic.size
            if x+w+4 > 2048:
                x,y,depth = 4,y+depth+8,0
            stamps.append((pic,(x,y)))
            rects[label].append([x,y,w,h,px,py])
            depth=max(depth,h)
            x+=w+8
    sheet=Image.new('RGBA',(2048,y+depth+4))
    for pic,xy in stamps:
        sheet.paste(pic,xy)
    print('atlas',sheet.size,len(rects),'clipes',len(stamps),'poses')
    src = '# Breu · tools/breu/breu.py · 2× · [x, y, w, h, sola_x, sola_y]\nextends RefCounted\n\nconst CLIPS := {\n'
    src += ''.join(f'\t"{k}": {json.dumps(row)},\n' for k,row in rects.items()) + '}\n'
    sheet.save(DEV / 'cast/knight_breu.png')
    (DEV / 'cast/breu_atlas.gd').write_text(src)
    portrait=Image.open(SRC / 'busto.png').convert('RGB').resize((640,640),Image.Resampling.LANCZOS)
    portrait.save(DEV / 'ui/breu.png')


def main():
    PROOF.mkdir(exist_ok=True,parents=True)
    pages = {}
    ok=True
    for name,poses in actions():
        frames=[]
        for i,p in enumerate(poses):
            if not p.wind and not name.endswith(('idle','walk','wall')):
                p=replace(p,wind=i*1.12)
            frame=finish(paint(p,name.startswith('ult_')))
            ok = check(name,i,*frame) and ok
            frames.append(frame)
        pages[name]=frames
    if '--prova' in sys.argv:
        proofs(pages)
    else:
        assert ok
        atlas(pages)


if __name__ == '__main__':
    main()
