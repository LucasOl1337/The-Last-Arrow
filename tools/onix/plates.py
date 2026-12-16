"""Hand-cut parts for the black harness. Near = the fused, oversized arm."""
from math import sin
from ink import (INK, VOID, BLACK, BLUE, STEEL, ICE, WHITE, BRASS, GOLD, LIGHT,
                 RED, BLOOD, WINE, FIRE)
from rig import joint, rot


def helm(d, s):
    p, l = d.p, d.l
    # Razor swept back from the far temple, then the brow and a split mandible.
    p(BLACK, 3,-6, 1,-15, 9,-9, 10,-3, edge=INK, w=1.1)
    p(GOLD, 1,-15, 9,-9, 10,-4, 8,-8)
    if s.fury:
        for x,y,z in [(4,-10,10),(-2,-11,15),(-11,-8,18)]:
            with d.at(complex(x,y), -19+x*1.8+3*sin(s.wave+x)):
                p(RED, -3,2, -5,-z*.67, -2,-z*.48, -1,-z-3, 2,-z*.47, 4,-z*.58, 3,1)
                p(GOLD, -2,2, -2,-z*.58, 0,-z*.41, 0,-z, 3,-1)
                p(LIGHT, 0,2, 1,-z*.50, 2,0)
    p(VOID, -10,5, -11,-5, -6,-10, 2,-11, 9,-7, 12,-2, 10,1, 10,6, 6,11,
      -2,9, -7,6, edge=INK)
    p(BLACK, -10,4, -11,-5, -6,-10, 2,-11, 9,-7, 12,-2, 2,-3, -1,3)
    p(BLUE, -10,-5, -6,-10, 2,-11, 10,-5, 3,-7, 0,-5, -6,-6, -1,-7)
    p(ICE, -10,-5, -6,-10, 2,-11, 0,-9.5, -5,-9)
    p(STEEL, 2,-11, 7,-8, 10,-5, 4,-7)
    p(WHITE, -5,-10, 2,-11, 6,-9, 2,-10)
    p(INK, -5,-3, 11,-2.9, 10,2, 6,10, -1,5)
    # Two layered cheek blades with a negative wedge left open under the eye.
    p(BLUE, -7,0, -3,0, 3,3, 5,10, -1,8, -7,5)
    p(VOID, -7,1, 1,4, 3,9, -4,6)
    p(STEEL, -4,1, 3,3, 5,10, 2,5)
    p(BLACK, 9,.5, 11,2, 9,8, 6,11, 6,5)
    p(GOLD, 11,1, 10,6, 6,11, 8,6)
    p(ICE, 8,2, 10,1, 9,3, 7,6)
    # Broken diamond motif: the bright slit forks, and burns down into the chin.
    if s.gone < .88:
        d.glow(RED, 6,.2,12,6,.87)
        p(RED, -4,-3, 6,-1.7, 12,-3, 10,.6, 7,1, 5.8,9, 3,1.4)
        p(GOLD, -3,-2.5, 6,-1.2, 12,-2.7, 10,-.2, 7,.6, 5.8,7, 4,1)
        p('ffffee', -1,-2, 6,-.86, 11.8,-2.6, 9.2,-.5, 6,.6, 5.8,3.9, 4,.2)
        p(LIGHT, 6,-.5, 13.8,-2.7, 9,-.45)
    p(BLACK, -7,-4, 1,-6, 11.9,-4, 14,-2.4, 6,-1.65, -1,-3.3)
    p(STEEL, -4,-4.3, 0,-6.3, 8,-4.8, 13,-3, 3,-4.4)
    p(ICE, 4,-5.6, 11.5,-4.6, 14,-2.4, 9,-3.6)
    p(LIGHT, 11.5,-4.6, 14,-2.4, 11,-2.2, 12,-3)
    # A forked, swept-back obsidian pinion rather than a symmetric pair of horns.
    p(BLACK, -1,-2, -2,2, -6,5, -13,2, -19,-5, -12,-2, -18,-8,
      -21,-17, -12,-10, -6,-9, edge=INK, w=1.15)
    p(BLUE, -21,-17, -11,-9.7, -6,-9, -1,-2, -9,-6, -15,-8)
    p(STEEL, -21,-17, -12,-10, -6,-9, -1,-2, -7,-7.3, -13,-9)
    p(WHITE, -21,-17, -12,-10, -6,-9, -13,-9.5)
    p(INK, -19,-13, -12,-7, -4,-3, -6,1, -12,-2)
    p(STEEL, -19,-5, -10,-1, -13,0)
    p(BRASS, -15,-8, -7,-4, -4,0, -6,3, -9,-2)
    p(GOLD, -14,-7.4, -6,-3.8, -4,0, -7,-2.3)
    p(FIRE, -19,-5, -9,-.8, -6,2.4, -11,.8)
    if d.large:
        l(INK,.34, -6,-8.8, -2,-6.2, -1,-5.4)
        l(ICE,.17, -3,-6.4, 2.4,-7.8, 4.1,-7.5)
        p(INK, -5,2, 1.8,4.5, 2.9,6.6, 1,5.5)
        for x in [-.7, .4, 1.5]:
            l(BLUE,.35, x,5.3+.42*x, x+.9,7.5+.42*x)
        d.dot(INK, -6.1,-.5,1.95)
        d.dot(BRASS, -6.1,-.5,1.62)
        d.dot(GOLD, -6.3,-.8,1.35)
        d.dot(BLACK, -6.16,-.57,1.15)
        d.spark(-6.14,-.64,1.2,-24,LIGHT)
        for x,y in [(-12,-7.8), (-11,-6.8), (0,-8.7), (4,-9.2), (.7,-4.1), (7,-4.6)]:
            l(ICE,.098, x,y, x-1.4,y+1.8)
        l(LIGHT,.18, 8.4,4.3, 6.2,9.2)
        l(RED,.23, -2.4,2.8, 1,4.5, 2.4,7.7)
        d.glow(FIRE, 7,.18,10,4,.28)
        d.glow(LIGHT, 8,-.5,9,.52,.58)


def cuirass(d, s):
    p, l = d.p, d.l
    with d.at(s.hip, s.lean):
        p(VOID, -10,4, -12,-12, -17,-28, -7,-34, 10,-34, 16,-25, 11,-12, 9,4, edge=INK)
        # Overlapping, downward pointing abdominal lames.
        for i in range(3):
            with d.at(complex(0, -4-i*5.1), 0, 1+i*.08, 1):
                p(BLACK, -10,-7, 10,-6, 10,1, 5,5, -9,2, edge=INK, w=.85)
                p(BLUE, -7,0, 5,2, 10,-2, 10,1, 5,4)
                p(ICE, 10,-3, 10.5,.4, 5,4)
        p(BLACK, -12,-30, 11,-32, 17,-25, 14,-19, 6,-13, -9,-20, edge=INK, w=1.1)
        p(BLUE, 6,-14, 9,-26, 15,-28, 17,-25, 14,-19)
        p(STEEL, 9,-24, 14,-28, 17,-25, 11,-23, 6,-15)
        p(ICE, 15,-27, 17,-25, 14,-19, 7,-14, 13,-21)
        p(LIGHT, 17,-25, 16,-20, 13,-18)
        p(INK, -6,-28, 2,-23, 11,-28, 7,-22, 5,-16, 0,-22)
        p(BRASS, -3,-26, 4,-22, 11,-26, 6,-21, 5,-16, 2,-21)
        p(GOLD, -3,-26, 4,-23, 11,-27, 6,-22, 5,-19, 3,-22)
        p(LIGHT, 0,-25, 4,-23, 8,-25, 4,-21)
        p(INK, -11,-6, 10,-4, 10,2, -10,1)
        l(BRASS,1.3, -7,-4, 9,-2)
        p(GOLD, 1,-4, 6,-5, 9,-2, 6,2, 1,1, edge=INK, w=.9)
        p(BRASS, 4,-3, 7,-2, 5,0, 3,-1)
        # Split hanging tabard and a fluted hip skirt, on different pivots.
        with d.at(2+1j, -12-s.drag*34 + sin(s.wave-.7)*4):
            p(WINE, -8,-2, 7,-2, 10,14, 6,25, 3,20, 1,24, -8,18, edge=INK, w=1)
            p(BLOOD, 0,1, 7,-2, 10,14, 6,24, 4,17)
            p(RED, 6,1, 10,14, 6,25, 7,14)
            p(GOLD, 1,13, 7,16, 6,20)
        with d.at(-5+1j, -s.lean-10+s.drag*40, 1, 1 if s.gone < .8 else .54):
            p(BLACK, -8,-4, 5,-1, 7,10, -4,16, -14,12, edge=INK, w=1.2)
            p(BLUE, -9,-4, 2,-1, -8,1, -13,11)
            p(STEEL, -9,-4, -7,-3, -14,12)
            p(BLUE, -13,8, -3,12, 7,7, 7,10, -4,16)
            p(ICE, 6,5, 7,10, -4,16, 5,9)
            l(INK,1.3, -9,3, -2,6, 4,4)
            l(STEEL,.8, -9,4, -2,7)


def leg(d, s, near):
    p, l = d.p, d.l
    top = s.hip + (-6 if near else 6)
    foot = s.near if near else s.far
    angle = s.boot if near else s.boot2
    k = joint(top, foot, 25.5, 27, -1)
    # In profile the folds of the thigh run under the knee cap.
    with d.bone(top,k,26):
        p(VOID, -8,-3, 7,-3, 7,10, 5,27, -5,28, -8,9, edge=INK)
        p(BLACK, -7,3, 7,0, 6,15, -4,21)
        p(BLUE, 0,6, 7,1, 6,16, 2,20)
        p(STEEL if near else BLUE, 7,5, 6,17, 3,14)
        p(INK, -8,11, 6,7, 6,10, -7,15)
        p(BRASS, -6,12, 0,10, -6,14)
    with d.bone(k,foot,27):
        p(VOID, -6,0, 6,0, 4,26, -4,28, -7.5,11, edge=INK)
        p(BLACK, -6,6, 5,3, 4,24, -1,26, -6,12)
        p(BLUE, .5,4, 6,1, 4,23, 1.5,25)
        p(STEEL if near else ICE, 6,5, 4,23, 2,20)
        p(STEEL, -7,5, -6,6, -4,22, -7.5,11)
        p(ICE, -7,5, -5,6, -7,13)
        p(INK, -7,11, -2,15, 5,12, -1,18)
        p(BLUE, -7,13, -1,17, 4,14, -1,20)
        p(BLUE, -8,-2, 1,-7, 8,-6, 9,1, 2,9, -6,5, edge=INK, w=1.3)
        p(BLACK, -8,-2, 2,-3, 2,9, -6,5)
        p(STEEL, -7,-2, 1,-7, 8,-6, 1,-4)
        p(WHITE if near else ICE, 8,-6, 9,1, 2,9, 6,0)
        p(GOLD if near else BRASS, 0,-3, 6,-5, 3,0)
    with d.at(foot,angle):
        p(BLACK, -5,-6, 4,-4, 7,-1, 13,1, 14,4, 12,5, -5,5, edge=INK, w=1.1)
        p(BLUE, -5,-5, 4,-4, 7,-1, 13,1, 1,1)
        p(ICE, 5,-3, 13,1, 7,1)
        p(INK, -6,2, 13,3, 14,5, -6,5)
        p(STEEL, -6,-3, -3,0, -6,4)
        l(BRASS,1, 2,2, 13,3)
        if not near:
            p('1c10314d', -5,-6, 5,-4, 14,1, 13,5, -5,5)


def arm(d, s, near):
    p = d.p
    shoulder = s.shoulder(near)
    hand = s.hand if near else s.hand2
    elbow = joint(shoulder, hand, 19, 21, 1 if (hand-shoulder).real > -22 else -1)
    if s.brace and near:
        elbow = -2-60j
    if s.gone >= .8:
        elbow = complex(elbow.real, -11 if near else -15)
    with d.bone(shoulder, elbow, 19, 1 if near else .84):
        p(VOID, -6,-4, 6,-4, 6,18, 0,23, -6,20, -8,6, edge=INK)
        p(BLACK, -6,2, 6,4, 5,17, 0,18, -6,14)
        p(BLUE, 3,3, 6,7, 5,16, 2,16)
        p(STEEL, -6,6, -4,8, -6,16)
        p(BRASS, -7,10, 5,12, 6,15, -6,13)
        p(GOLD, 1,11, 5,12, 6,15, 3,14)
    d.dot(INK, elbow.real, elbow.imag, 7.3 if near else 5.9)
    with d.bone(elbow, hand, 21):
        if near:
            p(BLACK, -11,-5, -3,-2, 6,0, 9,10, 5,19, -6,19, -10,9, edge=INK)
            p(BLUE, -11,-5, 0,1, -4,11, -6,18, -10,8)
            p(ICE, -11,-5, -8,-1, -8,11, -10,8)
            p(STEEL, 5,1, 9,10, 4,18, 6,11)
            # Furnace seams across the gauntlet are large enough to survive 1/2x.
            for j in range(2):
                with d.at(complex(.65*j, 6.5*j), 0, 1-.17*j, 1):
                    p(INK, -10,0, -1,6, 7,2, 7,7, -2,13, -10,6)
                    p(RED, -10,2, -1,6, 7,3, 6,6, -2,12, -9,7)
                    p(GOLD, -10,2, -1,6, 7,3, -2,9.7)
                    p(LIGHT, -6,4, -1,6, 3,4, -1,8)
            if s.fury:
                d.glow(FIRE, 0,9,17,15,.58)
                p(LIGHT, -1,-1, 1,8, -1,17, -4,9)
        else:
            p(VOID, -6,-2, 5,-2, 6,5, 4,19, -4,20, -6,9, edge=INK, w=1.15)
            p(BLUE, -6,0, -1,4, -3,17)
            p(ICE, 3,0, 6,4, 4,16)
            p(BRASS, -5,12, 5,10, 4,15, -4,16)
            p(GOLD, -1,12, 5,10, 4,13)


def fist(d,s,near):
    p = d.p
    hand = s.hand if near else s.hand2
    if s.brace:
        with d.at(hand):
            p(BLACK, -7,-3, 0,-5, 2,-11, 5,-9, 5,5, 1,7, -6,5, edge=INK, w=1)
            p(STEEL, -6,-3, -1,-5, 3,-9, 1,-2)
            p(GOLD, 4,-9, 5,-5, 5,5, 3,0)
        return
    twist = s.cut if s.grip is not None else (s.aim if not near and s.aim is not None else 5)
    with d.at(hand,twist,1.16 if near else .89,1.16 if near else .89):
        p(BLACK, -5,-4, 2,-5, 5,-3, 5,3, 3,6, -3,5, -5,2, edge=INK, w=1.1)
        p(BLUE, -5,-4, 2,-5, 5,-3, 2,0, -3,0)
        p(ICE, -4,-4, 2,-5, 5,-3, 2,-3)
        for x in (-2,1,4):
            p(STEEL if near else BLUE, x-1,1, x+1,-1, x,4)
        p(GOLD if near else BRASS, -5,-1, 0,0, -2,2)


def pauldron(d, s, near):
    p,l = d.p, d.l
    shoulder = s.shoulder(near)
    if not near:
        with d.at(shoulder, s.lean*.4):
            p(BLACK, -5,-8, 5,-7, 10,0, 10,6, 3,9, -7,7, edge=INK)
            p(STEEL, 0,-7, 5,-7, 10,0, 3,-4)
            p(ICE, 5,-7, 9,-5, 10,0)
            p(GOLD, 11,2, 9,5, 5,7)
        return
    turn = -3 - (s.hand-shoulder).real*.44 + s.lean*.12
    # Slide below the gorget as the sword arm swings across the chest.
    foreshorten = min(.21, max(0, (s.twist+1)*.017) + .09*s.rush)
    shoulder += (2j-1) + (6j-13)*foreshorten
    if s.gone >= .8:
        turn = -65
        shoulder = complex(shoulder.real, -16)
    with d.at(shoulder, turn, (1.12 if s.fury else 1)-foreshorten, (1.09 if s.fury else 1)-foreshorten*.4):
        # Two baffles below a huge, hooked wing. The apex repeats the visor.
        p(BLACK, -13,-4, 6,-5, 10,8, 3,17, -12,10, -17,4, edge=INK)
        p(BLUE, -17,4, -4,8, 7,5, 2,14, -13,10)
        p(ICE, -17,4, -11,7, -7,12, -13,10)
        p(BRASS, -8,9, 2,12, 9,5, 3,16)
        p(GOLD, 1,12, 9,5, 3,14)
        p(VOID, -20,-11, -12,-8, -7,-12, 2,-11, 9,-5, 11,3, 3,11, -11,5, -17,-2, edge=INK)
        p(BLACK, -19,-10, -11,-8, -6,-11, 2,-10, 8,-5, 3,7, -9,2)
        p(BLUE, -20,-11, -12,-8, -7,-12, 2,-11, 9,-5, 2,-5, -5,-7, -11,-3)
        p(STEEL, -20,-11, -14,-7, -11,-2, -15,-3)
        p(ICE, -20,-11, -12,-8, -7,-12, 2,-11, 7,-7, -6,-10, -12,-6)
        p(WHITE, -12,-8, -7,-12, 2,-11, -6,-10)
        p(BLUE, 10,3, 3,11, 6,4, 8,-5)
        p(ICE, 8,-6, 11,2, 4,10, 9,2)
        p('844345', -16,-2, -7,3, 3,10, -11,5)
        p(GOLD, -16,-2, -11,1, -6,6, -11,4)
        # Split diamond, hot and off-axis; not an eye painted on the shoulder.
        p(BRASS, -12,-5, -3,-2, 5,-5, 1,2, 2,7, -7,1)
        p(GOLD, -12,-5, -3,-2, 5,-5, 0,1, 1,5, -4,.8)
        p(LIGHT, -9,-4, -3,-2, 4,-4, -2,0)
        p(RED, -4,-2, -2,-6, 0,-2, -2,2)
        p(LIGHT, -3,-2, -2,-4, -1,-2, -2,0)
        if d.large:
            l(BLUE,.28, -10,-5, -6,-8, 1,-7, 5,-6)
            l(STEEL,.19, -15,-3, -10,2, 1,7.6)
            for x,y in [(-12,2), (7,-3), (3,8), (-10,8)]:
                d.dot(INK, x,y,.68)
                d.dot(BRASS,x,y,.53)
                d.dot(LIGHT, x-.16,y-.16,.26)
            d.glow(RED,-2,-1,5,5,.37)
        if s.fury:
            d.glow(RED, -4,-4,18,15,.66)
            for j in range(2):
                with d.at(complex(-5-j*4, -7+j*9), -10*j+sin(s.wave)*2):
                    p(VOID, 1,4, -14,-1, -28,-15, -26,-16, -10,-10, edge=INK, w=1)
                    p(RED, -28,-15, -26,-16, -10,-10, 1,4, -11,-4)
                    p(GOLD, -26,-16, -10,-10, -2,-.8, -10,-7)
                    p(LIGHT, -26,-16, -10,-10, -8,-8)
            p(LIGHT, -10,-4, -1,0, 4,-4, 0,4)
