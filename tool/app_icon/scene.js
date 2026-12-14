// The app icon, after a photo of Agargaon: from the platform, a Line 6
// train pulls in under the station's arched steel roof, platform doors and
// the yellow line on the right. A small 3D scene (metres; rail top y = 0,
// the train's front at z = 0, its body running away along +z) seen through a
// pinhole camera, so every line is in true perspective. Original drawing: the
// train's livery and shape, no emblem or wordmark.

const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const norm = (a) => { const l = Math.hypot(...a); return [a[0] / l, a[1] / l, a[2] / l]; };
const f2 = (n) => Math.round(n * 100) / 100;

function camera({ eye, target, focal, cx, cy }) {
  const f = norm(sub(target, eye));
  const r = norm(cross([0, 1, 0], f));
  const u = cross(f, r);
  return (p) => {
    const d = sub(p, eye);
    const z = Math.max(dot(d, f), 0.05);
    return [cx + (focal * dot(d, r)) / z, cy - (focal * dot(d, u)) / z];
  };
}

// Samples an SVG-like path of M/H/V/L/Q/Z (absolute) into points.
function sample(d, n = 10) {
  const t = d.match(/[MHVLQZ]|-?[\d.]+/g);
  const pts = [];
  let i = 0, x = 0, y = 0;
  const num = () => +t[i++];
  while (i < t.length) {
    const c = t[i++];
    if (c === 'M' || c === 'L') { x = num(); y = num(); pts.push([x, y]); }
    else if (c === 'H') { x = num(); pts.push([x, y]); }
    else if (c === 'V') { y = num(); pts.push([x, y]); }
    else if (c === 'Q') {
      const qx = num(), qy = num(), ex = num(), ey = num();
      for (let k = 1; k <= n; k++) {
        const s = k / n;
        pts.push([(1 - s) ** 2 * x + 2 * (1 - s) * s * qx + s * s * ex, (1 - s) ** 2 * y + 2 * (1 - s) * s * qy + s * s * ey]);
      }
      x = ex; y = ey;
    }
  }
  return pts;
}
const circle = (cx, cy, r, n = 24) => Array.from({ length: n }, (_, k) => [cx + r * Math.cos((k / n) * 2 * Math.PI), cy + r * Math.sin((k / n) * 2 * Math.PI)]);

function scene(opts = {}) {
  const cam = camera({ eye: [3.4, 2.7, -12], target: [-0.6, 2.1, 6], focal: 140, cx: 54, cy: 53, ...opts.cam });
  const P = (p) => cam(p);
  const poly = (pts3, close = true) => 'M' + pts3.map((p) => P(p).map(f2).join(',')).join('L') + (close ? 'Z' : '');

  // The front: the train's face, in the 100-box face coordinates used before,
  // standing at z = 0 (raked back a little toward the top).
  const W = 2.84, H = 3.6, BOT = 0.35;
  const fromFace = ([fx, fy]) => {
    const y = BOT + ((86 - fy) / 78) * H;
    return [((fx - 50) / 68) * W, y, (y - BOT) * 0.1];
  };
  const fpoly = (d, n) => poly(sample(d, n).map(fromFace));
  const fcirc = (cx, cy, r) => poly(circle(cx, cy, r).map(fromFace));
  const sx = 1.52; // the side we see

  const body = 'M30,8 H70 Q80,8 81.5,18 L84,78 Q84.5,86 76,86 H24 Q15.5,86 16,78 L18.5,18 Q20,8 30,8 Z';
  const out = [];
  const add = (s) => out.push(s);

  // --- the hall
  add(`<defs>
    <linearGradient id="hall" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#1B2626"/><stop offset=".42" stop-color="#4F5E5B"/><stop offset="1" stop-color="#8A9692"/>
    </linearGradient>
    <radialGradient id="end" cx="${f2(P([0.5, 3, 400])[0] / 108)}" cy="${f2(P([0.5, 3, 400])[1] / 108)}" r=".55">
      <stop offset="0" stop-color="#FFF9E8"/><stop offset=".25" stop-color="#FCEFD0" stop-opacity=".75"/><stop offset="1" stop-color="#FCEFD0" stop-opacity="0"/>
    </radialGradient>
    <linearGradient id="silver" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#E9EDEE"/><stop offset="1" stop-color="#9FA8AC"/>
    </linearGradient>
    <linearGradient id="floor" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#C9CFCC"/><stop offset="1" stop-color="#8D9894"/>
    </linearGradient>
    <linearGradient id="glass" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#2B3C46"/><stop offset="1" stop-color="#0A1217"/>
    </linearGradient>
    <linearGradient id="hood" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#3CC583"/><stop offset=".5" stop-color="#12A35E"/><stop offset="1" stop-color="#0B7F47"/>
    </linearGradient>
    <linearGradient id="red" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#D9232F"/><stop offset="1" stop-color="#981420"/>
    </linearGradient>
    <linearGradient id="light" x1="0" y1="0" x2="1" y2="0">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity=".22"/><stop offset=".55" stop-color="#FFFFFF" stop-opacity="0"/>
      <stop offset="1" stop-color="#000000" stop-opacity=".18"/>
    </linearGradient>
    <radialGradient id="lamp"><stop offset="0" stop-color="#FFFFFF"/><stop offset=".55" stop-color="#FFF4D2"/><stop offset="1" stop-color="#E5D29A"/></radialGradient>
    <radialGradient id="glow"><stop offset="0" stop-color="#FFFBEA" stop-opacity=".95"/><stop offset="1" stop-color="#FFFBEA" stop-opacity="0"/></radialGradient>
    <clipPath id="front"><path d="${fpoly(body, 14)}"/></clipPath>
  </defs>
  <rect width="108" height="108" fill="url(#hall)"/>
  <rect width="108" height="108" fill="url(#end)"/>`);

  // Arched roof: steel ribs every 6 m, and the diagonal lattice between them.
  const R = 15, XC = 1.2, YC = 5.5;
  const vault = (a, z) => [XC + R * Math.cos(a), YC + R * Math.sin(a), z];
  for (let z = -3; z <= 150; z += 6) {
    const pts = []; for (let k = 0; k <= 36; k++) pts.push(vault(Math.PI * (0.06 + 0.88 * (k / 36)), z));
    const o = Math.max(0.18, 0.85 - z / 120);
    add(`<path d="${poly(pts, false)}" fill="none" stroke="#DDE4E1" stroke-opacity="${f2(o)}" stroke-width="${f2(Math.max(0.35, 1.6 - z / 60))}"/>`);
  }
  for (let k = -14; k <= 14; k++) {
    for (const sgn of [1, -1]) {
      const pts = [];
      for (let z = -3; z <= 150; z += 3) {
        const a = Math.PI / 2 + k * 0.11 + sgn * (z / 40);
        if (a < Math.PI * 0.06 || a > Math.PI * 0.94) continue;
        pts.push(vault(a, z));
      }
      if (pts.length > 1) add(`<path d="${poly(pts, false)}" fill="none" stroke="#C8D1CE" stroke-opacity=".22" stroke-width=".35"/>`);
    }
  }

  // Glass walls under the vault, with daylight behind them.
  for (const wx of [XC - R * Math.cos(Math.PI * 0.06), XC + R * Math.cos(Math.PI * 0.06)]) {
    const top = YC + R * Math.sin(Math.PI * 0.06);
    const a = P([wx, top, 150]), b = P([wx, 1.1, -3]);
    add(`<linearGradient id="day${wx > 0 ? 'R' : 'L'}" gradientUnits="userSpaceOnUse" x1="${f2(a[0])}" y1="${f2(a[1])}" x2="${f2(b[0])}" y2="${f2(b[1])}">
      <stop offset="0" stop-color="#F6F1E2"/><stop offset="1" stop-color="#A9C2C9"/></linearGradient>`);
    add(`<path d="${poly([[wx, 1.1, -3], [wx, 1.1, 150], [wx, top, 150], [wx, top, -3]])}" fill="url(#day${wx > 0 ? 'R' : 'L'})" fill-opacity=".85"/>`);
    for (let z = -3; z <= 150; z += 3) add(`<path d="${poly([[wx, 1.1, z], [wx, top, z]], false)}" stroke="#6E7C7A" stroke-opacity="${f2(Math.max(0.15, 0.7 - z / 100))}" stroke-width="${f2(Math.max(0.2, 0.9 - z / 80))}"/>`);
    add(`<path d="${poly([[wx, 3.6, -3], [wx, 3.6, 150]], false)}" stroke="#6E7C7A" stroke-opacity=".5" stroke-width=".5"/>`);
  }

  // The far platform on the left, and ours on the right with its yellow line.
  add(`<path d="${poly([[-2.3, 0, -12], [1.8, 0, -12], [1.8, 0, 160], [-2.3, 0, 160]])}" fill="#3B4241"/>`);
  for (let z = -11; z < 60; z += 0.9) add(`<path d="${poly([[-1.25, 0.1, z], [1.25, 0.1, z], [1.25, 0.1, z + 0.3], [-1.25, 0.1, z + 0.3]])}" fill="#323937"/>`);
  // Rails on top of the sleepers, catching the light.
  for (const rx of [-0.75, 0.75]) add(`<path d="${poly([[rx - 0.05, 0.17, -12], [rx + 0.05, 0.17, -12], [rx + 0.05, 0.17, 160], [rx - 0.05, 0.17, 160]])}" fill="#B9C1C0"/>`);
  add(`<path d="${poly([[-2.3, 0, -12], [-2.3, 0, 160], [-2.3, 1.1, 160], [-2.3, 1.1, -12]])}" fill="#6F7977"/>`);
  add(`<path d="${poly([[-14, 1.1, -12], [-2.3, 1.1, -12], [-2.3, 1.1, 160], [-14, 1.1, 160]])}" fill="#A7B0AD"/>`);
  add(`<path d="${poly([[-2.75, 1.11, -12], [-2.35, 1.11, -12], [-2.35, 1.11, 160], [-2.75, 1.11, 160]])}" fill="#E5B92C"/>`);
  add(`<path d="${poly([[1.8, 1.1, -8.8], [14, 1.1, -8.8], [14, 1.1, 160], [1.8, 1.1, 160]])}" fill="url(#floor)"/>`);
  {
    const a = P([5, 1.1, 150]), b = P([5, 1.1, -6]);
    add(`<linearGradient id="gloss" gradientUnits="userSpaceOnUse" x1="${f2(a[0])}" y1="${f2(a[1])}" x2="${f2(b[0])}" y2="${f2(b[1])}">
      <stop offset="0" stop-color="#FFFFFF" stop-opacity=".85"/><stop offset=".5" stop-color="#FFFFFF" stop-opacity=".18"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></linearGradient>`);
    add(`<path d="${poly([[3.2, 1.112, -8.8], [8.5, 1.112, -8.8], [8.5, 1.112, 160], [3.2, 1.112, 160]])}" fill="url(#gloss)"/>`);
  }
  add(`<path d="${poly([[2.55, 1.11, -8.8], [3.0, 1.11, -8.8], [3.0, 1.11, 160], [2.55, 1.11, 160]])}" fill="#F2C12E"/>`);

  // The train's side, far cars first.
  const side = (y0, y1, z0, z1) => poly([[sx, y0, z0], [sx, y0, z1], [sx, y1, z1], [sx, y1, z0]]);
  add(`<path d="${side(0.05, 0.62, 0, 160)}" fill="#1F2629"/>`);
  add(`<path d="${side(0.62, 3.7, 0.3, 160)}" fill="url(#silver)"/>`);
  add(`<path d="${side(3.7, 3.98, 0.3, 160)}" fill="#8F999D"/>`);
  add(`<path d="${side(3.42, 3.68, 0.3, 160)}" fill="#12A35E"/>`);
  for (let car = 5; car >= 0; car--) {
    const z0 = car * 20.2;
    for (const w of [[0.9, 2.7], [5.3, 7.7], [10.3, 12.7], [15.3, 17.7]]) {
      if (car === 0 && w[0] < 1) continue;
      add(`<path d="${side(2.0, 3.05, z0 + w[0], z0 + w[1])}" fill="#22303A"/>`);
    }
    for (const d of [3.4, 8.4, 13.4, 18.4]) {
      add(`<path d="${side(0.75, 3.15, z0 + d, z0 + d + 1.3)}" fill="#C9D0D3" stroke="#7E888C" stroke-width=".2"/>`);
      add(`<path d="${side(1.0, 3.05, z0 + d + 0.6, z0 + d + 0.7)}" fill="#D3212F"/>`);
    }
    add(`<path d="${side(0.62, 3.98, z0 + 20.1, z0 + 20.3)}" fill="#3A4448"/>`);
  }
  // The cab's green and red wrapping round onto the side.
  add(`<path d="${poly([[sx, 3.98, 0.3], [sx, 3.98, 3.0], [sx, 3.3, 2.7], [sx, 2.2, 1.5], [sx, 2.05, 0.3]])}" fill="#12A35E"/>`);
  add(`<path d="${poly([[sx, 0.62, 0.3], [sx, 0.62, 2.6], [sx, 1.0, 2.3], [sx, 1.25, 0.3]])}" fill="#C21E2B"/>`);
  add(`<path d="${side(0.62, 3.98, 0.3, 160)}" fill="#000" fill-opacity=".12"/>`);

  // The rounded corner between the face and the side.
  {
    const fx = W / 2 * (84 - 50) / 34, z0 = 0.05, band = (y0, y1, fill) =>
      add(`<path d="${poly([[fx, y0, z0 + (y0 - BOT) * 0.1], [sx, y0, 0.45], [sx, y1, 0.45], [fx, y1, z0 + (y1 - BOT) * 0.1]])}" fill="${fill}"/>`);
    band(0.4, 3.9, '#C9CFCC');
    band(2.02, 3.9, '#0E8A4F');
    band(0.4, 1.13, '#A81A26');
    band(0.4, 3.9, '#000000" fill-opacity=".08');
  }
  // The front.
  add(`<g clip-path="url(#front)">
    <path d="${fpoly(body, 14)}" fill="#F6F7F4"/>
    <path d="${fpoly('M0,0 H100 V62 Q93,49 80,46.5 H20 Q7,49 0,62 Z', 12)}" fill="url(#hood)"/>
    <path d="${fpoly('M0,69.5 Q50,77.5 100,69.5 V100 H0 Z', 12)}" fill="url(#red)"/>
    <path d="${fpoly(body, 14)}" fill="url(#light)"/>
    <path d="${fpoly('M24,10 Q50,6.5 76,10 L74,13 Q50,10.5 26,13 Z', 10)}" fill="#FFFFFF" fill-opacity=".3"/>
  </g>
  <path d="${fpoly(body, 14)}" fill="none" stroke="#062A22" stroke-opacity=".35" stroke-width=".5"/>
  <path d="${fpoly('M27,17 H73 Q77,17 77,21 L76.2,40 Q76,44 72,44 H28 Q24,44 23.8,40 L23,21 Q23,17 27,17 Z', 8)}" fill="url(#glass)"/>
  <path d="${fpoly('M37,20.3 H63 V25.3 H37 Z')}" fill="#120D05"/>
  <path d="${fpoly('M39.5,21.8 H60.5 V23.8 H39.5 Z')}" fill="#FFB22E"/>
  <path d="${fpoly('M31,17 H45 L34,44 H26 Z')}" fill="#FFFFFF" fill-opacity=".1"/>
  <path d="${fpoly('M0,78 H100 V86 H0 Z')}" fill="#000" fill-opacity=".0"/>`);
  for (const [cx, r] of [[29, 4.2], [71, 4.2]]) {
    const c = P(fromFace([cx, 58]));
    add(`<circle cx="${f2(c[0])}" cy="${f2(c[1])}" r="${f2(r * 2.4 * 0.45)}" fill="url(#glow)"/>`);
    add(`<path d="${fcirc(cx, 58, r)}" fill="url(#lamp)" stroke="#AEB7B2" stroke-width=".3"/>`);
  }
  for (const cx of [37.6, 62.4]) add(`<path d="${fcirc(cx, 59.2, 2.3)}" fill="#E4E8E5" stroke="#9EA8A2" stroke-width=".3"/>`);
  // Underframe, coupler.
  add(`<path d="${poly([[-1.3, 0.12, 0.05], [1.3, 0.12, 0.05], [1.3, 0.4, 0.05], [-1.3, 0.4, 0.05]])}" fill="#161C1F"/>`);
  add(`<path d="${poly([[-0.35, 0.05, -0.1], [0.35, 0.05, -0.1], [0.35, 0.4, -0.1], [-0.35, 0.4, -0.1]])}" fill="#2A3135"/>`);

  // Platform doors in front of us, nearest last.
  for (let z = 150.3; z >= 2.5; z -= 3.7) {
    const box = (x0, x1, y0, y1, z0, z1) => [
      poly([[x1, y0, z0], [x1, y0, z1], [x1, y1, z1], [x1, y1, z0]]),
      poly([[x0, y1, z0], [x1, y1, z0], [x1, y1, z1], [x0, y1, z1]]),
      poly([[x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0]]),
    ];
    const [faceS, top, end] = box(1.95, 2.3, 1.1, 2.55, z, z + 2.3);
    add(`<path d="${faceS}" fill="#C4CDCF"/><path d="${top}" fill="#F1F4F3"/><path d="${end}" fill="#8C979A"/><path d="${faceS}" fill="none" stroke="#6F7B7E" stroke-width=".15"/>`);
  }

  // A soft vignette for depth.
  add(`<radialGradient id="vig" cx=".45" cy=".5" r=".75"><stop offset=".6" stop-color="#000" stop-opacity="0"/><stop offset="1" stop-color="#000" stop-opacity=".28"/></radialGradient>
  <rect width="108" height="108" fill="url(#vig)"/>`);
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 108">${out.join('\n')}</svg>`;
}

module.exports = { scene };
