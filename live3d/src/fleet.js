// The trains: six stainless-steel cars with the red and green band, a cab
// at each end, pantographs up on the wire, lamps lit (white ahead, red
// behind) and doors that slide open at the platform. Our own model of a
// metro train, drawn to Line 6's size.
//
// Every train is drawn with a handful of instanced meshes, so twenty trains
// cost about as much as one.

import * as THREE from 'three';
import { CAR, H, DOORS_CAB, DOORS_MID } from './consts.js';
import { merge, box, beam } from './parts.js';
import * as T from './textures.js';
import { sendRange } from './tune.js';

const L = CAR.L;
const ZB = 0.98, ZS = 3.22, ZR = 3.72; // foot of the body, top of the side, top of the roof
const XN = L / 2 - 2.6; // where the nose starts on a cab car
const MAX_TRAINS = 28;

// ------------------------------------------------------------------ shape

// The cross-section, as one loop: right side up, over the roof, left side
// down, along the bottom. (y is to the car's left, z up from the rail.)
const SIDE_R = [
  [-1.38, ZB],
  [-1.47, 1.2],
  [-1.5, 1.5],
  [-1.5, 3.0],
  [-1.485, ZS],
];
const ROOF = (() => {
  const out = [];
  for (let i = 0; i <= 12; i++) {
    const a = (Math.PI * i) / 12, c = Math.cos(a), s = Math.sin(a);
    out.push([-1.485 * Math.sign(c) * Math.abs(c) ** 0.7, ZS + (ZR - ZS) * Math.abs(s) ** 0.6]);
  }
  return out;
})();
const SIDE_L = SIDE_R.map(([y, z]) => [-y, z]).reverse();
const BOTTOM = [
  [1.38, ZB],
  [-1.38, ZB],
];

// The nose: the windscreen leans back and the corners round off.
const lean = (z) => (z > 1.55 ? (z - 1.55) * 0.3 : 0);
const corner = (y) => 0.55 * (Math.abs(y) / 1.5) ** 4;
function deform(x0, y, z, cab) {
  if (!cab || x0 <= XN) return [x0, y, z];
  const u = (x0 - XN) / (L / 2 - XN);
  const xf = L / 2 - lean(z) - corner(y);
  return [XN + u * (xf - XN), y * (1 - 0.05 * u * u), z - 0.2 * u * u * Math.min(1, Math.max(0, (z - 2.95) / 0.77))];
}

/** A surface of the car: [poly] carried along [xs], each triangle turned outward. */
function loft(poly, xs, cab, uvOf) {
  const pos = [], uv = [], idx = [];
  for (const x0 of xs) {
    for (const [y, z] of poly) {
      pos.push(...deform(x0, y, z, cab));
      uv.push(...uvOf(x0, y, z));
    }
  }
  const n = poly.length;
  const tri = (a, b, c) => {
    const p = (i) => new THREE.Vector3(pos[i * 3], pos[i * 3 + 1], pos[i * 3 + 2]);
    const A = p(a), B = p(b), C = p(c);
    const nrm = new THREE.Vector3().subVectors(B, A).cross(new THREE.Vector3().subVectors(C, A));
    const mid = A.clone().add(B).add(C).divideScalar(3);
    const out = new THREE.Vector3(0, mid.y, mid.z - 2.35);
    if (nrm.dot(out) < 0) idx.push(a, c, b);
    else idx.push(a, b, c);
  };
  for (let j = 0; j + 1 < xs.length; j++) {
    for (let i = 0; i + 1 < n; i++) {
      const a = j * n + i, b = a + 1, c = a + n, d = c + 1;
      tri(a, b, c);
      tri(b, d, c);
    }
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
  g.setIndex(idx);
  g.computeVertexNormals();
  return g;
}

/** The end of the car at [x0]: flat for a gangway, or the cab's face. */
function endCap(x0, cab, front) {
  const ring = [...SIDE_R, ...ROOF.slice(1), ...SIDE_L.slice(1), ...BOTTOM.slice(1, -1)];
  const pts = ring.map(([y, z]) => deform(x0, y, z, cab));
  const uvs = ring.map(([y, z]) => [(y + 1.5) / 3, (z - ZB) / (ZR - ZB)]);
  const cx = pts.reduce((s, p) => s + p[0], 0) / pts.length;
  const pos = [cx + (front ? 0.05 : 0), 0, (ZB + ZR) / 2], uv = [0.5, 0.5], idx = [];
  for (let i = 0; i < pts.length; i++) {
    pos.push(...pts[i]);
    uv.push(...uvs[i]);
  }
  const sign = x0 > 0 ? 1 : -1;
  for (let i = 0; i < pts.length; i++) {
    const a = 1 + i, b = 1 + ((i + 1) % pts.length);
    // Counter-clockwise seen from outside the car's end.
    const ya = pos[a * 3 + 1], za = pos[a * 3 + 2], yb = pos[b * 3 + 1], zb = pos[b * 3 + 2];
    const cross = (ya - 0) * (zb - pos[2]) - (za - pos[2]) * (yb - 0);
    if (cross * sign > 0) idx.push(0, a, b);
    else idx.push(0, b, a);
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
  g.setIndex(idx);
  g.computeVertexNormals();
  return g;
}

// Bogies with their wheels, boxes of equipment under the floor, and the
// air-conditioning units on the roof.
function running() {
  const parts = [];
  for (const bx of [-CAR.bogie, CAR.bogie]) {
    parts.push(box(2.6, 2.0, 0.42, bx, 0, 0.62));
    parts.push(box(0.5, 2.3, 0.18, bx, 0, 0.86));
    for (const ax of [-1.05, 1.05]) {
      for (const y of [-0.78, 0.78]) {
        parts.push(new THREE.CylinderGeometry(0.43, 0.43, 0.13, 18).translate(bx + ax, y, 0.43));
      }
      parts.push(new THREE.CylinderGeometry(0.08, 0.08, 1.5, 8).translate(bx + ax, 0, 0.43));
    }
  }
  parts.push(box(3.6, 2.4, 0.5, -2.2, 0, 0.7), box(2.4, 2.2, 0.42, 2.6, 0, 0.74), box(1.2, 2.3, 0.34, 4.6, 0, 0.79));
  return parts;
}
function roofUnits() {
  return [box(3.1, 1.95, 0.3, -4.7, 0, ZR + 0.08), box(3.1, 1.95, 0.3, 4.7, 0, ZR + 0.08), box(2.6, 1.6, 0.06, -4.7, 0, ZR + 0.25), box(2.6, 1.6, 0.06, 4.7, 0, ZR + 0.25)];
}

function carGeometry(cab) {
  const xs = cab ? [-L / 2, XN, ...[0.12, 0.25, 0.4, 0.55, 0.7, 0.82, 0.92, 1].map((u) => XN + u * (L / 2 - XN))] : [-L / 2, L / 2];
  const sideUV = (x0, y, z) => [(x0 + L / 2) / L, (z - ZB) / (ZS - ZB)];
  const flatUV = (x0, y) => [(x0 + L / 2) / L, (y + 1.5) / 3];
  return merge([
    { g: loft(SIDE_R, xs, cab, sideUV), m: 0 },
    { g: loft(SIDE_L, xs, cab, sideUV), m: 0 },
    { g: loft(ROOF, xs, cab, flatUV), m: 1 },
    ...roofUnits().map((g) => ({ g, m: 1 })),
    { g: loft(BOTTOM, xs, cab, flatUV), m: 2 },
    ...running().map((g) => ({ g, m: 2 })),
    { g: endCap(-L / 2, cab, false), m: 3 },
    { g: endCap(L / 2, cab, cab), m: cab ? 4 : 3 },
  ]);
}

// A single-arm pantograph, raised to the wire.
function pantograph() {
  const up = H.contact - H.railTop; // contact wire above the rail
  const z0 = ZR + 0.12;
  const parts = [
    box(1.7, 1.5, 0.08, 5.2, 0, z0),
    new THREE.CylinderGeometry(0.07, 0.07, 0.12, 8).rotateX(Math.PI / 2).translate(4.6, 0.6, ZR + 0.04),
    new THREE.CylinderGeometry(0.07, 0.07, 0.12, 8).rotateX(Math.PI / 2).translate(5.8, -0.6, ZR + 0.04),
    beam([4.6, 0, z0 + 0.05], [6.0, 0, (z0 + up) / 2 + 0.05], 0.09, 0.09),
    beam([6.0, 0, (z0 + up) / 2 + 0.05], [5.2, 0, up - 0.08], 0.07, 0.07),
    box(0.22, 1.75, 0.07, 5.2, 0, up - 0.035),
    beam([5.2, 0.87, up - 0.035], [5.2, 1.05, up - 0.2], 0.05, 0.05),
    beam([5.2, -0.87, up - 0.035], [5.2, -1.05, up - 0.2], 0.05, 0.05),
  ];
  return merge(parts);
}

// ------------------------------------------------------------------ fleet

export class Fleet {
  constructor(track, at) {
    this.track = track;
    this.at = at;
    const side = T.carSide(false), sideCab = T.carSide(true), front = T.carFront();
    const std = (o) => new THREE.MeshStandardMaterial(o);
    const roof = std({ color: 0xbfc5ca, roughness: 0.55, metalness: 0.6 });
    const dark = std({ color: 0x2b3035, roughness: 0.7, metalness: 0.4 });
    const end = std({ color: 0x4a5259, roughness: 0.6, metalness: 0.5 });
    const lit = (t, k) => ({ emissive: 0xffffff, emissiveMap: t.glow, emissiveIntensity: k });
    const sideMat = (t) => std({ map: t.map, roughnessMap: t.pbr, metalnessMap: t.pbr, roughness: 1, metalness: 1, ...lit(t, 0) });
    const frontMat = std({ map: front.map, roughnessMap: front.pbr, metalnessMap: front.pbr, roughness: 1, metalness: 1, ...lit(front, 0.5) });
    this.sides = [];
    const midSide = sideMat(side), cabSide = sideMat(sideCab);
    this.sides = [midSide, cabSide];
    this.front = frontMat;
    this.mid = new THREE.InstancedMesh(carGeometry(false), [midSide, roof, dark, end, end], MAX_TRAINS * 4);
    this.cab = new THREE.InstancedMesh(carGeometry(true), [cabSide, roof, dark, end, frontMat], MAX_TRAINS * 2);
    this.panto = new THREE.InstancedMesh(pantograph(), dark, MAX_TRAINS * 2);
    this.bellows = new THREE.InstancedMesh(box(0.85, 2.05, 2.3, 0, 0, 2.2), std({ color: 0x24282c, roughness: 0.9 }), MAX_TRAINS * 5);
    const lampGeo = merge(
      [-0.95, 0.95].map((y) => {
        const p = deform(L / 2, y, 1.47, true);
        return new THREE.CircleGeometry(0.12, 16).rotateY(Math.PI / 2).translate(p[0] + 0.03, y, 1.47);
      }),
    );
    this.lamps = new THREE.InstancedMesh(lampGeo, new THREE.MeshBasicMaterial({ color: 0xffffff, toneMapped: false }), MAX_TRAINS * 2);
    // After dark: a glow round each lamp, and light thrown on the track ahead.
    const glowGeo = merge(
      [-0.95, 0.95].map((y) => {
        const p = deform(L / 2, y, 1.47, true);
        return new THREE.PlaneGeometry(1.5, 1.5).rotateY(Math.PI / 2).translate(p[0] + 0.08, y, 1.47);
      }),
    );
    const additive = (map) =>
      new THREE.MeshBasicMaterial({
        map,
        transparent: true,
        opacity: 0,
        blending: THREE.AdditiveBlending,
        depthWrite: false,
        toneMapped: false,
      });
    this.glow = new THREE.InstancedMesh(glowGeo, additive(T.halo()), MAX_TRAINS * 2);
    this.beam = new THREE.InstancedMesh(
      new THREE.PlaneGeometry(38, 3.2).translate(L / 2 + 0.5 + 19, 0, H.slabTop - H.railTop + 0.04),
      additive(T.beam()),
      MAX_TRAINS,
    );
    this.glow.renderOrder = this.beam.renderOrder = 3;
    // Open doors: the lit inside of the car, and the two leaves sliding apart.
    const opening = new THREE.PlaneGeometry(1.32, 1.85).rotateX(Math.PI / 2).rotateZ(Math.PI).translate(0, 0, 2.055);
    this.doorways = new THREE.InstancedMesh(opening, new THREE.MeshBasicMaterial({ map: T.doorway() }), MAX_TRAINS * 24);
    const leaf = new THREE.PlaneGeometry(0.66, 1.85).rotateX(Math.PI / 2).rotateZ(Math.PI).translate(0, 0, 2.055);
    this.leaves = new THREE.InstancedMesh(leaf, std({ map: T.doorLeaf(), roughness: 0.32, metalness: 0.8 }), MAX_TRAINS * 48);
    this.meshes = [this.mid, this.cab, this.panto, this.bellows, this.lamps, this.glow, this.beam, this.doorways, this.leaves];
    for (const m of this.meshes) {
      m.frustumCulled = false;
      m.count = 0;
      m.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
    }
    for (const m of [this.mid, this.cab, this.panto, this.bellows]) {
      m.castShadow = true;
      m.receiveShadow = true;
    }
    this.head = new THREE.Color(1.0, 0.96, 0.82);
    this.tail = new THREE.Color(1.0, 0.12, 0.1);
    this.tailGlow = new THREE.Color(0.9, 0.08, 0.06);
    // Their colours exist from the start, so the shader built before the
    // first frame is the one the lamps are drawn with.
    for (const m of [this.lamps, this.glow]) m.setColorAt(0, this.head);
    this.glowOn = false;
    this.beamOn = false;
    this._m = new THREE.Matrix4();
    this._r = new THREE.Matrix4();
  }

  /** Night: [k] from 0 (day) to 1 (dark). Windows light up, headlights glow. */
  night(k) {
    for (const m of this.sides) m.emissiveIntensity = 1.35 * k;
    this.front.emissiveIntensity = 0.5 + 1.1 * k;
    this.glow.material.opacity = 0.95 * k;
    this.beam.material.opacity = 0.5 * k;
    this.glowOn = k > 0.02;
    this.beamOn = k > 0.02;
  }

  /**
   * Draws the trains [trains] lists: {along, south, doors}. Only those within
   * [radius] metres of [focus] are drawn, nearest first.
   */
  update(trains, focus, radius) {
    const near = [];
    for (const t of trains) {
      const p = this.track.pointAt(t.along);
      const d = Math.hypot(p[0] - focus[0], p[1] - focus[1]);
      if (d < radius) near.push([d, t]);
    }
    near.sort((a, b) => a[0] - b[0]);
    let nm = 0, nc = 0, np = 0, nb = 0, nl = 0, nd = 0, nleaf = 0, nbeam = 0;
    const m = this._m;
    for (const [, t] of near.slice(0, MAX_TRAINS)) {
      const dir = t.south ? 1 : -1;
      const off = t.south ? -H.lane : H.lane;
      for (let c = 0; c < 6; c++) {
        const sC = t.along + dir * (2.5 - c) * CAR.pitch;
        const F = this.track.offsetAt(sC + dir * CAR.bogie, off), R = this.track.offsetAt(sC - dir * CAR.bogie, off);
        const cx = (F[0] + R[0]) / 2, cy = (F[1] + R[1]) / 2;
        let fx = F[0] - R[0], fy = F[1] - R[1];
        const fl = Math.hypot(fx, fy);
        fx /= fl;
        fy /= fl;
        const heading = Math.atan2(fy, fx);
        const tail = c === 5;
        m.makeRotationZ(heading + (tail ? Math.PI : 0)).setPosition(cx, cy, H.railTop);
        if (t.own) {
          // The train you're riding: you're in its cab, so only its light ahead shows.
          if (c === 0 && this.beamOn) this.beam.setMatrixAt(nbeam++, m);
          continue;
        }
        if (c === 0 || tail) {
          this.cab.setMatrixAt(nc++, m);
          this.lamps.setMatrixAt(nl, m);
          this.glow.setMatrixAt(nl, m);
          this.glow.setColorAt(nl, tail ? this.tailGlow : this.head);
          this.lamps.setColorAt(nl++, tail ? this.tail : this.head);
          if (!tail && this.beamOn) this.beam.setMatrixAt(nbeam++, m);
        } else {
          this.mid.setMatrixAt(nm++, m);
        }
        if (c === 1 || c === 4) {
          // Pantographs face the same way on both motor cars.
          m.makeRotationZ(heading + (c === 4 ? Math.PI : 0)).setPosition(cx, cy, H.railTop);
          this.panto.setMatrixAt(np++, m);
        }
        if (c < 5) {
          const sg = sC - dir * CAR.pitch / 2;
          const g = this.track.offsetAt(sg, off), gd = this.track.dirAt(sg);
          m.makeRotationZ(Math.atan2(gd[1], gd[0])).setPosition(g[0], g[1], H.railTop);
          this.bellows.setMatrixAt(nb++, m);
        }
        if (t.doors > 0) {
          // Doors open on the platform side: the train's left.
          const lx = -fy, ly = fx;
          const local = c === 0 ? DOORS_CAB : tail ? DOORS_CAB.map((x) => -x) : DOORS_MID;
          for (const o of local) {
            const x = cx + fx * o + lx * 1.508, y = cy + fy * o + ly * 1.508;
            m.makeRotationZ(heading).setPosition(x, y, H.railTop);
            this.doorways.setMatrixAt(nd++, m);
            for (const side of [-1, 1]) {
              const s = side * (0.33 + t.doors * 0.64);
              m.makeRotationZ(heading).setPosition(x + fx * s + lx * 0.014, y + fy * s + ly * 0.014, H.railTop);
              this.leaves.setMatrixAt(nleaf++, m);
            }
          }
        }
      }
    }
    const counts = [
      [this.mid, nm],
      [this.cab, nc],
      [this.panto, np],
      [this.bellows, nb],
      [this.lamps, nl],
      [this.glow, this.glowOn ? nl : 0],
      [this.beam, nbeam],
      [this.doorways, nd],
      [this.leaves, nleaf],
    ];
    // Only the instances in use go to the GPU.
    for (const [mesh, n] of counts) {
      mesh.count = n;
      sendRange(mesh.instanceMatrix, 0, n * 16);
    }
    sendRange(this.lamps.instanceColor, 0, nl * 3);
    sendRange(this.glow.instanceColor, 0, this.glowOn ? nl * 3 : 0);
  }
}
