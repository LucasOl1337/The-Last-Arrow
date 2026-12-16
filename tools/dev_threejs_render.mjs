#!/usr/bin/env node
/**
 * Headless Three.js WebGL 3D->2D renderer for The Last Arrow Modo Dev shootout:
 *  1) Hybrid Three.js + AI 3D diorama of Fortaleza de Gelo (ice_hall):
 *     - tools/dev_src/threejs_ice_bg.png     (1944x1104 RGB)
 *     - tools/dev_src/threejs_ice_blocks.png (1920x1080 RGBA transparent)
 *  2) Articulated 3D Cavaleiro Negro orthographic sprite sheet:
 *     - tools/dev_src/threejs_knight_sheet.png + threejs_knight_meta.json
 *
 * Run via GPU queue: agent-bench fila tla-threejs rodar -- node tools/dev_threejs_render.mjs
 */
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const THREE_JS = path.join(ROOT, '.local/three-tools/node_modules/three/build/three.module.js');
const DEV_SRC = path.join(ROOT, 'tools/dev_src');
fs.mkdirSync(DEV_SRC, { recursive: true });

const ICE_HALL = [
  '##...######################...##',
  '##.......##############.......##',
  '............########............',
  '...............##...............',
  '...............##...............',
  '...............##...............',
  '####...........##...........####',
  '##.............##.............##',
  '##.........==========.........##',
  '##.........#...##...#.........##',
  '##............................##',
  '####........................####',
  '##.....##..............##.....##',
  '##.....##..............##.....##',
  '##.....##.....####.....##.....##',
  '##.....##....######....##.....##',
  '##...######################...##',
  '##...######################...##',
];

const HTML = /* html */ `<!doctype html>
<html>
<head><meta charset="utf-8"><style>body{margin:0;background:#000;overflow:hidden}</style></head>
<body>
<script type="module">
import * as THREE from '/three.module.js';

const ICE_HALL = ${JSON.stringify(ICE_HALL)};
const COLS = 32, ROWS = 18;

async function postFile(name, blob) {
  const r = await fetch('/save?name=' + encodeURIComponent(name), { method: 'POST', body: blob });
  if (!r.ok) throw new Error('save failed ' + name);
}
async function postJson(name, obj) {
  await postFile(name, new Blob([JSON.stringify(obj, null, 2)], { type: 'application/json' }));
}
function canvasToBlob(canvas) {
  return new Promise((res, rej) => canvas.toBlob(b => b ? res(b) : rej(new Error('toBlob null')), 'image/png'));
}
function loadTex(url) {
  return new Promise((res) => {
    const loader = new THREE.TextureLoader();
    loader.load(url, (t) => {
      t.colorSpace = THREE.SRGBColorSpace;
      t.wrapS = THREE.RepeatWrapping;
      t.wrapT = THREE.RepeatWrapping;
      res(t);
    }, undefined, () => res(null));
  });
}

// =========================================================================
// PART 1: HYBRID THREE.JS + AI 3D DIORAMA FOR FORTALEZA DE GELO (ice_hall)
// =========================================================================
async function renderIceHall() {
  const bgTex = await loadTex('/src/sunburst_ice_bg.png');
  const tileTex = await loadTex('/src/nb_ice_tiles.jpg');

  // --- 1A: 3D Architectural Cathedral Backdrop (1944x1104) ---
  {
    const W = 1944, H = 1104;
    const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: false, preserveDrawingBuffer: true });
    renderer.setSize(W, H, false);
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.08;
    renderer.shadowMap.enabled = true;

    const scene = new THREE.Scene();
    scene.background = new THREE.Color(0x07111e);
    scene.fog = new THREE.FogExp2(0x0b1c30, 0.022);

    const aspect = W / H;
    const viewH = 18.4;
    const viewW = viewH * aspect;
    const cam = new THREE.OrthographicCamera(-viewW/2, viewW/2, viewH/2, -viewH/2, 0.1, 120);
    cam.position.set(0, 0, 28);
    cam.lookAt(0, 0, 0);

    // Subtle AI cathedral backdrop plane deep in Z
    if (bgTex) {
      const bgMat = new THREE.MeshBasicMaterial({ map: bgTex, color: new THREE.Color(0x7aa4c8) });
      const bgPlane = new THREE.Mesh(new THREE.PlaneGeometry(viewW * 1.03, viewH * 1.03), bgMat);
      bgPlane.position.set(0, 0, -24);
      scene.add(bgPlane);
    }

    // 3D Lighting: moonlight shafts + icy aurora glow + warm distant torch contrast
    scene.add(new THREE.AmbientLight(0x28496c, 0.85));
    const moon = new THREE.DirectionalLight(0xaee6ff, 2.2);
    moon.position.set(-8, 14, 18);
    scene.add(moon);
    const aurora = new THREE.PointLight(0x4ef0e0, 22, 42, 1.5);
    aurora.position.set(0, 5.5, -6);
    scene.add(aurora);
    const brazierL = new THREE.PointLight(0x4da8ff, 12, 22, 1.6);
    brazierL.position.set(-10.5, -2.5, -5);
    scene.add(brazierL);
    const brazierR = new THREE.PointLight(0x4da8ff, 12, 22, 1.6);
    brazierR.position.set(10.5, -2.5, -5);
    scene.add(brazierR);

    // 3D Gothic recessed pillars, vaulted arches & frosted ribs
    const pillarMat = new THREE.MeshStandardMaterial({ color: 0x1c2c3f, roughness: 0.65, metalness: 0.22 });
    const frostMat = new THREE.MeshStandardMaterial({ color: 0x7bc8e8, roughness: 0.28, metalness: 0.1, emissive: 0x103854, emissiveIntensity: 0.35 });
    const xs = [-13.5, -8.5, -3.5, 3.5, 8.5, 13.5];
    for (const x of xs) {
      const col = new THREE.Mesh(new THREE.CylinderGeometry(0.45, 0.58, 19, 8), pillarMat);
      col.position.set(x, 0, -10);
      scene.add(col);
      // Capital & base plinth
      const cap = new THREE.Mesh(new THREE.BoxGeometry(1.4, 0.7, 1.4), pillarMat);
      cap.position.set(x, 7.6, -10);
      scene.add(cap);
      const base = new THREE.Mesh(new THREE.BoxGeometry(1.5, 1.1, 1.5), pillarMat);
      base.position.set(x, -8.2, -10);
      scene.add(base);
      // Frosted icicle trim on capital
      for (let k = -2; k <= 2; k++) {
        const ic = new THREE.Mesh(new THREE.ConeGeometry(0.11, 0.75 + Math.abs(k)*0.12, 5), frostMat);
        ic.rotation.x = Math.PI;
        ic.position.set(x + k*0.26, 6.95, -9.3);
        scene.add(ic);
      }
    }
    // Pointed arches connecting columns
    for (let i = 0; i < xs.length - 1; i++) {
      const mx = (xs[i] + xs[i+1]) * 0.5;
      const span = (xs[i+1] - xs[i]) * 0.5;
      const arch = new THREE.Mesh(new THREE.TorusGeometry(span, 0.28, 8, 20, Math.PI), pillarMat);
      arch.position.set(mx, 6.2, -10.2);
      scene.add(arch);
    }
    // Volumetric diagonal moonlight shafts
    const shaftMat = new THREE.MeshBasicMaterial({
      color: 0x90e0ff, transparent: true, opacity: 0.085,
      blending: THREE.AdditiveBlending, depthWrite: false
    });
    for (const sx of [-6.0, 0.0, 6.0]) {
      const shaft = new THREE.Mesh(new THREE.PlaneGeometry(3.4, 24), shaftMat);
      shaft.position.set(sx, 0.5, -13);
      shaft.rotation.z = -0.22;
      scene.add(shaft);
    }
    // Atmospheric frozen floor haze
    const hazeMat = new THREE.MeshBasicMaterial({ color: 0x1b4266, transparent: true, opacity: 0.22, depthWrite: false });
    const haze = new THREE.Mesh(new THREE.PlaneGeometry(viewW, 5.5), hazeMat);
    haze.position.set(0, -6.4, -7);
    scene.add(haze);

    renderer.render(scene, cam);
    await postFile('threejs_ice_bg.png', await canvasToBlob(renderer.domElement));
    renderer.dispose();
  }

  // --- 1B: 3D Beveled Stone + Smooth Glacier Ice Platforms (1920x1080 RGBA) ---
  {
    const W = 1920, H = 1080;
    const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true, preserveDrawingBuffer: true });
    renderer.setSize(W, H, false);
    renderer.setClearColor(0x000000, 0);
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.15;

    const scene = new THREE.Scene();
    const cam = new THREE.OrthographicCamera(0, COLS, ROWS, 0, 0.1, 60);
    cam.position.set(0, 0, 20);
    cam.lookAt(0, 0, 0);

    // Rich cold key + top-left moon rim + bottom bounce light
    scene.add(new THREE.AmbientLight(0x4b7095, 1.05));
    const key = new THREE.DirectionalLight(0xdaf3ff, 2.3);
    key.position.set(-12, 24, 18);
    scene.add(key);
    const rim = new THREE.DirectionalLight(0x45e8ff, 1.25);
    rim.position.set(16, -10, 12);
    scene.add(rim);

    // Create dedicated sub-textures from nb_ice_tiles if loaded
    const stoneMat = new THREE.MeshStandardMaterial({
      color: 0x4c617a, roughness: 0.72, metalness: 0.18,
      map: tileTex || null,
    });
    const stoneDarkMat = new THREE.MeshStandardMaterial({
      color: 0x2a3b50, roughness: 0.82, metalness: 0.16,
    });
    const snowMat = new THREE.MeshStandardMaterial({
      color: 0xebf7ff, roughness: 0.35, metalness: 0.04, emissive: 0x204560, emissiveIntensity: 0.18,
    });
    const iceMat = new THREE.MeshPhysicalMaterial({
      color: 0x55dcff, roughness: 0.12, metalness: 0.05,
      emissive: 0x0d5878, emissiveIntensity: 0.42,
      clearcoat: 1.0, clearcoatRoughness: 0.08,
    });
    const iceEdgeMat = new THREE.MeshStandardMaterial({
      color: 0xcff8ff, roughness: 0.15, metalness: 0.1, emissive: 0x44b8d8, emissiveIntensity: 0.35,
    });

    const isEmpty = (x, y) => {
      if (y < 0 || y >= ROWS) return false;
      const wx = ((x % COLS) + COLS) % COLS;
      return ICE_HALL[y][wx] === '.';
    };

    // Beveled stone cube shape
    const makeBevelBox = (w, h, d, r) => {
      const s = new THREE.Shape();
      const hw = w/2, hh = h/2;
      s.moveTo(-hw + r, -hh);
      s.lineTo(hw - r, -hh);
      s.quadraticCurveTo(hw, -hh, hw, -hh + r);
      s.lineTo(hw, hh - r);
      s.quadraticCurveTo(hw, hh, hw - r, hh);
      s.lineTo(-hw + r, hh);
      s.quadraticCurveTo(-hw, hh, -hw, hh - r);
      s.lineTo(-hw, -hh + r);
      s.quadraticCurveTo(-hw, -hh, -hw + r, -hh);
      return new THREE.ExtrudeGeometry(s, { depth: d, bevelEnabled: true, bevelThickness: 0.08, bevelSize: 0.06, bevelSegments: 2 });
    };

    const stoneGeo = makeBevelBox(0.96, 0.96, 1.35, 0.07);
    const iceGeo = makeBevelBox(0.98, 0.94, 1.45, 0.09);

    for (let y = 0; y < ROWS; y++) {
      for (let x = 0; x < COLS; x++) {
        const ch = ICE_HALL[y][x];
        if (ch === '.') continue;
        // Convert grid (y=0 top) -> Three.js Y (ROWS top, 0 bottom)
        const cx = x + 0.5;
        const cy = ROWS - y - 0.5;
        const openTop = isEmpty(x, y - 1);
        const openBot = isEmpty(x, y + 1);
        const openL = isEmpty(x - 1, y);
        const openR = isEmpty(x + 1, y);
        const seed = Math.sin(x * 12.9898 + y * 78.233) * 43758.5453;
        const rnd = seed - Math.floor(seed);

        if (ch === '=') {
          // Smooth translucent glacier ice slab
          const m = new THREE.Mesh(iceGeo, iceMat);
          m.position.set(cx, cy, -0.7);
          scene.add(m);
          // Bright top specular rim
          if (openTop) {
            const top = new THREE.Mesh(new THREE.BoxGeometry(1.0, 0.16, 1.55), iceEdgeMat);
            top.position.set(cx, cy + 0.44, 0.05);
            scene.add(top);
          }
          // Crystalline icicles underneath
          if (openBot) {
            for (let k = 0; k < 2; k++) {
              const ic = new THREE.Mesh(new THREE.ConeGeometry(0.14, 0.42 + ((x+k)%3)*0.14, 5), iceEdgeMat);
              ic.rotation.x = Math.PI;
              ic.position.set(cx - 0.24 + k * 0.48, cy - 0.65, 0.2);
              scene.add(ic);
            }
          }
        } else {
          // Carved gothic dark stone block with recessed mortar & subtle block variation
          const base = new THREE.Mesh(new THREE.BoxGeometry(1.01, 1.01, 1.2), stoneDarkMat);
          base.position.set(cx, cy, -0.8);
          scene.add(base);

          const m = new THREE.Mesh(stoneGeo, stoneMat);
          m.position.set(cx, cy, -0.68 + (rnd - 0.5) * 0.1);
          scene.add(m);

          // Decorative carved stone brick seam
          const seam = new THREE.Mesh(new THREE.BoxGeometry(0.84, 0.05, 0.2), stoneDarkMat);
          seam.position.set(cx, cy + (y % 2 === 0 ? 0.05 : -0.12), 0.72);
          scene.add(seam);

          // Thick sculpted snow cap on top-open surfaces
          if (openTop) {
            const cap = new THREE.Mesh(makeBevelBox(1.02, 0.24, 1.48, 0.08), snowMat);
            cap.position.set(cx, cy + 0.44, -0.62);
            scene.add(cap);
            // Snow lip overhang
            const lip = new THREE.Mesh(new THREE.SphereGeometry(0.18, 8, 6), snowMat);
            lip.scale.set(1.5, 0.7, 0.8);
            lip.position.set(cx + (rnd - 0.5) * 0.35, cy + 0.34, 0.78);
            scene.add(lip);
          }
          // Hanging translucent icicles under open bottom surfaces
          if (openBot && (x + y) % 2 === 0) {
            const hIc = 0.38 + rnd * 0.38;
            const ic = new THREE.Mesh(new THREE.ConeGeometry(0.11, hIc, 5), iceEdgeMat);
            ic.rotation.x = Math.PI;
            ic.position.set(cx + (rnd - 0.5) * 0.36, cy - 0.5 - hIc * 0.42, 0.45);
            scene.add(ic);
          }
          // Subtle icy side rim on exposed vertical walls
          if (openL) {
            const edge = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.92, 1.35), iceEdgeMat);
            edge.position.set(cx - 0.48, cy, 0.05);
            scene.add(edge);
          }
          if (openR) {
            const edge = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.92, 1.35), iceEdgeMat);
            edge.position.set(cx + 0.48, cy, 0.05);
            scene.add(edge);
          }
        }
      }
    }

    renderer.render(scene, cam);
    await postFile('threejs_ice_blocks.png', await canvasToBlob(renderer.domElement));
    renderer.dispose();
  }
}

// =========================================================================
// PART 2: ARTICULATED 3D CAVALEIRO NEGRO RIG -> ORTHOGRAPHIC SPRITE SHEET
// =========================================================================
function buildKnightRig() {
  const root = new THREE.Group();

  const armorMat = new THREE.MeshStandardMaterial({ color: 0x3b4454, roughness: 0.42, metalness: 0.38 });
  const armorEdgeMat = new THREE.MeshStandardMaterial({ color: 0x7c8ea8, roughness: 0.28, metalness: 0.48 });
  const darkLeatherMat = new THREE.MeshStandardMaterial({ color: 0x3a2b24, roughness: 0.72, metalness: 0.08 });
  const cloakMat = new THREE.MeshStandardMaterial({ color: 0x202532, roughness: 0.82, metalness: 0.05, side: THREE.DoubleSide });
  const skinMat = new THREE.MeshStandardMaterial({ color: 0xdca482, roughness: 0.62, metalness: 0.02 });
  const hairMat = new THREE.MeshStandardMaterial({ color: 0x1a1d26, roughness: 0.75, metalness: 0.08 });
  const ironArmMat = new THREE.MeshStandardMaterial({ color: 0x6f7f94, roughness: 0.30, metalness: 0.52 });
  const swordBladeMat = new THREE.MeshStandardMaterial({ color: 0x5c6678, roughness: 0.32, metalness: 0.46 });
  const swordEdgeMat = new THREE.MeshStandardMaterial({ color: 0xd8e4f2, roughness: 0.16, metalness: 0.55 });
  const berserkGlowMat = new THREE.MeshStandardMaterial({ color: 0xff2c42, emissive: 0xff162e, emissiveIntensity: 2.8, roughness: 0.2 });
  const slashMat = new THREE.MeshBasicMaterial({ color: 0xff3b52, transparent: true, opacity: 0.68, side: THREE.DoubleSide });
  const boltMat = new THREE.MeshStandardMaterial({ color: 0xffe4a8, emissive: 0xffaa33, emissiveIntensity: 1.1 });

  const hips = new THREE.Group();
  hips.position.y = 0.95;
  root.add(hips);

  // Pelvis / tassets
  const pelvis = new THREE.Mesh(new THREE.BoxGeometry(0.42, 0.24, 0.34), armorMat);
  hips.add(pelvis);

  // Legs
  const makeLeg = (zOff) => {
    const hip = new THREE.Group();
    hip.position.set(0, -0.08, zOff);
    const thigh = new THREE.Mesh(new THREE.CylinderGeometry(0.105, 0.09, 0.44, 8), armorMat);
    thigh.position.y = -0.22;
    hip.add(thigh);
    const knee = new THREE.Group();
    knee.position.y = -0.44;
    const kneeCap = new THREE.Mesh(new THREE.BoxGeometry(0.18, 0.14, 0.18), armorEdgeMat);
    knee.add(kneeCap);
    const shin = new THREE.Mesh(new THREE.CylinderGeometry(0.095, 0.08, 0.42, 8), armorMat);
    shin.position.y = -0.21;
    knee.add(shin);
    const boot = new THREE.Mesh(new THREE.BoxGeometry(0.28, 0.14, 0.16), darkLeatherMat);
    boot.position.set(0.05, -0.40, 0);
    knee.add(boot);
    hip.add(knee);
    hips.add(hip);
    return { hip, knee };
  };
  const legR = makeLeg(0.12);
  const legL = makeLeg(-0.12);

  // Torso
  const torso = new THREE.Group();
  torso.position.y = 0.12;
  hips.add(torso);
  const chest = new THREE.Mesh(new THREE.BoxGeometry(0.44, 0.56, 0.46), armorMat);
  chest.position.y = 0.28;
  torso.add(chest);
  const breastPlate = new THREE.Mesh(new THREE.BoxGeometry(0.48, 0.32, 0.48), armorEdgeMat);
  breastPlate.position.set(0.03, 0.36, 0);
  torso.add(breastPlate);
  // Diagonal leather sword-strap across chest
  const strap = new THREE.Mesh(new THREE.BoxGeometry(0.50, 0.08, 0.50), darkLeatherMat);
  strap.position.set(0.01, 0.30, 0);
  strap.rotation.x = 0.55;
  torso.add(strap);

  // Head + spiky hair + hinged Berserker Wolf-Helm
  const head = new THREE.Group();
  head.position.set(0.03, 0.68, 0);
  torso.add(head);
  const skull = new THREE.Mesh(new THREE.BoxGeometry(0.27, 0.30, 0.25), skinMat);
  skull.position.y = 0.14;
  head.add(skull);
  // Spiky black hair crown
  const hairBase = new THREE.Mesh(new THREE.BoxGeometry(0.30, 0.15, 0.28), hairMat);
  hairBase.position.set(-0.02, 0.27, 0);
  head.add(hairBase);
  for (let i = 0; i < 6; i++) {
    const spike = new THREE.Mesh(new THREE.ConeGeometry(0.055, 0.18, 4), hairMat);
    spike.position.set(-0.10 + i * 0.045, 0.35 + (i%2)*0.03, (i%3 - 1)*0.07);
    spike.rotation.z = -0.35 + i * 0.14;
    head.add(spike);
  }
  // Berserker Wolf-Helm (hidden unless berserker mode)
  const wolfHelm = new THREE.Group();
  const helmBody = new THREE.Mesh(new THREE.BoxGeometry(0.35, 0.34, 0.31), armorMat);
  helmBody.position.set(0.03, 0.16, 0);
  wolfHelm.add(helmBody);
  const snout = new THREE.Mesh(new THREE.ConeGeometry(0.14, 0.30, 4), armorEdgeMat);
  snout.rotation.z = -Math.PI / 2 - 0.15;
  snout.position.set(0.24, 0.14, 0);
  wolfHelm.add(snout);
  for (const ez of [-0.11, 0.11]) {
    const ear = new THREE.Mesh(new THREE.ConeGeometry(0.06, 0.28, 4), armorEdgeMat);
    ear.position.set(-0.06, 0.40, ez);
    ear.rotation.z = 0.28;
    wolfHelm.add(ear);
    const eye = new THREE.Mesh(new THREE.BoxGeometry(0.09, 0.045, 0.045), berserkGlowMat);
    eye.position.set(0.19, 0.18, ez * 0.85);
    wolfHelm.add(eye);
  }
  wolfHelm.visible = false;
  head.add(wolfHelm);

  // Flowing tattered black cloak (3 articulated segments)
  const cloakTop = new THREE.Group();
  cloakTop.position.set(-0.22, 0.56, 0);
  torso.add(cloakTop);
  const collar = new THREE.Mesh(new THREE.CylinderGeometry(0.23, 0.28, 0.14, 8), cloakMat);
  collar.position.set(0.22, 0.02, 0);
  cloakTop.add(collar);
  const c1 = new THREE.Mesh(new THREE.BoxGeometry(0.12, 0.55, 0.54), cloakMat);
  c1.position.set(-0.08, -0.26, 0);
  cloakTop.add(c1);
  const cloakMid = new THREE.Group();
  cloakMid.position.set(-0.12, -0.52, 0);
  cloakTop.add(cloakMid);
  const c2 = new THREE.Mesh(new THREE.BoxGeometry(0.10, 0.52, 0.62), cloakMat);
  c2.position.set(-0.06, -0.24, 0);
  cloakMid.add(c2);
  const cloakTail = new THREE.Group();
  cloakTail.position.set(-0.10, -0.48, 0);
  cloakMid.add(cloakTail);
  for (let t = -2; t <= 2; t++) {
    const tatter = new THREE.Mesh(new THREE.ConeGeometry(0.09, 0.36 + Math.abs(t)*0.06, 4), cloakMat);
    tatter.rotation.x = Math.PI;
    tatter.position.set(-0.04, -0.16, t * 0.13);
    cloakTail.add(tatter);
  }

  // Arms: Right organic armored arm, Left mechanical iron arm + repeating crossbow!
  const makeArm = (zOff, isMech) => {
    const sh = new THREE.Group();
    sh.position.set(0.02, 0.52, zOff);
    const pauldron = new THREE.Mesh(new THREE.BoxGeometry(0.28, 0.20, 0.24), armorEdgeMat);
    pauldron.position.set(0, 0.04, zOff > 0 ? 0.04 : -0.04);
    sh.add(pauldron);
    const upper = new THREE.Mesh(new THREE.CylinderGeometry(0.085, 0.075, 0.36, 7), isMech ? ironArmMat : armorMat);
    upper.position.y = -0.18;
    sh.add(upper);
    const elbow = new THREE.Group();
    elbow.position.y = -0.36;
    const fore = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.07, 0.36, 7), isMech ? ironArmMat : armorEdgeMat);
    fore.position.y = -0.18;
    elbow.add(fore);
    const hand = new THREE.Mesh(new THREE.BoxGeometry(0.13, 0.13, 0.12), isMech ? ironArmMat : darkLeatherMat);
    hand.position.y = -0.38;
    elbow.add(hand);

    let crossbow = null;
    if (isMech) {
      crossbow = new THREE.Group();
      crossbow.position.set(0.08, -0.24, 0);
      const stock = new THREE.Mesh(new THREE.BoxGeometry(0.10, 0.42, 0.10), ironArmMat);
      crossbow.add(stock);
      const prod = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.06, 0.44), armorEdgeMat);
      prod.position.set(0.04, -0.18, 0);
      crossbow.add(prod);
      const bolt = new THREE.Mesh(new THREE.CylinderGeometry(0.018, 0.018, 0.38, 5), boltMat);
      bolt.position.set(0.06, -0.18, 0);
      crossbow.add(bolt);
      elbow.add(crossbow);
    }
    sh.add(elbow);
    torso.add(sh);
    return { sh, elbow, crossbow };
  };
  const armR = makeArm(0.30, false);
  const armL = makeArm(-0.30, true);

  // Colossal Dragonslayer Greatsword (mountable on back OR in hands!)
  const makeColossalSword = () => {
    const g = new THREE.Group();
    const grip = new THREE.Mesh(new THREE.CylinderGeometry(0.042, 0.042, 0.44, 6), darkLeatherMat);
    grip.position.y = -0.22;
    g.add(grip);
    const pommel = new THREE.Mesh(new THREE.SphereGeometry(0.075, 7, 6), armorEdgeMat);
    pommel.position.y = -0.45;
    g.add(pommel);
    const guard = new THREE.Mesh(new THREE.BoxGeometry(0.24, 0.09, 0.18), armorEdgeMat);
    g.add(guard);
    // Massive thick raw-iron slab blade
    const blade = new THREE.Mesh(new THREE.BoxGeometry(0.28, 1.55, 0.065), swordBladeMat);
    blade.position.y = 0.80;
    g.add(blade);
    const bevelL = new THREE.Mesh(new THREE.BoxGeometry(0.05, 1.50, 0.03), swordEdgeMat);
    bevelL.position.set(0.15, 0.80, 0);
    g.add(bevelL);
    const bevelR = new THREE.Mesh(new THREE.BoxGeometry(0.05, 1.50, 0.03), swordEdgeMat);
    bevelR.position.set(-0.15, 0.80, 0);
    g.add(bevelR);
    const tip = new THREE.Mesh(new THREE.ConeGeometry(0.18, 0.34, 4), swordEdgeMat);
    tip.rotation.y = Math.PI / 4;
    tip.position.y = 1.72;
    g.add(tip);
    return g;
  };
  const swordBack = makeColossalSword();
  swordBack.position.set(-0.14, 0.25, -0.24);
  swordBack.rotation.z = -2.42;
  torso.add(swordBack);

  const swordHand = makeColossalSword();
  swordHand.position.set(0.12, -0.36, -0.14);
  swordHand.rotation.z = -Math.PI * 0.5;
  swordHand.visible = false;
  armR.elbow.add(swordHand);

  // Sleek crescent slash arc for melee
  const slashArc = new THREE.Mesh(new THREE.RingGeometry(1.18, 1.56, 28, 1, -0.75, 1.85), slashMat);
  slashArc.position.set(0.32, 1.20, 0.55);
  slashArc.visible = false;
  root.add(slashArc);

  // Berserker crimson aura sparks
  const auraGroup = new THREE.Group();
  for (let i = 0; i < 14; i++) {
    const a = (i / 14) * Math.PI * 2;
    const sp = new THREE.Mesh(new THREE.OctahedronGeometry(0.075, 0), berserkGlowMat);
    sp.position.set(Math.cos(a) * 0.72, 1.15 + Math.sin(a) * 0.85, (i%2 ? 0.35 : -0.35));
    auraGroup.add(sp);
  }
  auraGroup.visible = false;
  root.add(auraGroup);

  return { root, hips, torso, head, wolfHelm, legR, legL, armR, armL, cloakTop, cloakMid, cloakTail, swordBack, swordHand, slashArc, auraGroup };
}

function poseKnight(rig, clip, t, aimAngle = 0.0, berserker = false) {
  // Reset defaults
  rig.hips.position.set(0, 0.96, 0);
  rig.hips.rotation.set(0, 0, 0);
  rig.torso.rotation.set(0, 0, -0.06);
  rig.head.rotation.set(0, 0, 0.04);
  rig.legR.hip.rotation.z = 0.22; rig.legR.knee.rotation.z = -0.15;
  rig.legL.hip.rotation.z = -0.24; rig.legL.knee.rotation.z = -0.18;
  rig.armR.sh.rotation.z = -0.18; rig.armR.elbow.rotation.z = 0.35;
  rig.armL.sh.rotation.z = 0.55; rig.armL.elbow.rotation.z = 0.75;
  rig.cloakTop.rotation.z = -0.25; rig.cloakMid.rotation.z = -0.20; rig.cloakTail.rotation.z = -0.15;
  rig.swordBack.visible = true;
  rig.swordHand.visible = false;
  rig.slashArc.visible = false;
  rig.wolfHelm.visible = berserker;
  rig.auraGroup.visible = berserker;

  const pi2 = Math.PI * 2;
  if (berserker) {
    rig.auraGroup.rotation.z = t * 1.4;
  }

  if (clip === 'idle') {
    const b = Math.sin(t * pi2);
    rig.hips.position.y = 0.96 + b * 0.028;
    rig.torso.rotation.z = -0.07 + b * 0.03;
    rig.cloakTop.rotation.z = -0.26 - b * 0.09;
    rig.cloakMid.rotation.z = -0.22 - Math.cos(t * pi2) * 0.12;
    rig.armL.sh.rotation.z = 0.52 + b * 0.05;
  } else if (clip === 'walk') {
    const ph = t * pi2;
    const s = Math.sin(ph), c = Math.cos(ph);
    rig.hips.position.y = 0.95 + Math.abs(c) * 0.07;
    rig.torso.rotation.z = -0.22 + Math.abs(s) * 0.05;
    rig.legR.hip.rotation.z = s * 0.78;
    rig.legR.knee.rotation.z = -Math.max(0, -c) * 0.85 - 0.12;
    rig.legL.hip.rotation.z = -s * 0.78;
    rig.legL.knee.rotation.z = -Math.max(0, c) * 0.85 - 0.12;
    rig.armR.sh.rotation.z = -s * 0.65 - 0.15;
    rig.armR.elbow.rotation.z = 0.55;
    rig.armL.sh.rotation.z = s * 0.45 + 0.50;
    rig.armL.elbow.rotation.z = 0.75;
    rig.cloakTop.rotation.z = -0.58 - s * 0.16;
    rig.cloakMid.rotation.z = -0.35 - c * 0.20;
    rig.cloakTail.rotation.z = -0.28 + s * 0.18;
  } else if (clip === 'aim' || clip === 'shoot') {
    const recoil = clip === 'shoot' ? Math.sin(t * Math.PI) * 0.24 : t * 0.06;
    rig.hips.position.y = 0.92;
    rig.torso.rotation.z = -0.16 + recoil * 0.4;
    rig.legR.hip.rotation.z = 0.42; rig.legR.knee.rotation.z = -0.32;
    rig.legL.hip.rotation.z = -0.45; rig.legL.knee.rotation.z = -0.25;
    // Left mechanical arm aims straight at aimAngle (0=right, +pi/2=up, -pi/2=down)
    rig.armL.sh.rotation.z = Math.PI / 2 + aimAngle + recoil;
    rig.armL.elbow.rotation.z = 0.05;
    rig.armR.sh.rotation.z = Math.PI / 2 + aimAngle - 0.25;
    rig.armR.elbow.rotation.z = 0.42;
    rig.head.rotation.z = aimAngle * 0.45;
    rig.cloakTop.rotation.z = -0.36 - recoil * 0.3;
  } else if (clip === 'melee') {
    rig.swordBack.visible = false;
    rig.swordHand.visible = true;
    // Dramatic windup -> massive horizontal-to-diagonal Dragonslayer sweep -> follow-through
    const swing = t < 0.25 ? -1.4 + t * 1.2 : (t < 0.68 ? -1.1 + ((t - 0.25) / 0.43) * 3.1 : 2.0 + (t - 0.68) * 0.4);
    rig.hips.position.y = 0.90;
    rig.torso.rotation.z = -0.10 - (t > 0.25 ? 0.22 : -0.12);
    rig.legR.hip.rotation.z = 0.55; rig.legR.knee.rotation.z = -0.45;
    rig.legL.hip.rotation.z = -0.58; rig.legL.knee.rotation.z = -0.25;
    rig.armR.sh.rotation.z = 1.65 - swing;
    rig.armR.elbow.rotation.z = 0.18;
    rig.armL.sh.rotation.z = 1.55 - swing * 0.92;
    rig.armL.elbow.rotation.z = 0.22;
    rig.swordHand.rotation.z = -Math.PI * 0.45 - swing * 0.22;
    rig.cloakTop.rotation.z = -0.68;
    rig.cloakMid.rotation.z = -0.42;
    if (t >= 0.28 && t <= 0.72) {
      rig.slashArc.visible = true;
      rig.slashArc.rotation.z = 0.45 - (t - 0.28) * 2.2;
    }
  } else if (clip === 'jump' || clip === 'fall') {
    const up = clip === 'jump';
    rig.hips.position.y = up ? 1.08 : 1.00;
    rig.torso.rotation.z = up ? -0.18 : 0.06;
    rig.legR.hip.rotation.z = up ? 0.75 : 0.25; rig.legR.knee.rotation.z = up ? -1.05 : -0.55;
    rig.legL.hip.rotation.z = up ? -0.35 : -0.45; rig.legL.knee.rotation.z = -0.45;
    rig.cloakTop.rotation.z = up ? -0.12 : -1.05;
    rig.cloakMid.rotation.z = up ? -0.05 : -0.62;
  } else if (clip === 'crouch') {
    rig.hips.position.y = 0.58;
    rig.torso.rotation.z = -0.38;
    rig.legR.hip.rotation.z = 1.15; rig.legR.knee.rotation.z = -1.75;
    rig.legL.hip.rotation.z = -0.35; rig.legL.knee.rotation.z = -1.25;
    rig.cloakTop.rotation.z = -0.65;
  } else if (clip === 'dash') {
    rig.hips.position.y = 0.86;
    rig.torso.rotation.z = -0.68;
    rig.legR.hip.rotation.z = 0.45; rig.legR.knee.rotation.z = -0.85;
    rig.legL.hip.rotation.z = -0.95; rig.legL.knee.rotation.z = -0.45;
    rig.cloakTop.rotation.z = -1.15;
    rig.cloakMid.rotation.z = -0.55;
  } else if (clip === 'death') {
    rig.hips.position.y = Math.max(0.28, 0.96 - t * 0.68);
    rig.hips.rotation.z = t * 1.48;
    rig.cloakTop.rotation.z = -0.85;
  }
}

async function renderKnightSheet() {
  const CELL = 256;
  const CLIPS = [
    { name: 'idle', count: 4, clip: 'idle', aim: 0, berserk: false },
    { name: 'walk', count: 8, clip: 'walk', aim: 0, berserk: false },
    { name: 'aim_up', count: 2, clip: 'aim', aim: Math.PI * 0.46, berserk: false },
    { name: 'aim_high', count: 2, clip: 'aim', aim: Math.PI * 0.24, berserk: false },
    { name: 'aim', count: 2, clip: 'aim', aim: 0.0, berserk: false },
    { name: 'aim_low', count: 2, clip: 'aim', aim: -Math.PI * 0.24, berserk: false },
    { name: 'aim_down', count: 2, clip: 'aim', aim: -Math.PI * 0.46, berserk: false },
    { name: 'shoot', count: 3, clip: 'shoot', aim: 0.0, berserk: false },
    { name: 'melee', count: 6, clip: 'melee', aim: 0.0, berserk: false },
    { name: 'jump', count: 2, clip: 'jump', aim: 0.0, berserk: false },
    { name: 'fall', count: 2, clip: 'fall', aim: 0.0, berserk: false },
    { name: 'crouch', count: 1, clip: 'crouch', aim: 0.0, berserk: false },
    { name: 'dash', count: 2, clip: 'dash', aim: 0.0, berserk: false },
    { name: 'death', count: 3, clip: 'death', aim: 0.0, berserk: false },
    { name: 'ult_idle', count: 4, clip: 'idle', aim: 0.0, berserk: true },
    { name: 'ult_walk', count: 6, clip: 'walk', aim: 0.0, berserk: true },
    { name: 'ult_melee', count: 6, clip: 'melee', aim: 0.0, berserk: true },
  ];

  const totalFrames = CLIPS.reduce((a, c) => a + c.count, 0);
  const cols = 10;
  const rows = Math.ceil(totalFrames / cols);

  const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true, preserveDrawingBuffer: true });
  renderer.setSize(CELL, CELL, false);
  renderer.setClearColor(0x000000, 0);
  renderer.toneMapping = THREE.ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.25;

  const scene = new THREE.Scene();
  // Orthographic box framing the 2.2-unit-tall warrior plus colossal sword sweep
  const cam = new THREE.OrthographicCamera(-1.95, 1.95, 2.75, -0.35, 0.1, 30);
  cam.position.set(0.12, 0.18, 10);
  cam.lookAt(0, 0, 0);

  scene.add(new THREE.HemisphereLight(0xb8dcff, 0x3a2d36, 1.35));
  scene.add(new THREE.AmbientLight(0x6b829e, 0.95));
  const key = new THREE.DirectionalLight(0xffffff, 2.4);
  key.position.set(4, 7, 11);
  scene.add(key);
  const rimCold = new THREE.DirectionalLight(0x7ad6ff, 2.1);
  rimCold.position.set(-7, 5, -4);
  scene.add(rimCold);
  const rimCrimson = new THREE.DirectionalLight(0xff6070, 0.9);
  rimCrimson.position.set(5, -2, -5);
  scene.add(rimCrimson);

  const rig = buildKnightRig();
  rig.root.rotation.y = 0.22; // slight 3/4 readability like classic side-view fighters
  scene.add(rig.root);

  const sheet = document.createElement('canvas');
  sheet.width = cols * CELL;
  sheet.height = rows * CELL;
  const ctx = sheet.getContext('2d');

  const meta = { cell: CELL, cols, rows, clips: {} };
  let idx = 0;
  for (const c of CLIPS) {
    meta.clips[c.name] = [];
    for (let i = 0; i < c.count; i++) {
      const t = c.count === 1 ? 0 : i / (c.name === 'walk' || c.name === 'idle' || c.name === 'ult_idle' || c.name === 'ult_walk' ? c.count : c.count - 1);
      poseKnight(rig, c.clip, t, c.aim, c.berserk);
      renderer.render(scene, cam);
      const gx = (idx % cols) * CELL;
      const gy = Math.floor(idx / cols) * CELL;
      ctx.drawImage(renderer.domElement, gx, gy);
      meta.clips[c.name].push([gx, gy, CELL, CELL]);
      idx++;
    }
  }

  await postFile('threejs_knight_sheet.png', await canvasToBlob(sheet));
  await postJson('threejs_knight_meta.json', meta);
  renderer.dispose();
}

(async () => {
  try {
    await renderIceHall();
    await renderKnightSheet();
    await fetch('/done');
  } catch (err) {
    await fetch('/error?msg=' + encodeURIComponent(String(err && err.stack || err)));
  }
})();
</script>
</body>
</html>`;

let doneResolve, doneReject;
const donePromise = new Promise((res, rej) => { doneResolve = res; doneReject = rej; });

const server = http.createServer((req, res) => {
  const url = new URL(req.url, 'http://127.0.0.1');
  console.log('REQ', req.method, url.pathname, url.search);
  if (url.pathname === '/') {
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
    res.end(HTML);
    return;
  }
  if (url.pathname === '/three.module.js' || url.pathname === '/three.core.js') {
    const file = path.join(path.dirname(THREE_JS), path.basename(url.pathname));
    res.writeHead(200, { 'Content-Type': 'application/javascript' });
    fs.createReadStream(file).pipe(res);
    return;
  }
  if (url.pathname.startsWith('/src/')) {
    const fn = path.basename(url.pathname);
    const fp = path.join(DEV_SRC, fn);
    if (fs.existsSync(fp)) {
      res.writeHead(200, { 'Content-Type': fn.endsWith('.png') ? 'image/png' : 'image/jpeg' });
      fs.createReadStream(fp).pipe(res);
      return;
    }
    res.writeHead(404); res.end();
    return;
  }
  if (url.pathname === '/save' && req.method === 'POST') {
    const fn = path.basename(url.searchParams.get('name') || 'out.png');
    const chunks = [];
    req.on('data', c => chunks.push(c));
    req.on('end', () => {
      const buf = Buffer.concat(chunks);
      fs.writeFileSync(path.join(DEV_SRC, fn), buf);
      console.log('SAVED', fn, buf.length, 'bytes');
      res.writeHead(200); res.end('ok');
    });
    return;
  }
  if (url.pathname === '/done') {
    res.writeHead(200); res.end('ok');
    doneResolve();
    return;
  }
  if (url.pathname === '/error') {
    const msg = url.searchParams.get('msg') || 'unknown';
    res.writeHead(200); res.end('ok');
    doneReject(new Error(msg));
    return;
  }
  res.writeHead(404); res.end();
});

await new Promise(r => server.listen(0, '127.0.0.1', r));
const port = server.address().port;
console.log('Three.js render server on http://127.0.0.1:' + port);

const profDir = fs.mkdtempSync('/tmp/tla-threejs-prof-');
const chrome = spawn('chromium', [
  '--headless=new',
  `--user-data-dir=${profDir}`,
  '--password-store=basic',
  '--no-first-run',
  '--no-default-browser-check',
  '--no-sandbox',
  '--disable-gpu-sandbox',
  '--enable-webgl',
  '--ignore-gpu-blocklist',
  '--use-gl=angle',
  '--use-angle=swiftshader',
  '--enable-unsafe-swiftshader',
  '--enable-logging=stderr',
  '--v=0',
  '--window-size=1944,1104',
  `http://127.0.0.1:${port}/`,
], { stdio: ['ignore', 'pipe', 'pipe'] });

let stderr = '';
chrome.stderr.on('data', d => {
  const s = d.toString();
  stderr += s;
  if (s.includes('CONSOLE') || s.includes('ERROR')) process.stderr.write(s);
});

try {
  await Promise.race([
    donePromise,
    new Promise((_, rej) => setTimeout(() => rej(new Error('Timeout waiting for Three.js render. stderr: ' + stderr.slice(-800))), 60000)),
  ]);
  console.log('Three.js rendering finished cleanly.');
} finally {
  chrome.kill('SIGTERM');
  server.close();
  try { fs.rmSync(profDir, { recursive: true, force: true }); } catch {}
}
process.exit(0);
