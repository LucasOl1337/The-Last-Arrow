"""Twenty cel fire bloom, in game time, with a white-hot core and curling soot."""
from pathlib import Path
import math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parents[1] / 'game/art'
N = 288
rng = np.random.default_rng(184)

def noise(n):
    field = Image.fromarray(rng.normal(size=(n,n)).astype('f'))
    return np.asarray(field.resize((N,N),Image.Resampling.BICUBIC))

Y,X = np.mgrid[-1:1:complex(N),-1:1:complex(N)].astype('f')
R = np.hypot(X,Y)
A = np.arctan2(Y,X)
rough = noise(18)*.026 + noise(37)*.015 + noise(98)*.005
puffs = [(i*math.tau/13+rng.uniform(-.13,.13), rng.uniform(.29,.54), rng.uniform(.16,.34), rng.uniform(-.07,.05)) for i in range(13)]
embers = [(i*math.tau/45+rng.uniform(-.1,.1), rng.uniform(.51,.98), rng.uniform(.34,.93),rng.uniform(.7,2.3)) for i in range(45)]

def cel(t):
    # Expansion leads the heat. The leading edge rolls back into dark, split lobes.
    burst = 1-(1-min(1,t*3.3))**3
    growth = .06 + .77*burst + .17*t
    cooling = np.clip((t-.16)*1.7,0,1)
    peak = 1 - np.clip((t-.32)*1.48,0,1)**1.5
    edge = rough + .023*np.sin(A*21+R*9+t*11)
    hot = .39*growth - R - cooling*.8 + edge
    cloud = hot.copy()
    for i,(a,reach,w,lag) in enumerate(puffs):
        angle = a + math.sin(i*3.1)*.23*t
        x = X-math.cos(angle)*reach*growth
        y = Y-math.sin(angle)*reach*growth + .19*t*t
        r = np.hypot(x,y)
        fold = np.arctan2(y,x) + 22*r - t*14
        puff = w*growth*peak - r + edge*.79 + .034*np.sin(fold*3)
        cloud = np.maximum(cloud,puff)
        burn = puff + .03*np.sin(fold*2) - max(0,t-.12+lag)*.82 - (x*math.cos(angle)+y*math.sin(angle))*.29
        hot = np.maximum(hot,burn)
    # Ink contour, violet reflected smoke, ember edge, golden pools and pale centre.
    color = np.zeros((N,N,4),dtype='uint8')
    def paint(mask,col,alpha):
        color[mask] = (*col,round(255*alpha))
    fade = min(1,(1-t)*2.2)
    paint(cloud>-.018,(26,17,37),.81*fade)
    paint(cloud>.009,(69,46,65),.9*fade)
    paint(cloud>.053,(99,63,71),.86*fade)
    paint(cloud>.09,(54,36,50),.91*fade)
    paint(hot>-.032,(175,33,29),.96*fade)
    paint(hot>-.009,(255,71,19),fade)
    paint(hot>.014,(255,146,24),fade)
    paint(hot>.059,(255,218,80),fade)
    paint(hot>.099,(255,250,181),fade)
    paint(hot>.167,(255,255,242),fade)
    image = Image.fromarray(color)
    rays = Image.new('RGBA', image.size); d=ImageDraw.Draw(rays)
    for i,(a,length,life,w) in enumerate(embers):
        if t>life: continue
        f=t/life; u=math.cos(a); v=math.sin(a)
        s=length*(1-(1-f)**4)
        l=min(s,.012+.42*(1-f)**6) if i%3 else min(s,.05+.54*(1-f)**5)
        start=max(s-l,0); b=w*(1.3-f)*.012
        def point(r,k):return ((1+u*r-v*k)*N/2,(1+v*r+u*k+.13*f*f)*N/2)
        for mul,c in [(1.45,'#cd3720'),(.85,'#ffb630'),(.38,'#fffcc2')]:
            d.polygon([point(start,0),point(s-l*.32,b*mul),point(s,0),point(s-l*.32,-b*mul)],c)
    if t<.16:
        d.polygon([((1+math.cos(i*math.pi/12)*r)*N/2,(1+math.sin(i*math.pi/12)*r)*N/2) for i in range(24) for r in [(.96 if i%4==0 else .55 if i%2==0 else .12)*(1-t*5)]],'#fffbd4')
    image.alpha_composite(rays)
    glow=Image.new('RGBA',image.size,(255,82,12))
    glow.putalpha(Image.fromarray((np.clip(1-R*R,0,1)**3*max(0,1-2*t)*173).astype('uint8')).filter(ImageFilter.GaussianBlur(3)))
    glow.alpha_composite(image)
    return glow

if __name__=='__main__':
    atlas=Image.new('RGBA',(N*5,N*4))
    for i in range(20):atlas.paste(cel((i+.35)/20),(i%5*N,i//5*N))
    atlas.save(OUT/'bomb_bloom.png')
