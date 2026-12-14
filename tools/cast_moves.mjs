// Extra animation for the original side-view art. Preserve the authored faces,
// layers of clothing and handedness; solve the two hands and bow around them.
import {add, mix, at, angle, turn, ink, path, line, poly, oval, hinge, elevations, raster} from './pixel_rig.mjs';

// Source and destination are sampled relative to their own ankle lines.
function layer(target,src,visible,flip=false,dy=0,dx=0) {
  if (!src.data) throw new Error('Missing source layer');
  for(let row=0;row<src.height;row++) for(let col=0;col<src.width;col++) {
    const k=(row*src.width+col)*4;
    if (!src.data[k+3]) continue;
    const x=(col-src.x)*(flip?-1:1), y=row-src.y;
    if (!visible(x,y,src.data[k],src.data[k+1],src.data[k+2])) continue;
    const dst=((y+target.y+dy)*target.width+target.x+x+dx)*4;
    src.data.copy(target.data,dst,k,k+4);
  }
}

function sleeve(base,elbow,hand,storm,bare) {
  const width=bare || storm?7:11, d=angle(elbow,hand);
  const color=bare?'#d18868':storm?'#384389':'#26426a';
  return line([base,elbow,hand],ink,width+2.4)+line([base,elbow,hand],color,width)+
    line([add(base,[1,-2]),add(elbow,[0,-2]),add(hand,[0,-2])],
      bare?'#f8b882':storm?'#69dcff':'#38648c',2.5)+
    line([mix(elbow,hand,.5),hand],bare?'#2a2937':storm?'#272e5d':'#1b324e',width-.75)+
    line([at(hand,d,-4,width*.41),at(hand,d,-4,-width*.41)],storm?'#65ddff':ink,1.5)+
    oval(hand,3.6,3.3,storm?'#9b6049':'#d78963',ink,1.5);
}

function legacyBow(origin,d,draw,storm,t,loaded) {
  const grip=at(origin,d,storm?29:32);
  const nock=at(grip,d,-10-27*draw);
  const x=-10-draw*6, y=storm?31:36;
  const color=storm?'#60dcff':'#8a4833';
  let result=line([at(grip,d,x,-y),nock,at(grip,d,x,y)],storm?'#77d6ff':'#d4b085',1.15);
  for (const sign of [-1,1]) {
    const curve=storm ? 'M2 -3 L5 -9 L-3 -15 L-4 -21 L'+x+' -31 L'+(x+1)+' -34' :
      'M1 0 Q3 -15 -7 -25 L'+x+' -36 L'+x+' -39';
    const spark=storm ? line([[2,-4],[-3+4*Math.sin(t),-10],[-7,-10],[-10+4*Math.sin(t),-17],[-13,-17]],
      '#64d6ff',1.2) : '';
    result+=turn(grip,d,'<g transform="scale(1 '+sign+')">'+path(curve,'none',storm?'#1555cf':ink,4.1)+
      path(curve,'none',color,2.25)+spark+'</g>');
  }
  if (loaded) {
    const tip=at(nock,d,47);
    result+=line([nock,tip],ink,3)+line([nock,tip],storm?'#b3fbff':'#efba79',1.3)+
      turn(tip,d,path('M2 0 L-5 -3 L-4 0 L-5 3Z',storm?'#bbffff':'#e7e8ed',ink,.95));
  }
  return {result,grip,nock};
}

async function stance(sharp,clips,storm,west,aim,i,count,loaded) {
  const u=i/(count-1), draw=loaded ? Math.min(1,.1+u*1.36) : 0;
  const tension=loaded ? draw : 1-u;
  const d=aim+(loaded ? .19*(1-draw) : -.15*Math.sin(u*Math.PI));
  const origin=[3+8*Math.sin(aim)**2,storm?-51:-55];
  const {result,grip,nock}=legacyBow(origin,d,draw,storm,i,loaded);
  const far=[5,origin[1]+3], near=[-5,origin[1]+3];
  const hand=loaded?nock:mix(add(near,[4,18]),at(origin,aim,-14,-1),Math.min(1,tension*1.85));
  const elbow=mix(hinge(near,hand,16,16,1),at(near,d*.64,-12,5),tension);
  const backArm=sleeve(far,hinge(far,grip,16,16,1),grip,storm,storm||west);
  const forearm=sleeve(near,elbow,hand,storm,west&&!storm);
  const back=await raster(sharp,backArm,true);
  const front=await raster(sharp,forearm+result+oval(grip,3,2.5,storm?'#b57860':'#e49e73',ink),true);
  if (storm) {
    layer(back,clips.aim[0],(x,y)=>y>=-72 && x<= (y<-55?14:y<-36?9:14) && (y<-50||y>-31||x>-10));
  } else if (west) {
    layer(back,clips.aim_left[3],(x,y)=>y>=-36 && x<=12,true);
    layer(back,clips.idle_left[0],(x,y)=>y< -36 && (y<-49||x>-10),true);
  } else {
    layer(back,clips.idle[0],(x,y)=>y<-55);
    layer(back,clips.aim[0],(x,y)=>y>=-55 && x<=(y<-46?8:12) && (y<-32?x>=-11:x>=-28));
  }
  layer(back,front,()=>true);
  return back;
}

function hakama(hip,boot,near) {
  const knee=hinge(hip,boot,15,14,-1);
  const hem=mix(boot,knee,.53), fold=angle(knee,boot);
  return line([hip,knee,hem],'#01020b',14)+line([hip,knee,hem],near?'#171923':'#0b0c13',10)+
    turn(boot,fold-Math.PI/2,path('M-3 -6 L3 -6 L7 0 L-4 0Z','#cd885f','#06060b',1.6))+
    poly([at(hem,fold,3,-10),at(hem,fold,3,9),at(knee,fold,-8,4),at(knee,fold,-8,-6)],'#13151d','#050509',1.3)+
    line([at(knee,fold,-4,1),at(hem,fold,1,3)],'#08090e',3.5)+
    line([at(knee,fold,-4,-4),at(hem,fold,0,-5)],near?'#292933':'#1d1f2a',1.5);
}

async function jump(sharp,clips,west,i,falling) {
  const t=i/5, tuck=falling ? 1-t : t, back=falling ? 1-t*.62 : Math.sin(t*1.65);
  const p=await raster(sharp,hakama([-5,-30],[-10-back*10,-2-13*back],false)+
    hakama([4,-30],[9+tuck*5,-1-17*tuck],true));
  const dy=Math.round(-2*Math.sin(tuck*Math.PI));
  layer(p,clips[west?'idle_left':'idle'][0],(x,y,r,g,b)=>y<=-26 ||
    (x<-9 && y<=-16 && y<-27-x*.46) || (x>=-4 && y<-11 && (b>80 || (y<-20&&x<9))),west,dy,Math.round(3*tuck));
  return p;
}

function reverse(frame) {
  const dst={...frame,data:Buffer.alloc(frame.data.length)};
  layer(dst,frame,()=>true,true);
  return dst;
}

export async function extendLegacy(sharp,id,clips) {
  for (const west of [false,true]) {
    const side=west?'_left':'';
    // The two Mizu orientations have distinct costume details. Keep both.
    if (id==='mizu') for (const key of ['jump','fall']) {
      const seq=clips[key+side]=[];
      for (let i=0;i<6;i++) {
        const f=await jump(sharp,clips,west,i,key==='fall');
        seq.push(west?reverse(f):f);
      }
    }
    for (const [suffix,aim] of elevations) for (const name of ['aim','shoot']) {
      if (!suffix && name==='aim') continue; // retain the original horizontal draw
      const seq=clips[name+suffix+side]=[];
      const count=name==='shoot'?5:clips.aim.length;
      for(let i=0;i<count;i++) {
        const f=await stance(sharp,clips,id==='storm',west,aim,i,count,name==='aim');
        seq.push(west?reverse(f):f);
      }
    }
  }
  return clips;
}
