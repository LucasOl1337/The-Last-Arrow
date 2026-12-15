"""Paint the expedition chart; no level geometry is used."""
from math import sin, cos, hypot
from pathlib import Path
from random import Random
from PIL import Image, ImageDraw

rng = Random(1512)
sea = '#112f40'
image = Image.new('RGB', (432, 132), sea)
pen = ImageDraw.Draw(image)
islands = [(61, 78, 54, 45), (124, 53, 54, 38), (205, 72, 30, 49),
           (265, 42, 48, 34), (337, 74, 57, 42), (392, 46, 32, 28)]
for y in range(132):
    for x in range(432):
        u = x + 4*sin(y*.17) + 2*sin(x*.44+y*.33)
        v = y + 3*cos(x*.18) + 2*cos(y*.52-x*.32)
        height = min(hypot((u-a)/w, (v-b)/h) for a,b,w,h in islands)
        height += rng.uniform(-.035,.035) + .07*sin(.32*x+.13*y)
        if height > 1.28:
            if rng.random() < .007:
                pen.line((x,y,x+3,y), '#22546a')
            continue
        palette = ['#548358','#386b50','#2c5549','#bba367','#387e7c','#225366']
        if x > 288:
            palette[:3] = ['#8ca4a1','#6b8590','#425d71']
        elif x > 170:
            palette[:3] = ['#937256','#845644','#5c4547']
        pen.point((x,y),palette[sum(height>k for k in [.53,.73,.9,.97,1.05])])
for i in range(130):
    x,y = rng.randrange(14,415),rng.randrange(18,119)
    if image.getpixel((x,y)) not in [(84,131,88),(56,107,80)]:
        continue
    pen.polygon([(x-3,y),(x+3,y),(x,y-8)],'#183b38')
    pen.line((x-2,y-2,x,y-7),'#a4b957')
for a,b in [(108,52),(207,86),(339,72),(380,42)]:
    for offset in (-11,0,13):
        x,y = a+offset,b+rng.randrange(-3,4)
        h = rng.randrange(12,22)
        pen.polygon([(x-12,y),(x,y-h),(x+13,y)],'#233848')
        pen.polygon([(x-10,y-1),(x,y-h+2),(x+2,y-5)],'#57788b')
        pen.polygon([(x-5,y-h+10),(x,y-h+1),(x+6,y-h+10),(x,y-h+7)],'#c2e3df')
image.save(Path(__file__).resolve().parents[1]/'game/art/ui/px/chart.png')
