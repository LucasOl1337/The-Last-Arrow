"""Paint the selection lettering by hand from a set of tapered, dry-brush strokes."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter
from math import hypot
import random
import numpy as np
root = Path(__file__).resolve().parents[1]
folder = root/'game/art/ui/px'
rng = random.Random(2103)
# Stroke widths are pressure at the point in the path, in a 100-unit em.
letters={
 'V':(82,[[(5,4,19),(18,59,21),(27,101,6)],[(27,99,12),(57,43,13),(84,-5,3)]]),
 'E':(66,[[(12,9,21),(7,54,18),(1,97,13)],[(3,13,19),(45,5,13),(75,-3,1)],[(8,51,14),(64,39,3)],[(0,95,14),(32,85,15),(65,79,2)]]),
 'R':(76,[[(12,9,22),(9,44,19),(0,102,7)],[(4,13,15),(37,4,12),(58,8,13),(68,18,13),(66,31,14),(54,41,16),(14,57,8)],[(24,52,15),(54,84,17),(84,105,2)]]),
 'S':(68,[[(74,4,5),(52,6,15),(30,14,19),(12,30,17),(11,40,16),(27,47,17),(50,54,18),(58,62,15),(53,75,12),(32,88,15),(8,94,13),(-5,95,2)]]),
 'U':(78,[[(13,3,22),(6,51,17),(6,75,17),(12,89,15),(25,94,15),(44,85,13),(60,63,11),(76,-2,4)],[(71,8,14),(62,65,15),(59,95,3)]]),
 'C':(78,[[(84,6,3),(63,6,15),(39,16,17),(20,36,21),(8,64,20),(9,82,15),(20,91,15),(38,93,11),(61,84,10),(77,71,1)]]),
 'O':(82,[[(54,6,10),(32,15,16),(14,41,22),(8,69,18),(14,87,16),(30,94,14),(50,86,12),(68,67,13),(76,41,15),(74,19,17),(64,9,16),(43,5,5)]]),
 '-':(52,[[(2,57,15),(54,43,3)]]),
 'P':(72,[[(14,9,20),(7,63,18),(1,105,8)],[(3,15,15),(29,6,15),(52,6,16),(64,16,18),(64,31,17),(48,47,14),(11,62,5)]])}


def stroke(d, points, color):
    for (x,y,w),(a,b,v) in zip(points,points[1:]):
        n=max(2,int(hypot(a-x,b-y)))
        for i in range(n):
            r=i/n; px=x+(a-x)*r;py=y+(b-y)*r; h=(w+r*(v-w))*.5
            d.ellipse((px-h,py-h,px+h,py+h),fill=color)


def paint(text):
    page=Image.new('L',(2304,704));d=ImageDraw.Draw(page)
    scale=3.55 if text=='VERSUS' else 4.2
    tracking=12;total=sum(letters[c][0]+tracking for c in text)-tracking
    start=(page.width-total*scale)*.5
    for char in text:
        w,strokes=letters[char]
        dy=rng.uniform(-3,3)
        for path in strokes:
            line=[(start+(x+(60-y)*.10)*scale,121+(y+dy)*scale-(start-1152)*.037,w*scale) for x,y,w in path]
            stroke(d,line,255)
            for i in range(15):
                t=rng.choice([-1,1])*rng.uniform(.35,.68)
                angle=rng.uniform(-.55,.55)
                stroke(d,[(x+t*r,y+angle*r,rng.uniform(1,6)) for x,y,r in line],rng.randint(128,255))
        start+=(w+tracking)*scale
    for _ in range(1600):
        x=rng.randrange(page.width);y=rng.randrange(page.height)
        if page.getpixel((x,y))>215:
            d.line((x,y,x+rng.randrange(2,25),y-rng.randrange(1,5)),fill=0,width=rng.randrange(1,5))
    return page.resize((576,176),Image.Resampling.LANCZOS)


# The smaller capitals need more tracking and heavier hairlines than the two headings.
caps = {
    **letters, ' ': (32, []),
    'D': (80, [[(12,8,21),(4,94,15)], [(0,13,12),(26,4,15),(50,7,15),(67,20,17),(71,40,19),(61,65,18),(38,84,16),(0,97,11)]]),
    'L': (61, [[(13,3,21),(2,95,15)], [(3,95,16),(35,86,14),(65,80,4)]]),
    'M': (96, [[(0,101,6),(8,55,16),(19,4,19),(42,75,12),(87,2,12)], [(87,6,15),(89,50,20),(92,98,10)]]),
    'J': (67, [[(6,7,13),(77,2,7)], [(59,8,20),(50,71,18),(43,87,13),(24,97,14),(9,90,13),(0,72,4)]]),
    'G': (80, [[(80,14,7),(64,4,13),(38,14,16),(12,48,21),(7,77,17),(18,94,15),(36,94,13),(65,70,9)], [(39,58,12),(74,51,13),(65,98,12)]]),
    'A': (85, [[(0,101,7),(53,2,14),(63,50,20),(79,96,11)], [(9,70,13),(85,57,5)]]),
    'I': (28, [[(20,4,20),(7,97,14)]]),
    'Ç': (78, letters['C'][1] + [[(36,94,9),(27,108,11),(42,114,11),(23,130,8)]]),
    'Õ': (82, letters['O'][1] + [[(19,-18,6),(36,-30,13),(56,-19,12),(74,-30,7)]]),
}

# Coordinates here are in the same 480×270 grid as menu.gd. Supersample the
# bristles, then store at TV density. Each ornament has its own stable seed.
S = 12


def trace(d, color, *path):
    stroke(d, [(x*S, y*S, w*S) for x,y,w in path], color)


def inscription(d, text, cx, cy, width, height, dark=False):
    pen = random.Random(text)
    scale = width / (sum(caps[c][0]+22 for c in text)-22)
    start = cx - width/2
    strokes = []
    for c in text:
        advance, paths = caps[c]
        baseline = cy - (start-cx)*.019 + pen.uniform(-.2,.2)
        for path in paths:
            strokes.append([(start+(x+(50-y)*.075)*scale, baseline+(y-50)*height/100,
                             (w+3)*height/115) for x,y,w in path])
        start += (advance+22)*scale
    if not dark:
        for line in strokes:
            trace(d, '#08151c', *((x,y+.35,w+.94) for x,y,w in line))
    for line in strokes:
        trace(d, '#231918' if dark else '#ffedc6', *line)
        trace(d, '#422920' if dark else '#fffbe1', *((x-.25*w,y-.2*w,w*.26) for x,y,w in line))


def swash(d, cx, cy, w, h, vermilion=False):
    """One loaded brush pulled upward. Let the bristles run dry at both ends."""
    pen = random.Random(w)
    pigments = ((197,54,29),(126,22,21)) if vermilion else ((255,240,162),(244,156,48))
    for i in range(-S*h, S*h+1):
        u = i/(S*h)
        edge = abs(u)**4
        if pen.random() < edge*.65:
            continue
        x0 = -w/2 + 2 + edge*pen.uniform(2,14) - u*2 + pen.uniform(-1.6,2.6)
        x1 = w/2 - 2 - edge*pen.uniform(1,16) - u*2 + pen.uniform(-2.6,1.6)
        y = cy + u*h/2
        grain = pen.randint(-12,12) + (24 if abs(u+.78)<.04 else 0)
        rgb = tuple(max(0,min(255,round(a+(b-a)*(u+1)/2+grain))) for a,b in zip(*pigments))
        pts = [(x0,y+1.5), (-w*.27,y+.25), (0,y), (w*.28,y-.52), (x1,y-1.65)]
        d.line([((cx+x)*S,py*S) for x,py in pts], rgb, pen.randint(2,5))
    for side in (-1,1):
        y = cy+side*h*.44
        trace(d, '#ffb856' if vermilion else '#fff3ac', (cx-w*.48,y+2,.08),
              (cx-w*.25,y+.65,.45), (cx+w*.04,y-.3,.18), (cx+w*.39,y-1.1,.04))


def seal(d, x, y, hot):
    # A stamped sun and a split quill, against a trailing streak of cinnabar.
    ink, glint = ('#49231a','#913220') if hot else ('#ffca68','#fff0b6')
    for offset, radius, color in [(1,13.6,'#11161a'),(0,13,'#ffbf54' if hot else '#902018')]:
        d.ellipse(((x-radius)*S,(y-radius+offset)*S,(x+radius)*S,(y+radius+offset)*S), color)
    swash(d, x+28, y, 69, 20, not hot)
    for r,start,end,weight in [(12,52,274,.8),(11,91,247,.3),(12.5,275,327,.45),(12,6,42,.45)]:
        d.arc(((x-r)*S,(y-r)*S,(x+r)*S,(y+r)*S),start,end,ink,round(weight*S))
    trace(d, ink, (x-5,y+4,1),(x-4,y-1,2.8),(x-1,y-5,3.7),(x+6,y-8,.1))
    trace(d, glint, (x-3,y+5,.3),(x+2,y+2,3.4),(x+5,y-3,2.5),(x+6,y-8,.1))
    trace(d, glint, (x-7,y+9,.25),(x-3,y+3,.9),(x+6,y-8,.1))
    for i in range(3):
        trace(d, '#ffbf54' if hot else '#902018', (x+1+i*2,y+5-i*3,1.1),(x-2+i*2,y+2-i*3,.06))
    inscription(d, 'MODO DEV', x+34, y, 45, 7.7, hot)


def focus_arrow(d):
    # Split flights and a broad gilded point echo the arrow through the logo.
    for shift, color, width in [(1,'#08191c',2.5),(0,'#ed9833',1.9),(-.35,'#fff4b9',.95)]:
        trace(d, color, (5,10+shift,.3),(18,9.6+shift,width),(70,8+shift,width*.61),(136,5+shift,width))
        for side in (-1,1):
            for i in range(3):
                x = 4 + i*4
                trace(d, color, (x,10+shift+side*4,.15),(x+4,10+shift+side*2,width*1.44),(x+8,10+shift,.4))
            trace(d, color, (129,5+shift+side*4,.05),(135,5+shift+side*1.3,width*1.5),(142,5+shift,.08))
    trace(d, '#ffe193', (21,12,.1),(47,10,.53),(112,7,.04))


def ornaments():
    # Four 92×24 links per row, then the pointer, two 80×32 seals and a leaf.
    sheet = Image.new('RGBA', (368*S,80*S))
    d = ImageDraw.Draw(sheet)
    for hot in (False, True):
        for i, (text, width) in enumerate([('DUELO EM REDE',68), ('COMO JOGAR',57), ('OPÇÕES',39), ('SAIR',23)]):
            x, y = 46+i*92, 12+hot*24
            if hot:
                swash(d, x, y, width+22, 19)
            inscription(d, text, x, y, width, 8.4, hot)
        seal(d, 159+hot*80, 64, hot)
    for side in (-1,1):
        trace(d, '#ce9247', (310,55,.1),(310+side,55-1.4*side,1.85),(310+2.2*side,55-4*side,.04))
        trace(d, '#ffe9a3', (310,55,.65),(310+2.2*side,55-4*side,.04))
    arrow = Image.new('RGBA', (144*S,18*S))
    focus_arrow(ImageDraw.Draw(arrow))
    sheet.paste(arrow, (0,48*S))
    sheet.resize((368*4,80*4), Image.Resampling.LANCZOS).save(folder/'title_ink.png')


def main():
    ornaments()
    art=Image.new('RGBA',(1152,352))
    for i,text in enumerate(('VERSUS','CO-OP')):
        ink=paint(text)
        for active in (0,1):
            shadow=ink.filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.GaussianBlur(4))
            dst=Image.new('RGBA',ink.size,'#081822');dst.putalpha(shadow)
            top,bot=('#fff9cc','#ffab38') if active else ('#eaf7eb','#a2c7c4')
            rgb=Image.new('RGB',ink.size);d=ImageDraw.Draw(rgb)
            for y in range(176):
                t=min(1,max(0,(y-37)/100))
                c=tuple(int((1-t)*a+t*b) for a,b in zip(bytes.fromhex(top[1:]),bytes.fromhex(bot[1:])))
                d.line((0,y,576,y),fill=c)
            dst.paste(rgb,(0,0),ink);art.paste(dst,(i*576,active*176))
    art.save(folder/'lettering.png')
    # A vignette only at the bottom, not a menu panel. No geometry over the archers.
    y,x=np.mgrid[:540,:960]
    edge=np.clip((y-226)/200,0,1);fade=edge**2*(3-2*edge)
    a=np.zeros((540,960,4),dtype='uint8');a[:,:,:3]=(3,19,25);a[:,:,3]=(fade*(204+41*np.clip((y-420)/115,0,1))).astype('uint8')
    Image.fromarray(a).save(folder/'dusk.png')


if __name__=='__main__': main()
