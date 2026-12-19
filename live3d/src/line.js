// The line itself, still: the box-girder deck on its piers, the track slabs
// and rails, the overhead wire on its masts, and each station: platforms
// with screen doors, an arched roof with a glazed ridge, the concourse over
// the street, stairs down to the pavement and the station's name.

import * as THREE from 'three';
import { H, CHUNK, STATION_HALF, PLATFORM_HALF, trainDoorOffsets } from './consts.js';
import { sweep, rect, mirror, merge, beam, box, solid, placeAt } from './parts.js';
import * as T from './textures.js';
import { sendRange } from './tune.js';

const GIRDER = [
  [-2.2, 9.2],
  [2.2, 9.2],
  [2.9, 10.6],
  [4.9, 11.1],
  [4.9, 11.4],
  [-4.9, 11.4],
  [-4.9, 11.1],
  [-2.9, 10.6],
];

const ROOF_R = 10.8;
const roofZ = (r) => 18.4 + 1.5 * (1 - (r / ROOF_R) ** 2);
function arch(r0, r1, th, n = 8) {
  const out = [];
  for (let i = 0; i <= n; i++) {
    const r = r1 - ((r1 - r0) * i) / n;
    out.push([r, roofZ(r)]);
  }
  for (let i = 0; i <= n; i++) {
    const r = r0 + ((r1 - r0) * i) / n;
    out.push([r, roofZ(r) - th]);
  }
  return out;
}

export function materials(envIntensity = 1) {
  const std = (o) => new THREE.MeshStandardMaterial({ envMapIntensity: envIntensity, ...o });
  const fac = T.facade();
  const conc = T.concrete();
  const tiles = T.platformTop();
  return {
    concrete: std({ map: conc, roughness: 0.92, metalness: 0 }),
    pier: std({ map: T.concrete('#bdb9b0', 21), roughness: 0.9, metalness: 0 }),
    parapet: std({ map: T.concrete('#d3d0c8', 5), roughness: 0.88, metalness: 0 }),
    slab: std({ map: T.trackSlab(), roughness: 0.95, metalness: 0 }),
    rail: std({ color: 0xc3c8cd, roughness: 0.28, metalness: 1 }),
    steel: std({ color: 0xa2aab1, roughness: 0.45, metalness: 0.85 }),
    // The same steel for the repeated parts (roof columns, masts, door rails),
    // drawn instanced: their own material, so three.js doesn't switch shaders
    // between them and the stations' single steel parts on every frame.
    steelRow: std({ color: 0xa2aab1, roughness: 0.45, metalness: 0.85 }),
    // Lit from above at night: the tiles glow with their own colours.
    platform: std({ map: tiles, roughness: 0.6, metalness: 0, emissive: 0xfff0d8, emissiveMap: tiles, emissiveIntensity: 0 }),
    roof: std({ map: T.roofMetal(), roughness: 0.62, metalness: 0.22, side: THREE.DoubleSide }),
    // Strip lights under the roof, off by day.
    stair: std({ map: fac.map, roughnessMap: fac.pbr, metalnessMap: fac.pbr, roughness: 1, metalness: 1 }),
    lamp: std({ color: 0xdfe4e8, roughness: 0.4, metalness: 0.2, emissive: 0xfff2dc, emissiveIntensity: 0 }),
    roofGlass: std({
      color: 0x9fc6d6,
      roughness: 0.05,
      metalness: 0.1,
      transparent: true,
      opacity: 0.42,
      depthWrite: false,
      side: THREE.DoubleSide,
    }),
    facade: std({
      map: fac.map,
      roughnessMap: fac.pbr,
      metalnessMap: fac.pbr,
      roughness: 1,
      metalness: 1,
      emissive: 0xffffff,
      emissiveMap: fac.glow,
      emissiveIntensity: 0,
    }),
    screen: std({
      color: 0xb5dbe8,
      roughness: 0.05,
      metalness: 0.1,
      transparent: true,
      opacity: 0.3,
      depthWrite: false,
      side: THREE.DoubleSide,
    }),
    screenDoor: std({
      map: T.screenDoor(),
      roughness: 0.1,
      metalness: 0.3,
      transparent: true,
      depthWrite: false,
      side: THREE.DoubleSide,
    }),
    wire: new THREE.LineBasicMaterial({ color: 0x30363b }),
  };
}

/**
 * Builds the line. [at] holds each station's metres along the track and
 * [names] their names. Returns the scene group and the platform screen
 * doors, which open with the trains.
 */
export function buildLine(track, at, names, M) {
  const group = new THREE.Group();
  const buckets = new Map();
  const put = (s, key, g) => {
    const k = `${Math.floor(s / CHUNK)}|${key}`;
    if (!buckets.has(k)) buckets.set(k, []);
    buckets.get(k).push(g);
  };
  // A swept piece, cut at chunk edges.
  const run = (s0, s1, key, profile, o = {}) => {
    let a = s0;
    while (a < s1 - 0.01) {
      const b = Math.min(s1, (Math.floor(a / CHUNK) + 1) * CHUNK);
      put(a, key, sweep(track, a, b, profile, { ...o, capStart: o.caps && a === s0, capEnd: o.caps && b === s1 }));
      a = b;
    }
  };
  const S0 = -130, S1 = track.length + 130;
  const near = (s, pad) => at.some((a) => Math.abs(s - a) < pad);

  // The deck and what runs along it.
  run(S0, S1, 'concrete', GIRDER, { uLen: 8, vLen: 8, caps: true });
  for (const l of [-H.lane, H.lane]) {
    run(S0, S1, 'slab', rect(l - 1.3, l + 1.3, H.deckTop, H.slabTop), {
      uLen: 0.6,
      vMode: 'r',
      vOff: Math.abs(l) - 1.3,
      vLen: 2.6,
      caps: true,
    });
    for (const c of [l - 0.7525, l + 0.7525]) run(S0, S1, 'rail', rect(c - 0.036, c + 0.036, H.slabTop, H.railTop), { caps: true });
  }
  // Parapet walls between stations.
  const gaps = [[S0, at[0] - STATION_HALF]];
  for (let i = 0; i + 1 < at.length; i++) gaps.push([at[i] + STATION_HALF, at[i + 1] - STATION_HALF]);
  gaps.push([at[at.length - 1] + STATION_HALF, S1]);
  for (const [a, b] of gaps) {
    if (b - a < 1) continue;
    run(a, b, 'parapet', rect(4.5, 4.9, H.deckTop, 12.55), { caps: true });
    run(a, b, 'parapet', rect(-4.9, -4.5, H.deckTop, 12.55), { caps: true });
    run(a, b, 'parapet', rect(4.42, 4.95, 12.55, 12.68), { caps: true });
    run(a, b, 'parapet', rect(-4.95, -4.42, 12.55, 12.68), { caps: true });
  }

  // Stations.
  const doorAt = trainDoorOffsets();
  const signs = [];
  for (let i = 0; i < at.length; i++) {
    const a = at[i];
    // Platforms, either side of the tracks.
    run(a - PLATFORM_HALF, a + PLATFORM_HALF, 'platform', rect(3.72, 8.6, H.deckTop, H.platformTop), {
      uLen: 2.4,
      vMode: 'r',
      vOff: 3.72,
      vLen: 4.88,
      caps: true,
    });
    run(a - PLATFORM_HALF, a + PLATFORM_HALF, 'platform', rect(-8.6, -3.72, H.deckTop, H.platformTop), {
      uLen: 2.4,
      vMode: 'r',
      vOff: 3.72,
      vLen: 4.88,
      caps: true,
    });
    // Back walls of the platforms, waist high, with a handrail.
    for (const side of [-1, 1]) {
      const p = side > 0 ? rect(8.6, 8.8, H.platformTop, 13.95) : rect(-8.8, -8.6, H.platformTop, 13.95);
      run(a - PLATFORM_HALF, a + PLATFORM_HALF, 'parapet', p, { caps: true });
      run(a - PLATFORM_HALF, a + PLATFORM_HALF, 'steel', side > 0 ? rect(8.55, 8.85, 13.95, 14.05) : rect(-8.85, -8.55, 13.95, 14.05), {
        caps: true,
      });
    }
    // The deck under the station and the concourse below it.
    run(a - 78, a + 78, 'concrete', rect(-12, 12, 10.0, H.deckTop), { caps: true });
    run(a - 70, a + 70, 'concrete', rect(-12, 12, 5.8, 6.4), { caps: true });
    run(a - 70, a + 70, 'facade', rect(11.7, 12, 6.4, 10.0), { uLen: 3, vMode: 'z', vOff: 5.8, vLen: 4.4, caps: true });
    run(a - 70, a + 70, 'facade', rect(-12, -11.7, 6.4, 10.0), { uLen: 3, vMode: 'z', vOff: 5.8, vLen: 4.4, caps: true });
    for (const e of [-1, 1]) {
      const s = a + e * 70;
      run(Math.min(s, s - e * 0.3), Math.max(s, s - e * 0.3), 'facade', rect(-11.7, 11.7, 6.4, 10.0), {
        uLen: 3,
        vMode: 'z',
        vOff: 5.8,
        vLen: 4.4,
        caps: true,
      });
    }
    // The roof: metal either side of a glazed ridge.
    run(a - STATION_HALF, a + STATION_HALF, 'roof', arch(2.8, ROOF_R, 0.22), { uLen: 0.6, caps: true });
    run(a - STATION_HALF, a + STATION_HALF, 'roof', mirror(arch(2.8, ROOF_R, 0.22)), { uLen: 0.6, caps: true });
    run(a - STATION_HALF, a + STATION_HALF, 'roofGlass', arch(-2.8, 2.8, 0.06, 6), { caps: true });
    for (const r of [-6.2, 6.2]) {
      const z = roofZ(6.2) - 0.62;
      run(a - PLATFORM_HALF + 2, a + PLATFORM_HALF - 2, 'lamp', rect(r - 0.14, r + 0.14, z, z + 0.07), { caps: true });
    }
    // Stairs down to the pavement at each end, on both sides.
    for (const e of [-1, 1]) {
      for (const side of [-1, 1]) {
        const top = a + e * 66, foot = a + e * 82;
        const r0 = side * 12.2, r1 = side * 15.2;
        const pt = (s, r, z) => {
          const q = track.offsetAt(s, r);
          return [q[0], q[1], z];
        };
        put(a, 'stair', solid([pt(top, r0, 5.8), pt(top, r1, 5.8), pt(foot, r1, 0), pt(foot, r0, 0), pt(top, r0, 9.0), pt(top, r1, 9.0), pt(foot, r1, 3.0), pt(foot, r0, 3.0)]));
      }
    }
    signs.push(...signBoards(track, a, names[i]));
  }

  // Join each chunk's pieces, one mesh per material.
  for (const [k, list] of buckets) {
    const key = k.split('|')[1];
    const mesh = new THREE.Mesh(merge(list), M[key]);
    mesh.castShadow = !['roofGlass', 'lamp'].includes(key);
    mesh.receiveShadow = true;
    if (key === 'roofGlass') mesh.renderOrder = 2;
    group.add(mesh);
  }
  for (const s of signs) group.add(s);
  const signMats = [...new Set(signs.map((s) => s.material))];

  // Piers along the open line, and the station's columns over the street.
  const m = new THREE.Matrix4();
  const pierS = [];
  for (let s = S0 + 15; s < S1; s += 30) if (!near(s, 74)) pierS.push(s);
  const piers = new THREE.InstancedMesh(pierGeometry(), M.pier, pierS.length);
  pierS.forEach((s, i) => {
    const f = track.frame(s);
    piers.setMatrixAt(i, placeAt(m, f.p[0], f.p[1], 0, f.t));
  });
  const cols = [];
  for (const a of at) for (let s = a - 60; s <= a + 60; s += 15) for (const r of [-10.6, 0, 10.6]) cols.push([s, r]);
  const columns = new THREE.InstancedMesh(columnGeometry(), M.pier, cols.length);
  cols.forEach(([s, r], i) => {
    const f = track.frame(s), q = track.offsetAt(s, r);
    columns.setMatrixAt(i, placeAt(m, q[0], q[1], 0, f.t));
  });
  // Steel columns holding the station roofs.
  const roofCols = [];
  for (const a of at) for (let s = a - 84; s <= a + 84; s += 12) for (const r of [-8.35, 8.35]) roofCols.push([s, r]);
  const roofColumns = new THREE.InstancedMesh(
    new THREE.CylinderGeometry(0.2, 0.2, roofZ(8.35) - 0.2 - H.platformTop, 10)
      .rotateX(Math.PI / 2)
      .translate(0, 0, (roofZ(8.35) - 0.2 + H.platformTop) / 2),
    M.steelRow,
    roofCols.length,
  );
  roofCols.forEach(([s, r], i) => {
    const f = track.frame(s), q = track.offsetAt(s, r);
    roofColumns.setMatrixAt(i, placeAt(m, q[0], q[1], 0, f.t));
  });
  // Masts for the overhead wire, both sides, every 50 m between stations.
  const mastS = [];
  for (let s = S0 + 25; s < S1; s += 50) if (!near(s, STATION_HALF + 4)) mastS.push(s);
  const masts = new THREE.InstancedMesh(mastGeometry(), M.steelRow, mastS.length * 2);
  mastS.forEach((s, i) => {
    const f = track.frame(s);
    masts.setMatrixAt(2 * i, placeAt(m, f.p[0], f.p[1], 0, f.t));
    masts.setMatrixAt(2 * i + 1, placeAt(m, f.p[0], f.p[1], 0, [-f.t[0], -f.t[1]]));
  });
  for (const im of [piers, columns, roofColumns, masts]) {
    im.castShadow = true;
    im.receiveShadow = true;
    im.computeBoundingSphere();
    group.add(im);
  }
  group.add(...wires(track, S0, S1));

  const screens = new ScreenDoors(track, at, doorAt, M);
  group.add(...screens.meshes);
  // Night: [k] from 0 (day) to 1 (dark). The stations light up.
  const night = (k) => {
    M.lamp.emissiveIntensity = 2.2 * k;
    M.platform.emissiveIntensity = 0.42 * k;
    M.facade.emissiveIntensity = 0.95 * k;
    for (const m of signMats) m.emissiveIntensity = 0.85 * k;
  };
  return { group, screens, night };
}

function pierGeometry() {
  const col = new THREE.Shape();
  const w = 0.9, d = 1.1, r = 0.42; // half sizes along and across, corner radius
  col.moveTo(-w + r, -d);
  col.lineTo(w - r, -d);
  col.quadraticCurveTo(w, -d, w, -d + r);
  col.lineTo(w, d - r);
  col.quadraticCurveTo(w, d, w - r, d);
  col.lineTo(-w + r, d);
  col.quadraticCurveTo(-w, d, -w, d - r);
  col.lineTo(-w, -d + r);
  col.quadraticCurveTo(-w, -d, -w + r, -d);
  const column = new THREE.ExtrudeGeometry(col, { depth: 8.1, bevelEnabled: false, curveSegments: 3 });
  // The pier head, flaring out under the girder.
  const head = new THREE.Shape();
  head.moveTo(-1.1, 8.0);
  head.lineTo(1.1, 8.0);
  head.lineTo(2.9, 8.95);
  head.lineTo(2.9, 9.2);
  head.lineTo(-2.9, 9.2);
  head.lineTo(-2.9, 8.95);
  const cap = new THREE.ExtrudeGeometry(head, { depth: 1.9, bevelEnabled: false });
  // Shape (x, y) becomes (across, up); its depth runs along the line.
  cap.applyMatrix4(new THREE.Matrix4().set(0, 0, 1, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1)).translate(-0.95, 0, 0);
  for (const g of [column, cap]) {
    const uv = g.getAttribute('uv');
    for (let i = 0; i < uv.count; i++) uv.setXY(i, uv.getX(i) / 4, uv.getY(i) / 4);
  }
  return merge([column, cap]);
}

function columnGeometry() {
  return merge([box(1.3, 1.3, 5.8, 0, 0, 2.9), box(1.8, 1.8, 0.4, 0, 0, 5.6)]);
}

// A mast on the left of the track (local +y), its arms reaching over it.
function mastGeometry() {
  const x = 0, y = 4.25, foot = H.deckTop;
  const top = H.messenger + 0.45;
  return merge([
    box(0.5, 0.5, 0.3, x, y, foot + 0.15),
    box(0.26, 0.26, top - foot, x, y, (top + foot) / 2),
    beam([x, y, H.messenger + 0.2], [x, H.lane - 0.9, H.messenger + 0.2], 0.09, 0.09),
    beam([x, y, H.contact + 0.35], [x, H.lane + 0.2, H.messenger + 0.18], 0.07, 0.07),
    beam([x, H.lane + 0.5, H.contact + 0.45], [x, H.lane - 0.1, H.contact + 0.02], 0.05, 0.05),
  ]);
}

// The contact wire (zig-zagging a little so it wears the pantograph evenly),
// the messenger wire sagging between masts, and the droppers between them.
function wires(track, S0, S1) {
  const chunks = new Map();
  const seg = (s, a, b) => {
    const k = Math.floor(s / CHUNK);
    if (!chunks.has(k)) chunks.set(k, []);
    chunks.get(k).push(...a, ...b);
  };
  for (const l of [-H.lane, H.lane]) {
    const lane = l < 0 ? -1 : 1;
    for (let s = S0 + 25, n = 0; s + 50 <= S1; s += 50, n++) {
      const stagger = (k) => l + lane * (k % 2 === 0 ? 0.2 : -0.2);
      for (let k = 0; k < 5; k++) {
        const s0 = s + k * 10, s1 = s0 + 10;
        const t0 = k / 5, t1 = (k + 1) / 5;
        const off0 = stagger(n) + (stagger(n + 1) - stagger(n)) * t0;
        const off1 = stagger(n) + (stagger(n + 1) - stagger(n)) * t1;
        const c0 = track.offsetAt(s0, off0), c1 = track.offsetAt(s1, off1);
        seg(s0, [c0[0], c0[1], H.contact], [c1[0], c1[1], H.contact]);
        const sag = (t) => H.messenger - 1.6 * t * (1 - t);
        const m0 = track.offsetAt(s0, l), m1 = track.offsetAt(s1, l);
        seg(s0, [m0[0], m0[1], sag(t0)], [m1[0], m1[1], sag(t1)]);
        if (k > 0) seg(s0, [m0[0], m0[1], sag(t0)], [c0[0], c0[1], H.contact]);
      }
    }
  }
  const out = [];
  for (const list of chunks.values()) {
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(list, 3));
    out.push(new THREE.LineSegments(g, M_WIRE()));
  }
  return out;
}
let wireMat;
const M_WIRE = () => (wireMat ??= new THREE.LineBasicMaterial({ color: 0x2c3237 }));

// The station's name on both long sides of the concourse.
function signBoards(track, a, name) {
  const tex = T.sign(name);
  const mat = new THREE.MeshStandardMaterial({
    map: tex,
    roughness: 0.5,
    metalness: 0.1,
    emissive: 0xffffff,
    emissiveMap: tex,
    emissiveIntensity: 0,
  });
  const out = [];
  for (const side of [-1, 1]) {
    const pos = [], uv = [];
    const r = side * 12.03, z0 = 7.25, z1 = 8.75;
    const sA = a - 9 * side, sB = a + 9 * side; // the viewer's left to right
    const A = track.offsetAt(sA, r), B = track.offsetAt(sB, r);
    pos.push(A[0], A[1], z0, B[0], B[1], z0, B[0], B[1], z1, A[0], A[1], z1);
    uv.push(0, 0, 1, 0, 1, 1, 0, 1);
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
    g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
    g.setIndex([0, 1, 2, 0, 2, 3]);
    g.computeVertexNormals();
    const mesh = new THREE.Mesh(g, mat);
    mesh.receiveShadow = true;
    out.push(mesh);
  }
  // Name boards hanging over both platforms, facing the trains, so the name
  // passes the windows as a train pulls in.
  const pos = [], uv = [], idx = [];
  for (const side of [-1, 1]) {
    for (let k = -2; k <= 2; k++) {
      const s0 = a + k * 30, r = side * 6.1, z0 = H.platformTop + 2.45, z1 = z0 + 0.5;
      const A = track.offsetAt(s0 + 1.8 * side, r), B = track.offsetAt(s0 - 1.8 * side, r); // left to right, seen from the track
      const n = pos.length / 3;
      pos.push(A[0], A[1], z0, B[0], B[1], z0, B[0], B[1], z1, A[0], A[1], z1);
      uv.push(0, 0, 1, 0, 1, 1, 0, 1);
      idx.push(n, n + 1, n + 2, n, n + 2, n + 3);
    }
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
  g.setIndex(idx);
  g.computeVertexNormals();
  out.push(new THREE.Mesh(g, mat));
  return out;
}

/**
 * Half-height glass screen doors along each platform edge, with an opening
 * at every train door. The leaves slide open while a train stands there.
 */
class ScreenDoors {
  constructor(track, at, doorAt, M) {
    this.track = track;
    this.at = at;
    this.doorAt = doorAt;
    const z0 = H.platformTop, z1 = H.platformTop + 1.5;
    const panelGeo = new THREE.BoxGeometry(1, 0.04, z1 - z0).translate(0, 0, (z0 + z1) / 2);
    const railGeo = new THREE.BoxGeometry(1, 0.12, 0.1).translate(0, 0, z1 + 0.05);
    const leafGeo = new THREE.PlaneGeometry(0.74, z1 - z0 - 0.05).rotateX(Math.PI / 2).translate(0, 0, (z0 + z1) / 2);
    const perSide = doorAt.length + 1;
    const count = at.length * 2 * perSide;
    this.panels = new THREE.InstancedMesh(panelGeo, M.screen, count);
    this.rails = new THREE.InstancedMesh(railGeo, M.steelRow, count);
    this.leaves = new THREE.InstancedMesh(leafGeo, M.screenDoor, at.length * 2 * doorAt.length * 2);
    this.panels.renderOrder = 1;
    this.leaves.renderOrder = 1;
    this.open = new Float32Array(at.length * 2).fill(-1);
    const m = new THREE.Matrix4();
    let n = 0;
    for (let i = 0; i < at.length; i++) {
      for (const side of [-1, 1]) {
        const r = side * 3.95;
        // Glass between the openings, from one end of the platform to the other.
        const edges = [at[i] - PLATFORM_HALF];
        for (const d of doorAt) edges.push(at[i] + d - 0.78, at[i] + d + 0.78);
        edges.push(at[i] + PLATFORM_HALF);
        for (let e = 0; e + 1 < edges.length; e += 2) {
          const mid = (edges[e] + edges[e + 1]) / 2, len = edges[e + 1] - edges[e];
          const f = track.frame(mid), q = track.offsetAt(mid, r);
          placeAt(m, q[0], q[1], 0, f.t).multiply(new THREE.Matrix4().makeScale(len, 1, 1));
          this.panels.setMatrixAt(n, m);
          this.rails.setMatrixAt(n, m);
          n++;
        }
      }
    }
    this.panels.count = this.rails.count = n;
    for (let i = 0; i < at.length; i++) for (const side of [0, 1]) this.set(i, side, 0);
    for (const im of [this.panels, this.rails, this.leaves]) {
      im.computeBoundingSphere();
      im.receiveShadow = true;
    }
    this.rails.castShadow = true;
    this.meshes = [this.panels, this.rails, this.leaves];
  }

  /** Opens station [i]'s doors on [side] (0 the southbound platform, 1 the northbound) to [open], 0 to 1. */
  set(i, side, open) {
    const k = i * 2 + side;
    if (Math.abs(this.open[k] - open) < 0.002) return false;
    this.open[k] = open;
    const m = new THREE.Matrix4();
    const r = (side === 0 ? -1 : 1) * 3.89;
    const first = k * this.doorAt.length * 2;
    let n = first;
    for (const d of this.doorAt) {
      for (const dir of [-1, 1]) {
        const s = this.at[i] + d + dir * (0.39 + open * 0.74);
        const f = this.track.frame(s), q = this.track.offsetAt(s, r);
        this.leaves.setMatrixAt(n++, placeAt(m, q[0], q[1], 0, f.t));
      }
    }
    sendRange(this.leaves.instanceMatrix, first * 16, (n - first) * 16);
    return true;
  }
}
