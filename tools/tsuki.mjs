// Tsuki. An original articulated side-view rig authored at the cast's pixel scale.
// Each clip drives planted feet, hip, torso, head and both hands independently.
// The ribbons use a delayed wave along their length, never a scaled portrait.
import {add, mix, at, angle, turn, ink, path, line, poly, oval, hinge, elevations, raster} from './pixel_rig.mjs';

const {sin,cos,PI} = Math, tau=2*PI;
const plum='#462053', silk='#852b96', light='#d971c8', trim='#df953f', gold='#ffcf53', glint='#fff3b9';
const navy='#23203e', coat='#44387b', edge='#8764c1', skin='#b55c36', tan='#f49859', shadow='#793735';
const silver='#b7b1df', snow='#fff9f0', hair='#7776aa';

// Ribbons taper at their free end. Ponytail and scarf have different phase,
// weight and attachment points, and react differently to vertical velocity.
function ribbon(root,points,colors) {
  const top=[],bottom=[];
  for (const [x,y,w] of points) {
    top.push(add(root,[x,y-w]));
    bottom.unshift(add(root,[x,y+w]));
  }
  return poly([...top,...bottom],colors[0],ink,1.65)+
    poly([...top,...top.map((p,i)=>mix(p,bottom[bottom.length-1-i],.52)).reverse()],colors[1])+
    line(top.slice(1),colors[2],1.25);
}

function train(root,t,wind,lift,pony) {
  const horizontal=pony ? 24+wind*19 : 34+wind*17;
  const drop=pony ? 26-19*wind : 12-14*wind;
  const points=Array.from({length:14},(_,i)=>{
    const u=i/13, wave=sin(t-u*5.9+(pony?.5:2));
    const y=u*(drop+lift-4*wave)-sin(PI*u)*(pony?7:1)+2*sin(2*PI*u);
    const w=(pony ? 5.7 : 3.5)*(1-u**3)*(1+sin(u*PI)*.2);
    return [-u*horizontal,y,w+.2];
  });
  if (pony) {
    const strand=points.map(([x,y,w],i)=>[x*.73,y+sin(i*.63)*2.5+i*.7,w*.49]);
    return ribbon(root,strand,[hair,silver,snow])+ribbon(root,points,[hair,silver,snow])+
      line(points.slice(1,-1).map(([x,y,w])=>add(root,[x,y-w*.32])),snow,1.4);
  }
  const end=points.map(([x,y,w],i)=>[x*.79,y+i*.54+sin(i*.5),w*.73]);
  return ribbon(root,end,[navy,plum,light])+ribbon(root,points,[plum,silk,light]);
}

function head(pos,tilt,t,wind,lift,blink) {
  const knot=at(pos,tilt,-6,-9);
  return train(knot,t,wind,lift,true)+turn(pos,tilt,
    path('M-10 -7 Q-8 -15 2 -12 Q12 -12 12 -4 L10 3 L-5 10 L-10 6 L-9 2 L-12 4Z',silver,ink,1.7)+
    path('M-6 -6 Q0 -10 8 -6 L9 0 L11 3 L9 4 L8 8 L5 10 L0 8 L-5 4Z',skin,ink,1.55)+
    path('M3 -4 L8 -4 L8 1 L10 3 L7 3 L7 6 L4 8 L0 7 L1 3Z',tan)+
    path('M2 0 L9 -1 L8 3 L4 3Z',ink)+
    (blink?'':path('M4 1 L8 0 L7 2 L5 2Z',gold)+oval([6.6,1.2],.95,.85,glint))+
    line([[5,6],[8,5.6]],shadow,1.1)+
    path('M-8 -9 Q-4 -14 4 -11 Q13 -11 13 -2 L9 -5 L13 1 Q7 -1 3 -7 L1 -2 L-2 -5 L-3 4 L-5 0 L-6 7 L-10 4 L-11 -1 Z',silver,hair,1.1)+
    path('M-10 -4 Q-8 -12 2 -11 L9 -8 L3 -9 L7 -4 L1 -8 L-3 -4 L-3 -7 L-7 -1 L-7 -5 L-11 0Z',snow)+
    line([[-8,-10],[-6,-13],[-2,-12]],ink,4)+line([[-8,-10],[-6,-13],[-2,-12]],gold,2)+
    path('M-5 -9 Q-10 -1 -1 -3 Q-5 2 -8 -2 Q-10 -6 -5 -9Z',gold,'#a14b28',.85)+
    line([[-8,-5],[-7,-3]],glint)+
    oval([-3,3],2.1,2,skin)+line([[-3,4],[-3,8]],trim,1.4)+oval([-3,7.8],1,1.4,gold));
}

function leg(hip,boot,near,roll) {
  // The toe rolls over the ground between contacts. The ankle, not the
  // toe, is the IK target. Knees point forward on both the passing poses.
  const ankle=at(boot,roll,-1,-4.5), knee=hinge(hip,ankle,16.5,16,-1);
  const a=angle(knee,ankle), shin=mix(knee,ankle,.22);
  return line([hip,knee,ankle],ink,11)+line([hip,knee],near?coat:navy,8.6)+
    line([add(hip,[1,-2]),add(knee,[2,-1])],near?edge:coat,2.1)+
    line([knee,ankle],near?'#4f3157':'#32223d',8)+
    line([at(shin,a,0,3.6),at(shin,a,0,-3.6)],near?gold:trim,2.6)+
    line([at(shin,a,3,-2.3),at(ankle,a,0,-1.8)],near?'#af595b':'#79404d',2.2)+
    turn(boot,roll,path('M-5 -6 L2 -6 Q3 -3 7 -3 L8 0 L-5 0Z',near?'#553053':'#2e1f3b',ink,1.6)+
      line([[1,-4],[5,-2.7]],near?gold:trim,1.6)+line([[-4,-.8],[7,-.8]],ink,1.4));
}

function tunic(p,lean,swish) {
  return turn(p,lean,
    path('M-6 1 L-9 -15 L-7 -21 L5 -22 L10 -14 L7 -3 L9 3 L15 12 L6 16 L1 9 L-6 17 L-14 13 L-9 3 Z',navy,ink,2)+
    path('M-6 -16 L8 -19 L5 -6 L0 1 L-6 -1Z',coat)+
    path('M-6 -16 Q5 -15 5 -5 L-3 -14 L5 -15 L7 -13',edge)+
    line([[7,-17],[-3,-4],[-6,-4]],trim,1.8)+line([[-8,-4],[7,-5]],ink,5)+
    line([[-8,-4],[7,-5]],trim,2.6)+oval([3,-4.5],2.5,2.6,gold,ink)+oval([3,-4.5],1.1,1.35,silk)+
    path('M-4 0 L1 0 L8 12 L5 14Z',coat)+line([[0,0],[6,12],[10,10]],trim,1.35)+
    turn([-5,-1],swish,path('M-2 -1 L3 -1 L0 14 L-9 18 L-6 10 L-12 14Z',coat,ink,1.35)+
      line([[-8,15],[-2,12],[1,4]],edge,1.8)+line([[-3,13],[-2,9]],gold,1.55)));
}

function arm(shoulder,hand,near,drawAngle) {
  // At full draw the near forearm comes out of the screen. Its projection
  // shortens past the elbow rather than flipping a joint through the face.
  let elbow=hinge(shoulder,hand,13.8,14.4,1);
  if (drawAngle!==undefined) {
    const d=Math.hypot(hand[0]-shoulder[0],hand[1]-shoulder[1]);
    const tuck=at(shoulder,drawAngle,-11,3.5);
    elbow=mix(elbow,tuck,Math.max(0,Math.min(1,(19-d)/11)));
  }
  const dir=angle(elbow,hand);
  const cuff=mix(elbow,hand,.72);
  return line([shoulder,elbow,hand],ink,8.5)+line([shoulder,elbow],near?coat:navy,6.2)+
    line([elbow,hand],near?'#673878':coat,6.2)+line([add(elbow,[0,-1]),add(cuff,[0,-1])],edge,1.55)+
    line([at(cuff,dir,0,-3),at(cuff,dir,0,3)],near?gold:trim,2.2)+oval(hand,3.5,3.3,skin,ink,1.4)+
    line([add(hand,[-1,-1]),add(hand,[1.7,-1.4])],tan,1.5);
}

function mantle(neck,shoulder,t,wind,lift) {
  return turn(shoulder,0,path('M-7 6 Q-10 -6 1 -6 Q7 -4 5 1 L6 6 L2 4 L-6 8Z',coat,ink,1.6)+
    path('M-7 3 Q-1 -2 5 0 L3 -4 L-5 -3Z',edge)+line([[-6,5],[-1,2],[4,2]],trim,1.8)+oval([-4,-1],1.5,1.3,gold))+
    train(neck,t+.6,wind,lift*.78,false)+turn(neck,0,
      path('M-8 -4 L0 -2 L9 -4 L9 2 Q3 7 -6 2 L-10 -1Z',silk,ink,1.4)+
      path('M-7 -3 L3 0 L8 -2 L5 1Z',light)+line([[-4,1],[3,3]],plum,1.8)+oval([6,2],1.7,1.8,gold));
}

// Both tips bend back as the string is drawn. Its centre and the arrow
// nock share the same position as the fingers until the release frame.
function bow(grip,direction,nock,draw,power,loaded) {
  const x=-8-9*draw, y=29-3*draw;
  const tips=[-1,1].map(s=>at(grip,direction,x,s*y));
  const filament=power?'#fff8cd':'#d3c1ff';
  let result=line([tips[0],nock,tips[1]],ink,2.4)+line([tips[0],nock,tips[1]],filament,1.1);
  let arc='';
  for (const s of [-1,1]) {
    const curve='M0 0 Q5 -10 -3 -18 L'+x+' -'+y+' Q'+(x-2)+' -'+(y+3)+' '+(x+1)+' -'+(y+4);
    arc+='<g transform="scale(1 '+s+')">'+path(curve,'none',ink,5.6)+path(curve,'none',power?glint:gold,3.3)+
      path('M1 -5 L6 -14 L1 -11 L-2 -19 L-3 -11Z',silk,trim,1.2)+line([[3,-11],[1,-9]],glint,1.4)+
      oval([x,-y],1.6,1.7,glint)+'</g>';
  }
  result+=turn(grip,direction,arc+line([[0,-4],[0,4]],plum,3));
  if (loaded) {
    const tip=at(nock,direction,45);
    result+=line([nock,tip],ink,3.25)+line([nock,tip],power?glint:gold,1.5)+
      turn(tip,direction,path('M2 0 L-6 -3 L-4 0 L-6 3Z',power?snow:gold,ink,1))+
      turn(nock,direction,path('M0 0 L-3 -4 L4 -3 L8 0 L4 3 L-3 4Z',power?glint:silver,ink,.95));
  }
  return result;
}

function pose(name,i,n,aim) {
  const u=i/(n-1), t=tau*i/n;
  let hip=[0,-33-sin(t)*.9], lean=.095, wind=.08, lift=0, phase=t, feet=[[-10,0],[11,0]], roll=[0,0];
  let look=0, gripAngle=.78+sin(t)*.036, reach=21, weapon=-.47, draw=0, loaded=false, power=false;
  let free=[-6,20], recoil=0, kick=0, swish=.18, sweep='';
  const bowPose=['aim','shoot','ult'].includes(name);
  if (name==='running') {
    // Six keys per half-stride: contact, down, passing, launch, float, reach.
    const steps=[[18,0,0],[9,0,0],[0,0,0],[-9,0,0],[-18,0,0],[-24,-4,.36],
      [-26,-12,.74],[-21,-20,1.12],[-12,-21,.95],[-1,-18,.62],[10,-13,.27],[17,-6,.05]];
    for (const j of [0,1]) {
      const [x,y,a]=steps[(i+6*j)%n];
      feet[j]=[x,y]; roll[j]=a;
    }
    hip=[-2,-30+2.4*sin(2*t+.1)]; lean=.53+.04*sin(2*t);
    wind=.86; lift=-4; phase=t*2; swish=.57+.16*cos(2*t);
    gripAngle=1.26-.61*cos(t); reach=15+3*cos(t); weapon=-1.06+.13*cos(t);
    free=[-3-16*cos(t),14-5*cos(t)];
  } else if (name==='jump'||name==='fall') {
    const a=name==='jump'?u:1-u;
    const float=name==='jump'?sin(u*PI*.82):cos(u*PI*.48);
    hip=[-2,-32-3*a]; lean=.22+.14*float;
    feet=[[-16-5*float,-6-10*float],[7+5*float,-4-22*float]];
    roll=[.75,.31*float]; wind=.42; lift=name==='jump'?15-14*u:-9-20*u;
    gripAngle=.82-.72*float; weapon=-.46+.25*float; free=[-19,7+9*a]; look=-.18+.39*(1-a);
    swish=1-a*.76; phase=t*.58;
  } else if (name==='crouch') {
    hip=[-5,-21]; lean=.91; feet=[[-16,0],[11,0]]; wind=.29; lift=-4;
    reach=18; gripAngle=.38; weapon=-1.44; free=[-7,20]; phase=t*.35; look=-.1;
  } else if (name==='dash') {
    const push=[.33,.82,1,1,.93,.71,.37][i];
    hip=[-4,-26-2*push]; lean=.66+.67*push; wind=1.28; lift=-10*push;
    feet=[[-18-14*push,-13*push],[10-8*push,-9*push]]; roll=[push,.75*push];
    free=[-23,9]; gripAngle=.38; weapon=-1.32; swish=.32; phase=t*.62;
  } else if (name==='melee') {
    const arc=[-1.1,-1.42,-1.52,-.94,-.22,.55,1.12,1.21,.96,.78][i];
    const lunge=sin(u*PI)**2;
    hip=[-3+10*lunge,-29+3*lunge]; lean=.02+.61*lunge;
    feet=[[-17,0],[18,0]]; wind=.78; lift=-10*lunge;
    gripAngle=arc; weapon=arc-.39-1.57*Math.max(0,sin(arc)); reach=21+5*lunge; free=[-12-9*lunge,9]; phase=t*.83;
    if (i>=3 && i<=7) {
      for (const [r,w,c] of [[52,4,plum],[53,2.6,gold],[48,1.6,light]]) {
        sweep+=line(Array.from({length:15},(_,j)=>at([12,-44],arc-.97+j/14,r)),c,w);
      }
    }
  } else if (bowPose) {
    // On tick 34 the thread lights up and the drawing arm follows through.
    const release=name==='shoot'||(name==='ult'&&i>=8);
    const progress=name==='ult'?(release?(i-8)/5:i/7):u;
    const liftBow=release ? 1-progress**3 : 1-(1-progress)**2;
    power=name==='ult';
    kick=release ? sin(progress*PI)*.17 : 0;
    const tense=release?1-progress:progress;
    hip=[-2*tense,-32+2*tense]; lean=.11-.20*tense-.16*Math.sin(-aim)*liftBow;
    feet=[[-14,0],[14,0]]; wind=power ? .35+.72*tense : .24+.12*tense;
    lift=power ? -18*tense : -4; phase=t*.71; look=aim*.42*liftBow;
    weapon=aim*liftBow-.53*(1-liftBow)-kick; gripAngle=aim*liftBow+.56*(1-liftBow)-kick;
    reach=22+5*liftBow; draw=release?0:progress; loaded=!release;
    recoil=release ? 1-progress : 0; swish=.22+.27*tense;
    if (power && release && i<11) {
      sweep=turn([0,-46],aim,path('M29 -24 Q61 0 29 24 Q49 0 29 -24Z',glint,trim,1.35)+
        path('M21 -32 Q62 0 21 32 Q55 0 21 -32Z',light));
    }
  } else if (name==='death') {
    const fall=[0,.05,.12,.23,.39,.60,.81,1,.94,.9,.97,1][i];
    hip=[-9*fall,-32+23*fall]; lean=-.24-1.36*fall;
    feet=[[-11+15*fall,-1-3*sin(u*PI)],[12+10*fall,-6*sin(u*PI)]];
    roll=[-.31*fall,-.48*fall]; wind=.19; lift=-21*fall;
    gripAngle=1.15-1.37*fall; reach=22; weapon=-.48-1.02*fall; free=[17,-3]; look=-.23-1.25*fall;
    phase=t*.5;
  }
  const neck=at(hip,lean,0,-21), skull=at(neck,name==='death'?lean:lean*.53,1,-10);
  const back=at(neck,lean,4,3), front=at(neck,lean,-5,3);
  const grip=at(back,gripAngle,reach);
  if (bowPose) grip[0]+=8*Math.sin(aim)**2;
  const nock=at(grip,weapon,-8-26*draw);
  let hand=add(front,free);
  if (bowPose) {
    hand=loaded ? nock : mix(add(front,[-4,20]),at(back,aim,-13,-2),Math.min(1,recoil*1.7));
  }
  const quiver=turn(add(neck,[-6,5]),lean-.58,
    path('M-4 16 L-5 -6 L3 -6 L4 16Z','#653554',ink,1.7)+line([[-4,-4],[3,-4]],gold,1.8)+
    [-3,0,3].map((x,j)=>line([[x,-7],[x,-13-j%2*3]],trim,1.8)+line([[x,-12],[x,-16-j%2*3]],silver,2.5)).join(''));
  return quiver+leg(add(hip,[-4,0]),feet[0],false,roll[0])+leg(add(hip,[4,0]),feet[1],true,roll[1])+
    arm(back,grip,false)+tunic(hip,lean,swish)+
    head(skull,look,phase,wind,lift,(name==='idle'&&i===8)||name==='death')+
    arm(front,hand,true,bowPose?aim:undefined)+mantle(neck,front,phase,wind,lift)+
    bow(grip,weapon,nock,draw,power,loaded)+oval(grip,3.1,2.9,tan,ink,1.15)+
    (loaded ? oval(hand,2.9,2.7,tan,ink,1.1):'')+sweep;
}

export async function tsukiClips(sharp) {
  const clips={};
  async function clip(name,count,suffix='',a=0) {
    const seq=clips[name+suffix]=[];
    for (let i=0;i<count;i++)
      seq.push(await raster(sharp,pose(name,i,count,a),!['jump','fall','dash'].includes(name)));
  }
  for (const [name,count] of Object.entries({idle:12,running:12,jump:7,fall:6,crouch:4,dash:7,melee:10,death:12}))
    await clip(name,count);
  for (const [suffix,a] of elevations) {
    await clip('aim',7,suffix,a);
    await clip('shoot',6,suffix,a);
    await clip('ult',14,suffix,a);
  }
  return clips;
}
