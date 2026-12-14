// CPU orthographic bake for the two web rigs. No WebGL context, server or browser.
// Animation and geometry are sampled from the original Meshopt GLBs, not from screenshots.
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

const SIDE = 160, SS = 3, N = SIDE * SS;
const clamp = (x, max) => Math.min(max, Math.max(0, x));
const pixel = value => Math.round(Math.pow(clamp(value,255)/255, 0.88)*31)*255/31;

/** Triangle rasterization in camera space, with interpolated vertex lighting and a depth buffer. */
function raster(THREE, mesh, tint) {
  const {attributes, index} = mesh.geometry, {data, width, height} = mesh.material.map.image;
  const v = new THREE.Vector3(), n = new THREE.Vector4();
  const p = new Float32Array(attributes.position.count * 7);
  let floor = Infinity;
  for (let i = 0; i < attributes.position.count; i++) {
    mesh.getVertexPosition(i, v).applyMatrix4(mesh.matrixWorld);
    floor = Math.min(floor, v.y);
    n.set(attributes.normal.getX(i), attributes.normal.getY(i), attributes.normal.getZ(i), 0);
    mesh.applyBoneTransform(i, n).applyMatrix4(mesh.matrixWorld).normalize();
    const l = Math.max(0, n.x * 0.43 + n.y * 0.78 + n.z * 0.45);
    const j = i * 7;
    p[j] = N / 2 + v.x * SS * 105;
    p[j + 1] = -v.y * SS * 80;
    p[j + 2] = v.z;
    p[j + 3] = attributes.uv.getX(i) * (width - 1);
    p[j + 4] = attributes.uv.getY(i) * (height - 1);
    p[j + 5] = 0.95 + l * 0.57;
    p[j + 6] = Math.pow(1 - Math.abs(n.z), 2) * 0.76;
  }
  // Root X/Z are already pinned. Align the lowest skinned vertex with the sole on the tile.
  for (let j = 1; j < p.length; j += 7) p[j] += (126 + floor * 80) * SS;
  const zBuffer = new Float32Array(N * N).fill(-Infinity);
  const rgba = Buffer.alloc(N * N * 4);
  for (let i = 0; i < index.count; i += 3) {
    const a = index.getX(i)*7, b = index.getX(i+1)*7, c = index.getX(i+2)*7;
    const ax = p[a], ay = p[a+1], bx = p[b], by = p[b+1], cx = p[c], cy = p[c+1];
    const area = (bx-ax)*(cy-ay) - (by-ay)*(cx-ax);
    if (Math.abs(area) < 1e-6) continue;
    const right = Math.min(N-1, Math.floor(Math.max(ax,bx,cx)));
    const bottom = Math.min(N-1, Math.floor(Math.max(ay,by,cy)));
    for (let y = Math.max(0, Math.ceil(Math.min(ay,by,cy))); y <= bottom; y++) {
      for (let x = Math.max(0, Math.ceil(Math.min(ax,bx,cx))); x <= right; x++) {
        const u = ((x-ax)*(cy-ay) - (y-ay)*(cx-ax)) / area;
        const v = ((bx-ax)*(y-ay) - (by-ay)*(x-ax)) / area;
        const w = 1-u-v;
        if (u < 0 || v < 0 || w < 0) continue;
        const k = y*N+x, depth = w*p[a+2] + u*p[b+2] + v*p[c+2];
        if (depth < zBuffer[k]) continue;
        zBuffer[k] = depth;
        const tx = clamp(Math.round(w*p[a+3]+u*p[b+3]+v*p[c+3]), width-1);
        const ty = clamp(Math.round(w*p[a+4]+u*p[b+4]+v*p[c+4]), height-1);
        const light = w*p[a+5]+u*p[b+5]+v*p[c+5], rim = w*p[a+6]+u*p[b+6]+v*p[c+6];
        for (let m = 0; m < 3; m++)
          rgba[k*4+m] = clamp(data[(ty*width+tx)*3+m] * light + tint[m] * rim, 255);
        rgba[k*4+3] = 255;
      }
    }
  }
  // Resolve subpixels into the same pixel grid as the Unity artists' frames.
  const out = Buffer.alloc(SIDE * SIDE * 4);
  for (let y = 0; y < SIDE; y++) for (let x = 0; x < SIDE; x++) {
    let r=0, g=0, b=0, hits=0;
    for (let j=0; j<SS; j++) for (let i=0; i<SS; i++) {
      const k=((y*SS+j)*N+x*SS+i)*4;
      if (rgba[k+3]) { hits++; r+=rgba[k]; g+=rgba[k+1]; b+=rgba[k+2]; }
    }
    if (hits < 3) continue;
    const k=(y*SIDE+x)*4;
    const mean=(r+g+b)/3;
    out[k] = pixel((1.08*r - 0.08*mean) / hits);
    out[k+1] = pixel((1.08*g - 0.08*mean) / hits);
    out[k+2] = pixel((1.08*b - 0.08*mean) / hits);
    out[k+3] = 255;
  }
  // A one-pixel ink edge around the skinned silhouette, before the slot rim.
  const ink = Buffer.from(out);
  for (let k=SIDE*4; k<out.length-SIDE*4; k+=4) {
    if (out[k+3]) continue;
    if (out[k-1] || out[k+7] || out[k+3-SIDE*4] || out[k+3+SIDE*4])
      ink.set([13,16,26,255],k);
  }
  return {width:SIDE, height:SIDE, data:ink, x:80, y:127};
}

export async function rig(web, sharp, id) {
  const lib = file => import(pathToFileURL(join(web, 'node_modules/three', file)).href);
  const THREE = await lib('build/three.module.js');
  const {GLTFLoader} = await lib('examples/jsm/loaders/GLTFLoader.js');
  const {MeshoptDecoder} = await lib('examples/jsm/libs/meshopt_decoder.module.js');
  globalThis.self = globalThis;
  globalThis.createImageBitmap = async blob => {
    const {data, info} = await sharp(Buffer.from(await blob.arrayBuffer())).removeAlpha().raw().toBuffer({resolveWithObject:true});
    return {data, width:info.width, height:info.height};
  };
  const loader = new GLTFLoader().setMeshoptDecoder(MeshoptDecoder);
  const [model, anims, extra] = await Promise.all(['', '_anims', '_extra'].map(async suffix => {
    const buf = await readFile(join(web,'public/assets/models',id+suffix+'.glb'));
    return loader.parseAsync(buf.buffer.slice(buf.byteOffset, buf.byteOffset+buf.byteLength), '');
  }));
  const root = model.scene;
  let mesh;
  root.traverse(child => {if (child.isSkinnedMesh) mesh=child;});
  // Restore curvature on the two hair/hood caps which lie in flat planes in the GLBs.
  // This only affects the rest mesh used by this bake. UVs and weights stay attached.
  const kaze = id === 'kaze';
  const p = mesh.geometry.attributes.position;
  const normal = mesh.geometry.attributes.normal;
  for (let i=0; i<p.count; i++) {
    const x=p.getX(i), y=p.getY(i), z=p.getZ(i);
    const plane=kaze?0.977:0.9584;
    if (y < plane - .006) continue;
    const u=(x+(kaze ? .016 : .001))/(kaze ? .082 : .07);
    const v=(z-(kaze ? .004 : -.012))/(kaze ? .087 : .071);
    const dome=1-u*u-v*v;
    if (dome<=0) continue;
    const s=clamp((y-plane+.006)/.005,1);
    const dy=Math.sqrt(dome);
    p.setY(i, y+s*dy*(kaze ? .077 : .058));
    normal.setXYZ(i,u,dy,v);
  }
  const hips = root.getObjectByName('mixamorigHips');
  const mixer = new THREE.AnimationMixer(root);
  const clips = {};
  for (const clip of [...anims.animations,...extra.animations]) {
    const track = clip.tracks.find(t=>t.name==='mixamorigHips.position');
    if (track) for (let i=0; i<track.values.length; i+=3) {
      track.values[i]=hips.position.x; track.values[i+2]=hips.position.z;
    }
    clips[clip.name]=mixer.clipAction(clip);
  }
  const tint = kaze ? [130,248,192] : [255,144,96];
  const head = root.getObjectByName('mixamorigHead');
  const baseScale = head.scale.clone();
  return (name,time,yaw=-0.35,swing) => {
    mixer.stopAllAction();
    const clip=clips[name];
    clip.reset().setLoop(THREE.LoopOnce, 1); clip.clampWhenFinished=true;
    clip.play();
    mixer.update(time);
    root.rotation.y=yaw;
    // Slightly larger portrait silhouette at the pixel size of Mizu and Storm.
    head.scale.copy(baseScale).multiplyScalar(1.24);
    root.updateMatrixWorld(true);
    if (swing !== undefined) {
      const q = new THREE.Quaternion(), offset = new THREE.Quaternion();
      const axis = new THREE.Vector3(0,0,1);
      for (const [bone,angle] of [['Spine1',swing*0.25],['LeftArm',swing*0.75],['RightArm',swing*.15]]) {
        const joint=root.getObjectByName('mixamorig'+bone);
        const parent=joint.parent.getWorldQuaternion(q);
        offset.setFromAxisAngle(axis,angle);
        joint.quaternion.premultiply(parent.clone().invert().multiply(offset).multiply(parent));
        joint.updateMatrixWorld(true);
      }
    }
    return raster(THREE, mesh, tint);
  };
}
