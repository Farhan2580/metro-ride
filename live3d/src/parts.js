// Geometry helpers. Profiles are cross-sections of the line in (r, z):
// r metres to the right of the centreline facing Motijheel, z metres above
// the street, listed counter-clockwise as seen looking toward Motijheel.

import * as THREE from 'three';

/** A rectangle profile, counter-clockwise. */
export const rect = (r0, r1, z0, z1) => [
  [r0, z0],
  [r1, z0],
  [r1, z1],
  [r0, z1],
];

/** The same profile on the other side of the centreline, still counter-clockwise. */
export const mirror = (profile) => profile.map(([r, z]) => [-r, z]).reverse();

/** A BufferGeometry from flat arrays. */
export function geometry(pos, nor, uv, idx) {
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('normal', new THREE.Float32BufferAttribute(nor, 3));
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2));
  g.setIndex(idx);
  return g;
}

/**
 * A profile swept along the track from [s0] to [s1]. Each edge of the
 * profile gets its own vertices, so corners stay crisp. Texture u runs along
 * the line ([uLen] metres per repeat); v runs round the profile, or across it
 * (vMode 'r': |r| from [vOff]) or up it (vMode 'z').
 */
export function sweep(track, s0, s1, profile, o = {}) {
  const { closed = true, uLen = 8, vLen = 8, vMode = 'edge', vOff = 0, capStart = false, capEnd = false } = o;
  const frames = track.samples(s0, s1).map((s) => track.frame(s));
  const pos = [], nor = [], uv = [], idx = [];
  const edges = closed ? profile.length : profile.length - 1;
  let acc = 0;
  for (let e = 0; e < edges; e++) {
    const a = profile[e], b = profile[(e + 1) % profile.length];
    const len = Math.hypot(b[0] - a[0], b[1] - a[1]);
    if (len < 1e-6) continue;
    const nr = (b[1] - a[1]) / len, nz = -(b[0] - a[0]) / len;
    const base = pos.length / 3;
    for (const f of frames) {
      for (const [q, edgeV] of [
        [a, acc],
        [b, acc + len],
      ]) {
        pos.push(f.p[0] + f.r[0] * q[0], f.p[1] + f.r[1] * q[0], q[1]);
        nor.push(f.r[0] * nr, f.r[1] * nr, nz);
        const v = vMode === 'r' ? (Math.abs(q[0]) - vOff) / vLen : vMode === 'z' ? (q[1] - vOff) / vLen : edgeV / vLen;
        uv.push(f.s / uLen, v);
      }
    }
    for (let i = 0; i + 1 < frames.length; i++) {
      const k = base + i * 2;
      idx.push(k, k + 2, k + 1, k + 1, k + 2, k + 3);
    }
    acc += len;
  }
  if (closed && capStart) cap(frames[0], profile, false, pos, nor, uv, idx, vLen);
  if (closed && capEnd) cap(frames[frames.length - 1], profile, true, pos, nor, uv, idx, vLen);
  return geometry(pos, nor, uv, idx);
}

// The flat end of a swept profile, facing back down the line (or on along it).
function cap(f, profile, end, pos, nor, uv, idx, vLen) {
  const tris = THREE.ShapeUtils.triangulateShape(
    profile.map(([r, z]) => new THREE.Vector2(r, z)),
    [],
  );
  const base = pos.length / 3;
  const sign = end ? 1 : -1;
  for (const [r, z] of profile) {
    pos.push(f.p[0] + f.r[0] * r, f.p[1] + f.r[1] * r, z);
    nor.push(f.t[0] * sign, f.t[1] * sign, 0);
    uv.push(r / vLen, z / vLen);
  }
  for (let [a, b, c] of tris) {
    // Counter-clockwise in (r, z) faces back down the line; the far end faces on.
    const ccw = (profile[b][0] - profile[a][0]) * (profile[c][1] - profile[a][1]) -
      (profile[b][1] - profile[a][1]) * (profile[c][0] - profile[a][0]) > 0;
    if (ccw === end) [b, c] = [c, b];
    idx.push(base + a, base + b, base + c);
  }
}

/** Joins geometries into one. With {g, m} items, each m becomes a draw group (a material index). */
export function merge(items) {
  const list = items.map((it) => (it.isBufferGeometry ? { g: it, m: 0 } : it)).sort((a, b) => a.m - b.m);
  const pos = [], nor = [], uv = [], idx = [];
  const groups = [];
  for (const { g, m } of list) {
    const p = g.getAttribute('position'), n = g.getAttribute('normal'), t = g.getAttribute('uv');
    const base = pos.length / 3;
    const start = idx.length;
    for (let i = 0; i < p.count; i++) {
      pos.push(p.getX(i), p.getY(i), p.getZ(i));
      nor.push(n.getX(i), n.getY(i), n.getZ(i));
      uv.push(t ? t.getX(i) : 0, t ? t.getY(i) : 0);
    }
    if (g.index) for (let i = 0; i < g.index.count; i++) idx.push(base + g.index.getX(i));
    else for (let i = 0; i < p.count; i++) idx.push(base + i);
    const last = groups[groups.length - 1];
    if (last && last.m === m) last.count += idx.length - start;
    else groups.push({ start, count: idx.length - start, m });
  }
  const out = geometry(pos, nor, uv, idx);
  for (const gr of groups) out.addGroup(gr.start, gr.count, gr.m);
  return out;
}

/** A box from [a] to [b] (3D points), [w] wide and [h] high. */
export function beam(a, b, w, h) {
  const d = new THREE.Vector3(b[0] - a[0], b[1] - a[1], b[2] - a[2]);
  const len = d.length();
  const g = new THREE.BoxGeometry(len, w, h);
  const q = new THREE.Quaternion().setFromUnitVectors(new THREE.Vector3(1, 0, 0), d.normalize());
  g.applyQuaternion(q);
  g.translate((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2);
  return g;
}

/** A box [sx] x [sy] x [sz] centred at (x, y, z). */
export function box(sx, sy, sz, x, y, z) {
  return new THREE.BoxGeometry(sx, sy, sz).translate(x, y, z);
}

/**
 * A closed solid from eight corners: bottom ring then top ring, each going
 * round the same way. Flat faces; outward whichever way the corners run.
 */
export function solid(c) {
  const faces = [
    [0, 1, 2, 3],
    [7, 6, 5, 4],
    [0, 4, 5, 1],
    [1, 5, 6, 2],
    [2, 6, 7, 3],
    [3, 7, 4, 0],
  ];
  const centre = c.reduce((s, p) => [s[0] + p[0] / 8, s[1] + p[1] / 8, s[2] + p[2] / 8], [0, 0, 0]);
  const pos = [], nor = [], uv = [], idx = [];
  for (const f of faces) {
    const [a, b, cc, d] = f.map((i) => new THREE.Vector3(...c[i]));
    let n = new THREE.Vector3().subVectors(b, a).cross(new THREE.Vector3().subVectors(d, a)).normalize();
    let quad = [a, b, cc, d];
    const mid = a.clone().add(cc).multiplyScalar(0.5);
    if (n.dot(mid.sub(new THREE.Vector3(...centre))) < 0) {
      n.negate();
      quad = [a, d, cc, b];
    }
    const base = pos.length / 3;
    const w = quad[0].distanceTo(quad[1]), h = quad[0].distanceTo(quad[3]);
    const uvs = [
      [0, 0],
      [w / 4, 0],
      [w / 4, h / 4],
      [0, h / 4],
    ];
    quad.forEach((p, i) => {
      pos.push(p.x, p.y, p.z);
      nor.push(n.x, n.y, n.z);
      uv.push(...uvs[i]);
    });
    idx.push(base, base + 1, base + 2, base, base + 2, base + 3);
  }
  return geometry(pos, nor, uv, idx);
}

/** A matrix placing local geometry (x along, y to the left, z up) at a point facing [dir]. */
export function placeAt(m, x, y, z, dir) {
  m.makeRotationZ(Math.atan2(dir[1], dir[0]));
  m.setPosition(x, y, z);
  return m;
}
