"""Bell warden. Build from the painted keys in eclipse_src (not exported).
All poses are authored facing right. Pivots, body heights, visor coordinates and
secondary motion are in one space: 1.2 texels per world unit, origin at soles.
"""
from pathlib import Path
import json, math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageEnhance, ImageOps, ImageChops

ROOT=Path(__file__).resolve().parents[1]
SRC=ROOT/'tools/eclipse_src'
OUT=ROOT/'game/dev/cast'
RES=Image.Resampling.LANCZOS
BIC=Image.Resampling.BICUBIC
S=2
OX,OY=150,166
SIZE=(320*S,228*S)

def sheet(name):
    a=np.array(Image.open(SRC/(name+'.png')).convert('RGBA'),dtype=np.float32)
    r,g,b,alpha=a.transpose(2,0,1)
    excess=g-np.maximum(r,b)
    alpha[:]*=np.clip((121-excess)/101,0,1)
    g[:]=np.minimum(g, np.maximum(r,b)+5)
    # A common blue steel grade; keep brass, cape lining and visor distinct.
    y=(r+g+b)/3
    cold=np.clip(1-(r-b)/42,0,1)
    r[:]=r*(1.17-.17*cold)
    g[:]=g*1.12
    b[:]=b*(1.12+.29*cold)
    return Image.fromarray(np.clip(a,0,255).astype('uint8'))

body,gesture,bow=map(sheet,['corpo','gesto','arco'])


def polygon_crop(im,pts):
    m=Image.new('L',im.size);ImageDraw.Draw(m).polygon(pts,255)
    part=im.copy();part.putalpha(ImageChops.multiply(im.getchannel('A'),m))
    return part.crop(m.getbbox())

# Re-articulate the near arm as a single chain, rather than switching which
# gauntlet catches the light as each painted half-stride changes perspective.
glove=polygon_crop(body,[(728,103),(748,94),(763,111),(744,142),(744,162),(728,172),(709,162),(714,143)])
plate=polygon_crop(body,[(130,70),(168,57),(188,75),(197,106),(151,123),(143,100),(114,94)])
cloth=polygon_crop(body,[(39,150),(94,101),(100,130),(94,191),(34,236)])


def joint(canvas,piece,start,end,base_angle,scale):
    x0,y0=start;x1,y1=end
    length=math.hypot(x1-x0,y1-y0);angle=math.degrees(math.atan2(y1-y0,x1-x0))
    piece=piece.resize((round(piece.width*scale),round(length*1.33)),RES)
    piece=piece.rotate(base_angle-angle,resample=BIC,expand=True)
    canvas.alpha_composite(piece,(round((x0+x1-piece.width)/2),round((y0+y1-piece.height)/2)))


def gait(i):
    x,y=(0,315,630,942)[i%4],(0 if i<4 else 315)
    tile=body.crop((x,y,(310,620,936,1254)[i%4],y+304))
    # All 8 painted hips have separate contacts. The second stride changes
    # occlusion between the knee cap and the raised/receding leg.
    hip=[166,476,792,1119,163,475,790,1119][i]-x
    toe=[288,288,291,286,605,604,604,599][i]-y
    eye=[(213,65),(536,94),(836,54),(1167,65),(213,380),(534,407),(830,366),(1166,382)][i]
    shoulder=[(150,95),(469,123),(782,92),(1105,95),(150,410),(469,435),(782,390),(1105,410)][i]
    sx,sy=shoulder[0]-x,shoulder[1]-y
    d=ImageDraw.Draw(tile)
    if i in (0,1,6,7):
        # The far forearm is black steel, only the near one is plated brass.
        region=(sx+57,sy-28,tile.width,sy+86)
        far=tile.crop(region); gray=ImageOps.colorize(far.convert('L'),'#03040a','#8294ac');gray.putalpha(far.getchannel('A'))
        tile.paste(gray,region[:2])
    if i in (4,5,6):
        # Far hand goes behind the torso on the return stride.
        d.polygon([(sx+80,sy-29),(sx+84,sy+8),(sx+54,sy+49),(sx+76,sy+58),(tile.width,sy+60),(tile.width,sy-26)],(0,0,0,0))
    if i in (1,2,3,4,5,6):
        # Repaint the small area of cape under the old elbow.
        patch=cloth.resize((88,129),RES)
        tile.alpha_composite(patch,(sx-86,sy-12))
    if i in (0,1,2,3):
        m=Image.new('L',tile.size);md=ImageDraw.Draw(m)
        md.polygon([(hip-16,toe-78),(hip-4,toe-101),(hip+34,toe-105),(hip+109,toe),(hip+142,toe-128),(tile.width,tile.height),(hip-8,tile.height)],170)
        tile=Image.composite(ImageEnhance.Brightness(tile).enhance(.38),tile,m.filter(ImageFilter.GaussianBlur(4)))
    # Opposing arcs: elbow lags shoulder, fist overtakes on the drive forward.
    ex,ey=[(-35,38),(-27,46),(9,54),(41,42),(54,34),(36,46),(-8,53),(-49,31)][i]
    fx,fy=[(-65,85),(-20,99),(57,84),(93,35),(101,4),(87,19),(24,96),(-88,64)][i]
    e=(sx+ex,sy+ey);f=(sx+fx,sy+fy)
    for color,width in [('#070710',37),('#272939',30),('#575363',22),('#161720',16)]:d.line([(sx,sy),e],color,width)
    d.ellipse((e[0]-16,e[1]-16,e[0]+16,e[1]+16),'#403629','#caa768',3)
    joint(tile,glove,e,f,108,.92)
    tile.alpha_composite(plate,(sx-36,sy-36))
    return tile,hip,toe,(eye[0]-x,eye[1]-y)


def canvas(): return Image.new('RGBA',SIZE)

def pos(x,y):return (round((OX+x)*S),round((OY+y)*S))

# Store an untrimmed local cel until the last step so cloth and the awakened
# mantle can be drawn behind the moving body without jittering the game pivot.
keys={}

def put(name,tile,hip,sole,eye,scale,lift=0):
    art=canvas();w,h=tile.size
    tile=tile.resize((round(w*scale*S),round(h*scale*S)),RES)
    art.alpha_composite(tile,pos(-hip*scale,-sole*scale-lift))
    keys[name]=art,((eye[0]-hip)*scale,(eye[1]-sole)*scale-lift)


def cel(name,src,box,x,y,eye,k,lift=0):
    l,t,r,b=box;put(name,src.crop(box),x-l,y-t,(eye[0]-l,eye[1]-t),k,lift)


def wave(name,original,sway,breath,drift=0):
    # Non-rigid warp dies at the planted soles. Trailing cloth follows later.
    src,(vx,vy)=keys[original];a=np.asarray(src)
    y,x=np.indices(a.shape[:2],dtype=np.float32);u=x/S-OX;v=y/S-OY
    cape=np.clip((-u-19)/46.,0,1);upper=np.clip(-v/93,0,1)
    dx=(sway*cape*np.sin(v/25+.5)+drift*upper)*S
    dy=(breath*upper+sway*cape*np.cos(u/35))*S
    mx=np.clip(np.rint(x-dx).astype(int),0,a.shape[1]-1);my=np.clip(np.rint(y-dy).astype(int),0,a.shape[0]-1)
    keys[name]=Image.fromarray(a[my,mx]),(vx+drift,vy+breath)


for i in range(8):
    tile,hip,sole,eye=gait(i)
    # Each pose advances 27 texels. At full speed the planted boot travels
    # +33 -> +6 -> -21 in local space, cancelling the forward translation.
    if i%4==1:hip+=10
    put('r'+str(i),tile,hip,sole,eye,[.409,.441,.405,.418,.409,.441,.405,.418][i],(0,0,0,5)[i%4])
cel('rest',body,(0,628,295,932),173,922,(188,666),.418)
cel('inhale',body,(308,634,608,932),488,921,(497,661),.423)
wave('air','rest',3,-1,1);wave('exhale','inhale',-4,2,1);wave('air2','rest',-4,0,-1)
cel('duck',body,(627,692,925,926),779,920,(846,759),.393)
cel('brace',body,(0,1002,293,1254),149,1238,(222,1090),.4)
cel('lift',body,(307,952,610,1254),468,1238,(503,1003),.414)
cel('soar',body,(638,938,894,1254),790,1237,(798,985),.412)
cel('peak',body,(944,934,1242,1254),1104,1133,(1110,971),.4,17)
# Rightmost fingertips are 17 world units from the physical centre at contact.
cel('wall',body,(948,629,1245,931),1170,906,(1129,678),.42)
wave('cling','wall',-4,0);wave('slip','wall',-6,1);wave('catch','wall',3,1)
cel('tuck',gesture,(0,626,304,940),148,850,(192,677),.429,12)
cel('open',gesture,(309,621,621,940),475,919,(506,707),.426,4)
cel('drop',gesture,(634,622,926,947),785,938,(804,723),.43)
wave('drop2','drop',6,-2,-1)
cel('land',gesture,(937,624,1254,943),1083,933,(1128,796),.407)
wave('settle','land',-7,3,2)
cel('d0',gesture,(0,353,296,612),138,594,(219,423),.433)
cel('d1',gesture,(301,353,605,612),459,593,(552,426),.454,2)
cel('d2',gesture,(617,352,945,612),779,540,(858,418),.48,9)
cel('d3',gesture,(946,359,1254,612),1097,590,(1173,479),.447)
wave('d4','d2',-8,3,3);wave('d5','d3',6,-4,-3)
for i,(left,right,hip,foot) in enumerate([(0,275,161,1231),(288,564,464,1225),(578,907,756,1223),(909,1254,1080,1223)]):
    cel('die'+str(i),gesture,(left,951,right,1254),hip,foot,(hip,1085),.417)
# Extend the foreshortened blade only beyond the grip. Its tip (138 px)
# and the centre of the leading arc are already at reach on tick zero.
strike=gesture.crop((0,0,222,314));edge=gesture.crop((222,0,319,314))
blade=Image.new('RGBA',(428,314));blade.paste(strike);blade.paste(edge.resize((206,314),RES),(222,0))
# Slope the upper body into the swing: with the original level arm the blade
# was passing over the opponent's shoulder instead of through their silhouette.
blade=blade.transform(blade.size,Image.Transform.MESH,[((0,0,428,314),(0,18,0,314,428,314,428,-86))],BIC)
put('strike',blade,120,289,(146,99),.46)
cel('follow',gesture,(321,0,622,313),428,292,(507,102),.46)
cel('heavy',gesture,(624,0,931,313),761,294,(811,141),.47)
cel('recover',gesture,(936,0,1254,313),1052,294,(1100,106),.446)
wave('drive','strike',4,2,2);wave('recoil','heavy',-4,2,-1);wave('recover2','recover',6,-2,-1)
# The bow remains aimed through release in all five elevations.
for index,(key,x,y,ex,ey) in enumerate([('right',201,407,219,131),('high',622,406,618,124),('up',1046,406,1032,117),
        ('low',201,809,226,535),('down',640,770,647,504),('ready',1053,809,1055,524),('raise',201,1221,217,923),
        ('loose',621,1219,618,927),('lower',1047,1221,1049,927)]):
    col,row=index%3,index//3
    cel(key,bow,(col*416,row*420,min(1247,(col+1)*416),(row+1)*420),x,y,(ex,ey),.361,1 if key=='down' else 0)


def ribbon(draw,points,width,color):
    # Tapered quadratic brush mark.
    t=np.linspace(0.,1.,36)[:,None];p,q,r=np.array(points)
    m=(1-t)**2*p+2*(1-t)*t*q+t**2*r
    v=np.gradient(m,axis=0);n=np.column_stack((-v[:,1],v[:,0]))/np.maximum(.01,np.linalg.norm(v,axis=1)[:,None])
    n*=width*np.sin(t*math.pi)**.72
    draw.polygon([pos(*p) for p in np.vstack((m+n,(m-n)[::-1]))],color)


def arc(art,num):
    # Dry, tapering trails follow the cutting edge. The heel of the stroke
    # drops below the blade but never sinks through the support plane.
    trail=canvas();d=ImageDraw.Draw(trail)
    end=[(134,-68),(134,-61),(88,-8),(73,-3)][num]
    origin=[(45,-126),(71,-127),(131,-69),(129,-43)][num]
    control=[(114,-120),(126,-110),(136,-23),(110,-8)][num]
    for width,color in [(7,'#e948233d'),(3.7,'#ffae4c84'),(1.4,'#fff5b7ee')]:
        ribbon(d,[origin,control,end],width,color)
    for i in range(3):
        x,y=end;u,v=control
        ribbon(d,[(origin[0]+7*i,origin[1]-4-i*3),(u+4,v-6-i*3),(x-7*i,y-5-i)],.7,'#fff3bddf')
    art.alpha_composite(trail)


def awakened(base,eye,phase):
    # The broken brass halo opens into a moving, segmented black sun. Two
    # layers of fluted vanes unfold over and behind the cape as the body turns.
    x,y=eye; cx,cy=x-13,y+2
    rear=canvas();d=ImageDraw.Draw(rear);a=math.tau*phase
    for i in range(6):
        z=i/5;w=math.sin(a+i*.67)
        start=(cx-5,cy+19+z*33)
        mid=(cx-36-7*w,cy-9+z*55-7*w)
        tip=(max(-115,cx-64-17*z-11*w),max(-142,cy-32+z*80+w*10))
        for size,c in [(13,'#56102a'),(10,'#ef4321'),(8,'#210e23'),(5,'#442039')]:ribbon(d,[start,mid,tip],size,c)
        ribbon(d,[start,(mid[0],mid[1]-10),(tip[0],tip[1]-3)],1.5,'#ffac35')
    def disk(r):return [pos(cx-r,cy-r),pos(cx+r,cy+r)]
    d.ellipse(disk(25),'#100d21','#fc5025',4)
    for j in range(10):
        angle=j*math.tau/10+a*.1
        def ray(r,dt=0):return pos(cx+r*math.cos(angle+dt),cy+r*math.sin(angle+dt))
        d.polygon([ray(22,-.21),ray(32+4*math.cos(a+j),.1),ray(24,.18)],'#ff5722')
        d.polygon([ray(22,-.15),ray(29,.11),ray(24,.13)],'#fff295')
        d.arc(disk(21),math.degrees(angle),math.degrees(angle)+26,'#ffe586',4)
    red=ImageOps.colorize(base.convert('L'),'#0c0716','#ffebaf','#813142',midpoint=159)
    red.putalpha(base.getchannel('A'))
    rear.alpha_composite(Image.blend(base,red,.6))
    d=ImageDraw.Draw(rear)
    for i in range(3):
        x0=x-15+i*6
        d.polygon([pos(x0,y-6),pos(x0-8,y-22+abs(i-1)*6),pos(x0+5,y-5)],'#241529','#fc6c32',2)
    ribbon(d,[(x-39,y-7),(x-16,y-1),(x+5,y)],2.1,'#ff4117')
    ribbon(d,[(x-9,y),(x-4,y+1),(x+5,y)],1.36,'#fffdeb')
    return rear


clips={'idle':'rest air inhale exhale air air2','walk':'r0 r1 r2 r3 r4 r5 r6 r7',
       'jump':'brace lift soar peak','fall':'tuck open drop drop2','land':'land settle duck brace rest',
       'crouch':'rest d0 brace duck','wall':'wall cling slip catch',
       'dash':'d0 d1 d2 d4 d5 d3 brace','melee':'strike drive follow heavy recoil recover recover2 rest',
       'death':'die0 die1 die2 die3'}
for suffix,key in zip(['','_high','_up','_low','_down'],['right','high','up','low','down']):
    wave('pull_'+key,key,3,1,-2);wave('release_'+key,key,-6,-2,-4)
    clips['aim'+suffix]='ready raise pull_'+key+' '+key
    clips['shoot'+suffix]=key+' release_'+key+' '+('loose' if not suffix else 'pull_'+key)+' ready lower'
for action in ['idle','walk','jump','fall','land','crouch','wall','dash','melee']:
    clips['ult_'+action]=clips[action]


def render(action,name,index,count):
    base,eye=keys[name];frame=base.copy();phase=index/count
    if action.startswith('ult_'):frame=awakened(base,eye,phase)
    if action.endswith('melee') and index<4:arc(frame,index)
    if action.endswith('dash') and index in (1,2,3,4):
        streak=canvas();d=ImageDraw.Draw(streak)
        for j in range(4):
            y=-62+13*j+2*index
            ribbon(d,[(-120+9*j,y+3),(-78,y-3),(-27+j*5,y)],1.15,'#ffca83bd')
        streak.alpha_composite(frame);frame=streak
    frame=frame.resize((SIZE[0]//S,SIZE[1]//S),RES)
    alpha=frame.getchannel('A').point(lambda n:n if n>22 else 0);frame.putalpha(alpha)
    rim=Image.new('RGBA',frame.size,(9,9,21));rim.putalpha(alpha.filter(ImageFilter.MaxFilter(3)))
    rim.alpha_composite(frame)
    l,t,r,b=rim.getbbox();return rim.crop((l,t,r,b)),OX-l,OY-t


def atlas():
    width=2048;x=y=3;row=0;rects={};parts=[]
    for action,names in clips.items():
        names=names.split();rects[action]=[]
        for j,name in enumerate(names):
            piece,px,py=render(action,name,j,len(names));w,h=piece.size
            if x+w+3>width:x=3;y+=row+6;row=0
            rects[action].append([x,y,w,h,px,py]);parts.append((x,y,piece));x+=w+6;row=max(row,h)
    height=y+row+3;art=Image.new('RGBA',(width,height))
    for x,y,p in parts:art.paste(p,(x,y))
    lunar=ImageOps.colorize(art.convert('L'),'#080e24','#fff3d9','#71b3c8',midpoint=118)
    lunar.putalpha(art.getchannel('A'));lunar=Image.blend(lunar,art,.23)
    for k,a in [('ferro',art),('cinza',lunar)]:
        full=Image.new('RGBA',(width,height*2));full.paste(a)
        mask=Image.new('RGBA',a.size,'white');mask.putalpha(a.getchannel('A'));full.paste(mask,(0,height))
        full.save(OUT/f'knight_{k}.png')
    text='# Generated by tools/eclipse_cast.py. Rect, then sole pivot.\nextends RefCounted\n\nconst CLIPS := {\n'
    for key,frames in rects.items():text+='\t"'+key+'": '+json.dumps(frames)+',\n'
    (OUT/'eclipse_atlas.gd').write_text(text+'}\n')
    ImageOps.fit(Image.open(SRC/'retrato.png'),(640,640),method=RES).save(OUT.parent/'ui/eclipse.png')
    print('Sheet:',art.size,'; contact frame:',rects['melee'][0])


if __name__=='__main__':atlas()
