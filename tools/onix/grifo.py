"""Grifo: run python -B tools/onix/grifo.py to bake the Dev knight set."""
from math import atan2, degrees

from costume import bow
from generate import COUNTS, export, figure, frame, inspect, portrait
from ink import (Ink, INK, BLACK, VOID, BLUE, STEEL, ICE, WHITE, BRASS, GOLD,
                 LIGHT, RED, BLOOD, WINE, FIRE)
from rig import joint


class Verdigris(Ink):
    palette = {
        VOID: '051823', BLACK: '0c3143', BLUE: '146077', STEEL: '409799', ICE: '9defd4',
        BRASS: 'af5323', GOLD: 'ffc249', LIGHT: 'fff4b8', RED: '1bfed7',
        BLOOD: '038e91', WINE: '073e5a', FIRE: '80ffe1',
        '3b1732': '003753', 'd32728': '058390', 'ff912c': '90f4d0',
    }

    def paint(self, col):
        super().paint(self.palette.get(col, col) if isinstance(col, str) else col)

    def grad(self, xy, *colors):
        return super().grad(xy, *(self.palette.get(c, c) for c in colors))


def mask(d, s):
    p = d.p
    # Three swept vanes, inlaid cheek plate and hooked golden beak.
    for i in range(3):
        with d.at(complex(i, 4*i), -4*i):
            p(BRASS, -1,-6, -23,-16, -15,-5, -5,0, edge=INK, w=1.2)
            p(GOLD, -1,-6, -22,-15, -13,-7, -6,-4)
            p(LIGHT, -2,-6, -22,-15, -15,-10)
    p(BLACK, -12,4, -12,-7, -6,-14, 4,-15, 12,-9, 14,2, 8,12, -5,10, edge=INK)
    p(BLUE, -11,-6, -6,-14, 3,-14, 12,-8, 1,-9, -3,-2)
    p(ICE, -10,-9, -6,-14, 4,-15, 11,-10, 3,-12, -5,-12)
    p(BRASS, -6,-1, -1,-14, 5,-16, 13,-9, 15,-3, 8,0, 5,-6)
    p(GOLD, -3,-6, 1,-14, 5,-16, 13,-8, 4,-11)
    p(LIGHT, 1,-14, 5,-16, 12,-9, 4,-13)
    p(INK, -7,-6, 9,-1, 14,-5, 12,6, 4,10, -4,6)
    p(GOLD, -11,-10, 11,-4, 16,-7, 11,-1, 1,-4)
    p(LIGHT, -11,-10, 11,-4, 6,-4)
    d.glow(RED, 6,0, 9 if s.fury else 6, 4, .85)
    p(WHITE, 0,-2, 10,0, 6,2, 4,1)
    p(BRASS, 11,-2, 19,2, 16,9, 15,5, 8,4, edge=INK, w=1)
    p(GOLD, 11,-2, 19,2, 16,8, 16,3, 9,2)
    p(LIGHT, 11,-2, 19,2, 15,2, 10,0)
    p(STEEL, -7,0, 6,5, 4,11, -6,9, -10,4, edge=INK, w=1)
    p(BLACK, -7,2, 4,6, 3,10, -7,7)
    d.dot(INK, -8,-2, 5)
    d.dot(GOLD, -8,-2, 4)
    d.dot(BRASS, -8,-2, 2.8)
    d.dot(RED, -8,-2, 1.7)


def bracer(d, s):
    # Mount follows the far forearm. The two limbs fold in during melee and dash.
    shoulder = s.shoulder(False)
    elbow = joint(shoulder, s.hand2, 19, 21, 1 if (s.hand2-shoulder).real > -22 else -1)
    axis = s.hand2 - elbow
    angle = degrees(atan2(axis.imag, axis.real)) if s.aim is None else s.aim
    with d.at(s.hand2, angle):
        d.p(BLUE, -19,-7, 1,-8, 3,0, -14,4, -20,1, edge=INK)
        for x in (-15,-7):
            d.p(GOLD, x,-7, x+3,-7, x+4,2, x+1,3)
        if s.aim is None:
            d.p(BRASS, -20,-7, -9,-11, 9,-9, 13,-5, -14,-3, edge=INK)
            d.l(LIGHT, 1.6, -18,-8, -9,-10, 9,-9)
            d.p(GOLD, 3,-8, 10,-9, 7,0, -1,6, 3,-2, edge=INK, w=1)
            d.dot(RED, 5,-6, 2)
    if s.aim is not None:
        bow(d, s)
        with d.at(s.hand2, angle):
            for i in range(3):
                y = -10-2*i
                d.l(INK, 3.5, -12,y, -1,y)
                d.l(GOLD, 1.4, -12,y, -1,y)


def grifo(d, s):
    figure(d, s, mask, bracer)


if __name__ == '__main__':
    frames = {name: [frame(name, i, Verdigris, grifo) for i in range(count)]
              for name, count in COUNTS.items()}
    if not inspect(frames):
        raise SystemExit('Grifo exceeds the review bounds')
    export(frames, portrait(Verdigris, grifo), 'grifo')
