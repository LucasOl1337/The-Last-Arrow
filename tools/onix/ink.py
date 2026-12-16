"""Cel inks. Local paths are in model space; no external artwork or fonts."""
from contextlib import contextmanager
from functools import lru_cache
from math import atan2, degrees, pi

import cairo
from PIL import Image

INK = '090716'
VOID = '120e20'
BLACK = '20192f'
BLUE = '3d3554'
STEEL = '726789'
ICE = 'babad9'
WHITE = 'f8f3fd'
BRASS = '9f492f'
GOLD = 'ffb64c'
LIGHT = 'fff0ac'
RED = 'fb3222'
BLOOD = 'a41025'
WINE = '590e2a'
FIRE = 'ff7416'


@lru_cache(None)
def rgb(color):
    return tuple(v/255 for v in bytes.fromhex(color))


class Ink:
    def __init__(self, width, height, density, pivot):
        self.img = cairo.ImageSurface(cairo.FORMAT_ARGB32, width*density, height*density)
        c = self.ctx = cairo.Context(self.img)
        self.size = width, height
        c.scale(density, density)
        c.translate(*pivot)
        c.set_line_join(cairo.LINE_JOIN_ROUND)
        c.set_line_cap(cairo.LINE_CAP_ROUND)
        self.large = width == 640

    def finish(self):
        self.img.flush()
        img = Image.frombytes('RGBa', (self.img.get_width(), self.img.get_height()),
                              self.img.get_data(), 'raw', 'BGRa').convert('RGBA')
        return img.resize(self.size, Image.Resampling.LANCZOS)

    @contextmanager
    def at(self, p=0j, rot=0, sx=1, sy=1):
        c = self.ctx
        c.save()
        c.translate(p.real, p.imag)
        c.rotate(rot*pi/180)
        c.scale(sx, sy)
        try:
            yield
        finally:
            c.restore()

    def bone(self, a, b, ref, width=1):
        d = b-a
        return self.at(a, degrees(atan2(-d.real, d.imag)), width, max(.04, abs(d)/ref))

    def paint(self, color):
        if isinstance(color, str):
            self.ctx.set_source_rgba(*rgb(color))
        else:
            self.ctx.set_source(color)

    def grad(self, xy, *colors):
        g = cairo.LinearGradient(*xy)
        for i, col in enumerate(colors):
            g.add_color_stop_rgba(i/(len(colors)-1), *rgb(col if len(col) == 8 else col+'ff'))
        return g

    def path(self, pts):
        c = self.ctx
        c.move_to(*pts[:2])
        for i in range(2, len(pts), 2):
            c.line_to(pts[i], pts[i+1])

    def p(self, fill, *pts, edge=None, w=1.45):
        c = self.ctx
        self.path(pts)
        c.close_path()
        if edge:
            self.paint(edge)
            c.set_line_width(2*w)
            c.stroke_preserve()
        self.paint(fill)
        c.fill()

    def l(self, color, w, *pts):
        self.path(pts)
        self.paint(color)
        self.ctx.set_line_width(w)
        self.ctx.stroke()

    def dot(self, color, x, y, r):
        self.ctx.arc(x,y,r,0,2*pi)
        self.paint(color)
        self.ctx.fill()

    def glow(self, col, x, y, w, h, opacity=.65):
        with self.at(complex(x, y), 0, w, h):
            g = cairo.RadialGradient(0,0,0,0,0,1)
            for s, alpha in [(0,1), (.38,.56), (1,0)]:
                g.add_color_stop_rgba(s, *rgb(col), alpha*opacity)
            self.dot(g, 0,0,1)

    def spark(self, x, y, size, tilt, color=LIGHT):
        with self.at(complex(x, y), tilt, size, size):
            self.p(color, 0,-1, .38,0, -.12,1, -.23,.24)
