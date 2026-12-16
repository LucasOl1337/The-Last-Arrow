"""Secondary motion and props, painted as flat, overlapping cels."""
from math import sin
from ink import (INK, VOID, BLACK, BLUE, STEEL, ICE, WHITE, BRASS, GOLD, LIGHT,
                 RED, BLOOD, WINE, FIRE)
from rig import rot


def sword(d,s):
    p, l = d.p, d.l
    hung = s.grip is None
    base = s.sling if hung else s.grip
    angle = s.back if hung else s.cut
    with d.at(base,angle):
        p(VOID, -29,-2.8, 1,-3.6, 1,3.6, -29,2.8, edge=INK)
        p(BRASS, -28,-2, -5,-2.6, -3,.3, -28,1)
        for i in range(-24,-3,4):
            l(BLACK,2,i,-2, i+2,2)
        p(BLUE, -35,0, -31,-5, -26,-3, -26,3, -31,5, edge=INK, w=1.2)
        p(GOLD, -35,0, -31,-5, -26,-3, -32,-1, -28,3)
        # Broad straight silhouette, chisel facets and a long, dark fuller.
        with d.at(0j,0,s.depth,1):
            p(BLUE, 0,-7, 8,-10, 16,-10, 18,-8, 72,-8, 87,0,
              72,8, 18,8, 16,10, 8,10, 0,7, edge=INK, w=1.5)
            p(STEEL, 6,-7, 16,-10, 18,-8, 72,-8, 87,0, 15,-1)
            p(ICE, 9,-9, 16,-10, 18,-8, 72,-8, 87,0, 70,-5, 18,-5)
            p(WHITE, 18,-8, 72,-8, 87,0, 72,-6.2, 32,-6.2)
            p(BLACK, 8,0, 70,0, 84,0, 69,5, 19,5, 15,9, 3,5)
            p(ICE, 16,9, 19,5, 69,5, 87,0, 72,8, 18,8)
            p(WHITE, 19,7, 72,6, 87,0, 72,8, 18,8)
            p(VOID, 9,-6, 22,-3, 67,-3, 76,0, 67,3, 22,3, 9,6)
            p(BRASS, 10,-5, 23,0, 60,0, 20,1.5, 10,5)
            p(GOLD, 11,-4, 25,0, 11,4, 16,0)
            p(LIGHT, 15,-2, 24,0, 15,2, 18,0)
            for x in (34,46,58):
                p(GOLD, x-3,0, x+1,-2.3, x+4,0, x+1,2.3)
                p(INK, x,0, x+1,-1, x+2,0, x+1,1)
            if s.fury or (not hung and s.arc < 5):
                d.glow(RED,42,0,50,10,.63)
                p(FIRE, 9,-4, 74,0, 9,4)
                p(LIGHT, 9,-1.6, 77,0, 9,1.6)
                p(LIGHT, 16,5, 72,4, 87,0, 72,8, 18,8)
                if s.fury:
                    p(GOLD, 15,-10, 68,-9, 87,0, 69,-6, 19,-6)
                    p(LIGHT, 16,-8, 70,-8, 85,0, 69,-6)
        p(BLACK, -4,-6, -1,-16, 9,-21, 6,-12, 11,-5, 15,0, 11,5, 6,12,
          9,21, -1,16, -4,6, edge=INK)
        for side in (1,-1):
            with d.at(0j,0,1,side):
                p(BLUE, -3,0, -1,15, 9,21, 3,12, 6,6)
                p(GOLD, -2,10, 0,16, 9,21, 4,16)
                p(ICE, 9,21, 4,11, 9,4, 6,12)
                p(WHITE, 9,21, 4,16, 6,16)
        p(BRASS, -5,0, 3,-8, 16,0, 3,8)
        p(GOLD, -5,0, 3,-8, 16,0, 4,-4)
        p(INK, -2,0, 3,-5, 12,0, 3,5)
        p(RED, 0,0, 3,-3.5, 9,0, 3,3.5)
        p(LIGHT, 1,0, 3,-2, 7,0, 3,1)


def bow(d,s):
    p,l = d.p,d.l
    firing = s.fire >= 0
    with d.at(s.hand2,s.aim):
        n = (-6, 11, 12, 6, 1)[s.fire+1] if s.fire < 4 else -3
        # Black stock, splayed limbs, taut light string; no reliance on engine FX.
        p(BLACK, -16,-6, -8,-10, 18,-10, 19,-4, 6,-3, 2,3, -3,3, -4,-4, -13,-2, edge=INK)
        p(BRASS, -15,-6, -8,-9, 18,-8, 12,-5, -8,-5, -13,-2)
        p(GOLD, -10,-9, 17,-9, 5,-7, -6,-7)
        p(STEEL, -15,-6, -10,-9, -11,-4)
        p(INK, -1,-5, 5,-13, 9,-12, 7,-6)
        p(ICE, 5,-13, 9,-12, 8,-10)
        with d.at(16-7j):
            for side in (1,-1):
                with d.at(0j,0,1,side):
                    l(INK,2.6, -12,20, n-16,0)
                    l(LIGHT,1.22, -12,20, n-16,0)
                    p(VOID, -4,0, -3,7, -6,13, -14,18, -13,22, 0,16, 5,7, 4,0, edge=INK, w=1.15)
                    p(BRASS, 1,0, -2,11, -10,20, 0,16, 5,7, 4,0)
                    p(GOLD, 3,1, 0,12, -13,22, 0,16, 5,7)
                    p(LIGHT, 5,5, 0,16, -10,20, -1,14)
                    p(ICE, -7,14, -15,16, -13,22, -10,19)
            p(BLACK, -6,0, 0,-6, 9,0, 0,6, edge=INK, w=1)
            p(RED, -4,0, 0,-4, 6,0, 0,4)
            p(LIGHT, -1,0, 0,-2, 4,0, 0,2)
        if not firing or s.fire == 0:
            with d.at((5 if firing else 0)-7j):
                l(INK,3.6, -6,0, 28,0)
                l(WHITE,1.8, -6,0, 27,0)
                p(GOLD, 23,-4, 34,0, 23,4, 25,0, edge=INK, w=.86)
                p(LIGHT, 23,-4, 34,0, 26,0)
        if firing and s.fire <= 2:
            length = .48 if s.aim < -67 else (.64 if s.aim > 65 else 1)
            with d.at(23-7j,0,length*(1-.25*s.fire),1-.25*s.fire):
                d.glow(FIRE, 8,0,22,16,.82)
                p(FIRE, -3,0, 6,-4, 1,-13, 13,-4, 26,-7, 19,-1, 32,1, 14,3, 4,11, 6,3)
                p(LIGHT, -3,0, 8,-2, 5,-7, 13,-2, 31,0, 13,1, 6,6, 8,1)
                p(WHITE, -3,0, 10,-1, 21,0, 8,1)


def scarf(d,s):
    p=d.p
    with d.at(s.neck, s.lean*.38):
        p(WINE,-14,-5, -3,-3, 11,-4, 14,-1, 9,8, 1,9, -11,6, -15,1, edge=INK, w=1.2)
        p(BLOOD,-13,-4, -3,-2, 11,-4, 14,-1, 7,6, -2,4)
        p(RED,-13,-4, -2,0, 10,-3, 14,-1, 4,3, -5,2)
        p(GOLD,10,-3, 14,-1, 4,3, 9,-.6)
        p(RED,-4,3, 7,5, 12,2, 8,7, 4,8)
        p(FIRE,5,8, 10,5, 8,7)


def ribbons(d,s):
    p=d.p
    # A short, split cape is rigged to the hip; two tails trail from the gorget.
    # The cape pools horizontally under the body in the final two death cels.
    settle = min(1, max(0, (s.gone-.6)*4))
    with d.at(s.bone(-6-14j), -s.mantle*.85+s.drag*28, 1+s.drag*.45, 1-.84*settle):
        p(VOID,-3,-3, -12,9, -32,20, -43,33, -27,29, -33,36, -14,30, 3,17, edge=INK)
        p(WINE,-6,1, -15,11, -32,20, -43,33, -24,24)
        p(BLOOD,-28,18, -42,31, -33,26, -14,12)
        p(BLUE,-9,16, -32,35, -18,25)
    for j in (1,0):
        stretch = 1 + s.drag*.25 + .14*s.fury + (.12 if not s.gone and not s.brace else 0)
        if s.mantle < -10:
            stretch -= min(.30, (-10-s.mantle)*.021)
        if s.brace:
            stretch *= .88
        with d.at(s.neck-7, -s.mantle + 12 - j*24 + 2*sin(s.wave-.5) + 14*settle,
                  stretch, 1):
            # Delayed rotation along the chain; monotonic phase from knot to tear.
            top,mid,bot=[],[],[]
            for k,(x,y,w) in enumerate([(0,0,4),(-13,-1,7),(-26,-5,6.6),(-40,-6,5.6),
                                        (-55,-2,5),(-62,-4,3),(-74,-9,.25)]):
                lag = (1.4+2*s.drag)*sin(s.wave-.84*k+.9*j)*k*.46
                x *= 1-.20*j
                y = y*(1-.8*s.drag)+lag+2*j
                w *= (1-.28*j)*(1+.17*s.fury)
                top.extend((x,y-w)); mid.extend((x,y-w*.46)); bot.extend((x,y+w))
            def rev(line):
                return [v for pair in reversed(list(zip(line[::2],line[1::2]))) for v in pair]
            p(WINE if j else BLOOD, *top, *rev(bot), edge=INK, w=1.35)
            p(BLOOD if j else RED,*top, *rev(mid))
            p(RED if j else FIRE,*top[:8],*rev(mid[2:8]))
            p(BLOOD if j else RED, *mid[6:10], bot[8]-15, bot[9]+3, *rev(bot[6:10]))
            p(WINE,*mid[:6], *rev(bot[:4]))
            p(GOLD, *top[2:8], mid[4],mid[5])
            if s.fury:
                p(GOLD, *mid[2:], *rev(bot[6:10]))
                p(LIGHT, *top[4:10], mid[6],mid[7])
                for i in (0,1,2):
                    x,y = top[6+2*i:8+2*i]
                    p(RED, x+10,y+3, x-8,y-15-4*sin(s.wave+i), x-4,y-5, x-14,y-7, x-5,y+4)
                    p(GOLD, x+5,y+2, x-3,y-7, x-1,y+1, x-9,y-5, x-4,y+4)


def effects(d,s):
    p=d.p
    if s.rush:
        with d.at(s.hip, 0, .55+.45*s.rush, .25+.75*s.rush):
            for x,y in [(-112,-23), (-96,-12), (-115,7), (-82,16)]:
                p('e81525a2', x,y, x+80,y-7, x+120,y+2, x+52,y+3)
                p(FIRE if s.fury else RED, x+5,y, x+72,y-2, x+51,y+1)
                p(LIGHT, x+25,y, x+55,y-1, x+48,y+.3)
    if 0 <= s.arc <= 4:
        # A cel of the blade's previous edge, not a second hit indicator.
        tip = s.grip + rot(s.cut)*84
        with d.at(tip, (1, 5, 10, 15, 22)[s.arc], 1, (.74,.83,.93,.87,.70)[s.arc]):
            p('f72b245d', -2,2, -22,-32, -56,-52, -115,-75, -62,-75, -29,-63, -9,-40)
            p('ff7c19bd' if s.fury else 'ffa634a0', 0,0, -13,-32, -32,-55, -85,-78, -49,-73, -20,-56, -6,-34)
            p('ffdc77', -1,0, -8,-31, -23,-56, -48,-72, -20,-58, -6,-35)
            p(LIGHT, -1,0, -8,-37, -22,-57, -5,-38)
            p(GOLD, -23,-34, -38,-49, -85,-65, -47,-57)
