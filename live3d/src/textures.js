// Every surface's look, painted on canvases: our own artwork, no photos or
// logos. Colour maps are sRGB; "pbr" maps carry roughness in green and
// metalness in blue, the way three.js reads them.

import * as THREE from 'three';
import { DOORS_CAB, DOORS_MID, CAR } from './consts.js';

const GREEN = '#0B7A45';
const RED = '#D3343B';

function canvas(w, h) {
  const c = document.createElement('canvas');
  c.width = w;
  c.height = h;
  return [c, c.getContext('2d')];
}

let maxAniso = 4;
export function setMaxAnisotropy(n) {
  maxAniso = Math.min(8, n);
}

function texture(c, { srgb = true, repeat = false } = {}) {
  const t = new THREE.CanvasTexture(c);
  if (srgb) t.colorSpace = THREE.SRGBColorSpace;
  if (repeat) t.wrapS = t.wrapT = THREE.RepeatWrapping;
  t.anisotropy = maxAniso;
  return t;
}

const pbr = (rough, metal) => `rgb(0,${Math.round(rough * 255)},${Math.round(metal * 255)})`;

// A small seeded random, so the textures look the same every time.
function rng(seed) {
  return () => {
    seed |= 0;
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function speckle(g, w, h, n, seed, dark = 0.06, light = 0.05) {
  const r = rng(seed);
  for (let i = 0; i < n; i++) {
    const v = r();
    g.fillStyle = v < 0.5 ? `rgba(0,0,0,${dark * r()})` : `rgba(255,255,255,${light * r()})`;
    const s = 1 + Math.floor(r() * 2);
    g.fillRect(Math.floor(r() * w), Math.floor(r() * h), s, s);
  }
}

function roundRect(g, x, y, w, h, r) {
  g.beginPath();
  g.roundRect(x, y, w, h, r);
}

// ------------------------------------------------------------------ the car

const ZB = 0.98, ZS = 3.22, ZR = 3.72;

function glass(g, x0, y0, x1, y1, r) {
  const grad = g.createLinearGradient(0, y0, 0, y1);
  grad.addColorStop(0, '#5d7484');
  grad.addColorStop(0.35, '#2a3b47');
  grad.addColorStop(1, '#141c23');
  g.fillStyle = '#1a1f24';
  roundRect(g, x0 - 2, y0 - 2, x1 - x0 + 4, y1 - y0 + 4, r + 2);
  g.fill();
  g.fillStyle = grad;
  roundRect(g, x0, y0, x1 - x0, y1 - y0, r);
  g.fill();
  // A soft streak of sky reflected in the glass.
  g.save();
  roundRect(g, x0, y0, x1 - x0, y1 - y0, r);
  g.clip();
  g.fillStyle = 'rgba(255,255,255,0.10)';
  g.beginPath();
  g.moveTo(x0 + (x1 - x0) * 0.15, y1);
  g.lineTo(x0 + (x1 - x0) * 0.55, y0);
  g.lineTo(x0 + (x1 - x0) * 0.75, y0);
  g.lineTo(x0 + (x1 - x0) * 0.35, y1);
  g.fill();
  g.restore();
}

// Through a window at night: bright ceiling lights, then passengers' heads
// and seat backs in shadow below.
function interior(g, x0, y0, x1, y1, k) {
  g.save();
  g.beginPath();
  g.rect(x0, y0, x1 - x0, y1 - y0);
  g.clip();
  const grad = g.createLinearGradient(0, y0, 0, y1);
  grad.addColorStop(0, `rgba(255,246,222,${k})`);
  grad.addColorStop(0.18, `rgba(255,238,205,${k})`);
  grad.addColorStop(0.6, `rgba(214,196,160,${k * 0.85})`);
  grad.addColorStop(1, `rgba(120,104,82,${k * 0.6})`);
  g.fillStyle = grad;
  g.fillRect(x0, y0, x1 - x0, y1 - y0);
  // Grab poles and people, dark against the light.
  const r = rng(Math.round(x0 * 7 + y0));
  g.fillStyle = `rgba(0,0,0,${0.55 * k})`;
  for (let x = x0 + 6 + r() * 20; x < x1 - 6; x += 18 + r() * 30) {
    const w = 7 + r() * 6, top = y0 + (y1 - y0) * (0.38 + r() * 0.12);
    g.beginPath();
    g.ellipse(x, top, w * 0.45, w * 0.55, 0, 0, Math.PI * 2);
    g.fill();
    g.fillRect(x - w * 0.6, top + w * 0.45, w * 1.2, y1 - top);
  }
  g.restore();
}

/** One side of a car, nose (+x) at the right; v from the body's foot to the top of the side. */
export function carSide(cab) {
  const W = 2048, Hh = 256, L = CAR.L;
  const [c, g] = canvas(W, Hh);
  const [m, gm] = canvas(W, Hh);
  const [e, ge] = canvas(W, Hh);
  ge.fillStyle = '#000';
  ge.fillRect(0, 0, W, Hh);
  const X = (x) => ((x + L / 2) / L) * W;
  const Y = (z) => ((ZS - z) / (ZS - ZB)) * Hh;
  const lit = (x0, y0, x1, y1, k) => interior(ge, x0, y0, x1, y1, k);

  const body = g.createLinearGradient(0, 0, 0, Hh);
  body.addColorStop(0, '#cfd5da');
  body.addColorStop(0.4, '#eef1f3');
  body.addColorStop(0.75, '#dfe3e7');
  body.addColorStop(1, '#aab2b9');
  g.fillStyle = body;
  g.fillRect(0, 0, W, Hh);
  gm.fillStyle = pbr(0.3, 0.85);
  gm.fillRect(0, 0, W, Hh);
  // Faint stainless panel seams.
  g.fillStyle = 'rgba(80,90,100,0.10)';
  for (let x = -L / 2 + 0.5; x < L / 2; x += 1.1) g.fillRect(X(x), 0, 1, Hh);

  const doors = cab ? DOORS_CAB : DOORS_MID;
  // Windows between the doors, in panes of up to 1.6 m.
  const edges = [-L / 2 + 0.55];
  for (const d of doors) edges.push(d - 0.8, d + 0.8);
  edges.push(cab ? L / 2 - 2.55 : L / 2 - 0.55);
  for (let i = 0; i + 1 < edges.length; i += 2) {
    const a = edges[i], b = edges[i + 1];
    const panes = Math.max(1, Math.round((b - a) / 1.6));
    const w = (b - a) / panes;
    for (let p = 0; p < panes; p++) {
      const x0 = X(a + p * w + 0.06), x1 = X(a + (p + 1) * w - 0.06);
      glass(g, x0, Y(2.86), x1, Y(1.96), 6);
      lit(x0, Y(2.86), x1, Y(1.96), 1);
      gm.fillStyle = pbr(0.06, 0);
      gm.fillRect(x0, Y(2.86), x1 - x0, Y(1.96) - Y(2.86));
    }
  }
  if (cab) {
    // The driver's side window.
    glass(g, X(L / 2 - 2.3), Y(2.9), X(L / 2 - 1.05), Y(1.98), 8);
    lit(X(L / 2 - 2.3), Y(2.9), X(L / 2 - 1.05), Y(1.98), 0.22);
    gm.fillStyle = pbr(0.06, 0);
    gm.fillRect(X(L / 2 - 2.3), Y(2.9), X(L / 2 - 1.05) - X(L / 2 - 2.3), Y(1.98) - Y(2.9));
  }
  for (const d of doors) {
    const x0 = X(d - 0.66), x1 = X(d + 0.66);
    g.fillStyle = '#d6dbdf';
    g.fillRect(x0, Y(2.99), x1 - x0, Y(1.13) - Y(2.99));
    g.strokeStyle = '#59636b';
    g.lineWidth = 2;
    g.strokeRect(x0, Y(2.99), x1 - x0, Y(1.13) - Y(2.99));
    g.fillStyle = '#7b858d';
    g.fillRect(X(d) - 1, Y(2.99), 2, Y(1.13) - Y(2.99));
    glass(g, X(d - 0.56), Y(2.8), X(d - 0.12), Y(2.05), 5);
    glass(g, X(d + 0.12), Y(2.8), X(d + 0.56), Y(2.05), 5);
    lit(X(d - 0.56), Y(2.8), X(d - 0.12), Y(2.05), 0.9);
    lit(X(d + 0.12), Y(2.8), X(d + 0.56), Y(2.05), 0.9);
    gm.fillStyle = pbr(0.06, 0);
    gm.fillRect(X(d - 0.56), Y(2.8), X(d - 0.12) - X(d - 0.56), Y(2.05) - Y(2.8));
    gm.fillRect(X(d + 0.12), Y(2.8), X(d + 0.56) - X(d + 0.12), Y(2.05) - Y(2.8));
  }
  // The red and green band, doors included.
  g.fillStyle = GREEN;
  g.fillRect(0, Y(1.85), W, Y(1.6) - Y(1.85));
  g.fillStyle = RED;
  g.fillRect(0, Y(1.92), W, Y(1.85) - Y(1.92));
  gm.fillStyle = pbr(0.45, 0.15);
  gm.fillRect(0, Y(1.92), W, Y(1.6) - Y(1.92));
  // A thin green line along the top.
  g.fillStyle = GREEN;
  g.fillRect(0, Y(3.12), W, Y(3.04) - Y(3.12));
  return { map: texture(c), pbr: texture(m, { srgb: false }), glow: texture(e) };
}

/** The cab's face: u across the car (its left at the right), v up from the foot. */
export function carFront() {
  const S = 512;
  const [c, g] = canvas(S, S);
  const [m, gm] = canvas(S, S);
  const X = (y) => ((y + 1.5) / 3) * S;
  const Y = (z) => ((ZR - z) / (ZR - ZB)) * S;
  const body = g.createLinearGradient(0, 0, S, 0);
  body.addColorStop(0, '#c3c9ce');
  body.addColorStop(0.5, '#eef1f3');
  body.addColorStop(1, '#c3c9ce');
  g.fillStyle = body;
  g.fillRect(0, 0, S, S);
  gm.fillStyle = pbr(0.28, 0.85);
  gm.fillRect(0, 0, S, S);
  const [e, ge] = canvas(S, S);
  ge.fillStyle = '#000';
  ge.fillRect(0, 0, S, S);
  // Skirt and coupler.
  g.fillStyle = '#2b3136';
  g.fillRect(0, Y(1.28), S, S - Y(1.28));
  gm.fillStyle = pbr(0.6, 0.3);
  gm.fillRect(0, Y(1.28), S, S - Y(1.28));
  // A black mask round the windscreen, then the glass.
  g.fillStyle = '#15191d';
  roundRect(g, X(-1.32), Y(3.5), X(1.32) - X(-1.32), Y(1.98) - Y(3.5), 36);
  g.fill();
  glass(g, X(-1.14), Y(3.34), X(1.14), Y(2.12), 26);
  gm.fillStyle = pbr(0.05, 0);
  gm.fillRect(X(-1.32), Y(3.5), X(1.32) - X(-1.32), Y(1.98) - Y(3.5));
  // Destination display.
  g.fillStyle = '#0b0d0f';
  g.fillRect(X(-0.62), Y(3.3), X(0.62) - X(-0.62), Y(3.13) - Y(3.3));
  g.fillStyle = '#ffb547';
  g.font = `bold ${Math.round(Y(3.15) - Y(3.29))}px sans-serif`;
  g.textAlign = 'center';
  g.textBaseline = 'middle';
  g.fillText('MRT LINE 6', S / 2, (Y(3.3) + Y(3.13)) / 2 + 1);
  // The cab, dimly lit, then the display bright.
  ge.fillStyle = '#1a2129';
  roundRect(ge, X(-1.14), Y(3.34), X(1.14) - X(-1.14), Y(2.12) - Y(3.34), 26);
  ge.fill();
  ge.fillStyle = '#ffb547';
  ge.font = g.font;
  ge.textAlign = 'center';
  ge.textBaseline = 'middle';
  ge.fillText('MRT LINE 6', S / 2, (Y(3.3) + Y(3.13)) / 2 + 1);
  // The band, sweeping up beside the windscreen.
  g.fillStyle = GREEN;
  g.beginPath();
  g.moveTo(0, Y(1.85));
  g.lineTo(X(-1.32), Y(1.85));
  g.lineTo(X(-1.1), Y(1.6));
  g.lineTo(X(1.1), Y(1.6));
  g.lineTo(X(1.32), Y(1.85));
  g.lineTo(S, Y(1.85));
  g.lineTo(S, Y(1.6));
  g.lineTo(0, Y(1.6));
  g.fill();
  g.fillRect(0, Y(1.85), S, Y(1.6) - Y(1.85));
  g.fillStyle = RED;
  g.fillRect(0, Y(1.92), S, Y(1.85) - Y(1.92));
  // Lamp housings.
  g.fillStyle = '#1b2025';
  for (const y of [-0.95, 0.95]) {
    roundRect(g, X(y - 0.24), Y(1.58), X(0.48) - X(0), Y(1.36) - Y(1.58), 10);
    g.fill();
  }
  return { map: texture(c), pbr: texture(m, { srgb: false }), glow: texture(e) };
}

/** A sliding door leaf: u across, v up from the floor (1.13 m) to 2.98 m. */
export function doorLeaf() {
  const W = 64, Hh = 256;
  const [c, g] = canvas(W, Hh);
  const Y = (z) => ((2.98 - z) / 1.85) * Hh;
  g.fillStyle = '#dfe3e7';
  g.fillRect(0, 0, W, Hh);
  g.strokeStyle = '#59636b';
  g.lineWidth = 3;
  g.strokeRect(1, 1, W - 2, Hh - 2);
  glass(g, 8, Y(2.8), W - 8, Y(2.05), 4);
  g.fillStyle = GREEN;
  g.fillRect(0, Y(1.85), W, Y(1.6) - Y(1.85));
  g.fillStyle = RED;
  g.fillRect(0, Y(1.92), W, Y(1.85) - Y(1.92));
  return texture(c);
}

/** What shows through an open door: the lit inside of the car. */
export function doorway() {
  const [c, g] = canvas(64, 128);
  const grad = g.createLinearGradient(0, 0, 0, 128);
  grad.addColorStop(0, '#f4f6f2');
  grad.addColorStop(0.75, '#b9c2bf');
  grad.addColorStop(0.76, '#55605d');
  grad.addColorStop(1, '#3d4644');
  g.fillStyle = grad;
  g.fillRect(0, 0, 64, 128);
  g.fillStyle = '#e8b93a'; // a grab pole
  g.fillRect(30, 0, 4, 98);
  return texture(c);
}

// ----------------------------------------------------------- the structure

/** Weathered concrete, repeating. */
export function concrete(base = '#c4c1b9', seed = 7) {
  const [c, g] = canvas(256, 256);
  g.fillStyle = base;
  g.fillRect(0, 0, 256, 256);
  speckle(g, 256, 256, 9000, seed, 0.08, 0.06);
  // Faint formwork lines.
  g.fillStyle = 'rgba(0,0,0,0.05)';
  g.fillRect(0, 127, 256, 2);
  g.fillRect(127, 0, 2, 256);
  return texture(c, { repeat: true });
}

/** The track bed, one sleeper (0.6 m) along and the whole slab (2.6 m) across. */
export function trackSlab() {
  const [c, g] = canvas(128, 256);
  g.fillStyle = '#a9a69f';
  g.fillRect(0, 0, 128, 256);
  speckle(g, 128, 256, 2500, 3, 0.1, 0.05);
  // A concrete sleeper block under both rails, then the fastening plates.
  g.fillStyle = '#c9c6be';
  g.fillRect(36, 256 * 0.17, 56, 256 * 0.66);
  g.fillStyle = 'rgba(0,0,0,0.18)';
  g.fillRect(36, 256 * 0.17, 56, 3);
  g.fillStyle = '#3a3e42';
  for (const v of [0.5 - 0.289, 0.5 + 0.289]) {
    g.fillRect(44, 256 * (1 - v) - 18, 40, 36);
    g.fillStyle = '#6a7076';
    g.fillRect(52, 256 * (1 - v) - 22, 6, 8);
    g.fillRect(70, 256 * (1 - v) + 14, 6, 8);
    g.fillStyle = '#3a3e42';
  }
  return texture(c, { repeat: true });
}

/** Platform tiles: 2.4 m along, the platform's 4.88 m across; the edge at the bottom. */
export function platformTop() {
  const [c, g] = canvas(256, 512);
  const Y = (v) => (1 - v) * 512;
  g.fillStyle = '#e6e7e3';
  g.fillRect(0, 0, 256, 512);
  speckle(g, 256, 512, 3000, 11, 0.05, 0.05);
  g.fillStyle = 'rgba(0,0,0,0.08)';
  for (let x = 0; x < 256; x += 64) g.fillRect(x, 0, 1, 512);
  for (let y = 0; y < 512; y += 63) g.fillRect(0, y, 256, 1);
  // Track side of the screen doors: darker granite.
  g.fillStyle = '#9da19f';
  g.fillRect(0, Y(0.05), 256, 512 - Y(0.05));
  // The yellow tactile strip.
  g.fillStyle = '#f0c12e';
  g.fillRect(0, Y(0.19), 256, Y(0.11) - Y(0.19));
  g.fillStyle = 'rgba(0,0,0,0.12)';
  for (let x = 4; x < 256; x += 12) for (let y = Y(0.19) + 4; y < Y(0.11) - 2; y += 12) g.fillRect(x, y, 4, 4);
  return texture(c, { repeat: true });
}

/** Standing-seam metal roof, one seam every 0.6 m. */
export function roofMetal() {
  const [c, g] = canvas(32, 32);
  g.fillStyle = '#d7dbde';
  g.fillRect(0, 0, 32, 32);
  g.fillStyle = '#9aa1a7';
  g.fillRect(0, 0, 2, 32);
  g.fillStyle = '#f3f5f6';
  g.fillRect(2, 0, 1, 32);
  return texture(c, { repeat: true });
}

/** Concourse wall: glass between mullions, 3 m wide bays, the full 4.4 m high. */
export function facade() {
  const [c, g] = canvas(128, 192);
  const [m, gm] = canvas(128, 192);
  const grad = g.createLinearGradient(0, 0, 0, 192);
  grad.addColorStop(0, '#8fb0c0');
  grad.addColorStop(0.5, '#47697b');
  grad.addColorStop(1, '#2b4352');
  g.fillStyle = grad;
  g.fillRect(0, 0, 128, 192);
  gm.fillStyle = pbr(0.08, 0.2);
  gm.fillRect(0, 0, 128, 192);
  // At night the concourse shines through its glass.
  const [e, ge] = canvas(128, 192);
  const warm = ge.createLinearGradient(0, 26, 0, 176);
  warm.addColorStop(0, '#fff1d4');
  warm.addColorStop(0.5, '#f2dcb4');
  warm.addColorStop(1, '#a8916c');
  ge.fillStyle = warm;
  ge.fillRect(0, 0, 128, 192);
  ge.fillStyle = '#000';
  ge.fillRect(0, 0, 128, 26);
  ge.fillRect(0, 0, 5, 192);
  ge.fillRect(0, 104, 128, 4);
  for (let y = 30; y < 60; y += 6) ge.fillRect(0, y, 128, 2);
  ge.fillRect(0, 176, 128, 16);
  g.fillStyle = '#e4e8eb';
  g.fillRect(0, 0, 128, 26); // fascia
  g.fillRect(0, 0, 5, 192); // mullion
  g.fillRect(0, 104, 128, 4); // transom
  g.fillStyle = '#c6ccd1';
  for (let y = 30; y < 60; y += 6) g.fillRect(0, y, 128, 2); // louvres
  g.fillStyle = '#9ea5ab';
  g.fillRect(0, 176, 128, 16); // plinth
  gm.fillStyle = pbr(0.5, 0.5);
  gm.fillRect(0, 0, 128, 26);
  gm.fillRect(0, 0, 5, 192);
  gm.fillRect(0, 176, 128, 16);
  return {
    map: texture(c, { repeat: true }),
    pbr: texture(m, { srgb: false, repeat: true }),
    glow: texture(e, { repeat: true }),
  };
}

/** The station's name on its side. */
export function sign(name) {
  const [c, g] = canvas(1024, 128);
  g.fillStyle = '#0f5c4d';
  roundRect(g, 0, 0, 1024, 128, 18);
  g.fill();
  g.fillStyle = '#ffffff';
  g.textAlign = 'center';
  g.textBaseline = 'middle';
  let size = 80;
  g.font = `bold ${size}px sans-serif`;
  while (g.measureText(name).width > 940 && size > 30) g.font = `bold ${(size -= 4)}px sans-serif`;
  g.fillText(name, 512, 68);
  return texture(c);
}

/** A platform screen door leaf: a steel frame round tinted glass. */
export function screenDoor() {
  const [c, g] = canvas(64, 128);
  g.clearRect(0, 0, 64, 128);
  g.fillStyle = 'rgba(175,215,228,0.38)';
  g.fillRect(0, 0, 64, 128);
  g.fillStyle = '#aeb6bc';
  g.fillRect(0, 0, 64, 7);
  g.fillRect(0, 0, 4, 128);
  g.fillRect(60, 0, 4, 128);
  g.fillRect(0, 121, 64, 7);
  g.fillStyle = '#e04b3a'; // a red "mind the door" stripe
  g.fillRect(4, 58, 56, 5);
  return texture(c);
}

// ------------------------------------------------------------------ lights

/** A soft round glow, for lamps seen head on. */
export function halo() {
  const [c, g] = canvas(64, 64);
  const grad = g.createRadialGradient(32, 32, 0, 32, 32, 32);
  grad.addColorStop(0, 'rgba(255,255,255,1)');
  grad.addColorStop(0.18, 'rgba(255,255,255,0.55)');
  grad.addColorStop(0.5, 'rgba(255,255,255,0.12)');
  grad.addColorStop(1, 'rgba(255,255,255,0)');
  g.fillStyle = grad;
  g.fillRect(0, 0, 64, 64);
  return texture(c);
}

/** Headlights on the track ahead: bright near the train, fading away; u along, v across. */
export function beam() {
  const [c, g] = canvas(256, 64);
  const img = g.createImageData(256, 64);
  for (let x = 0; x < 256; x++) {
    const u = x / 255;
    const along = Math.pow(1 - u, 1.6) * Math.min(1, u * 12);
    for (let y = 0; y < 64; y++) {
      const v = (y / 63) * 2 - 1;
      const spread = 0.35 + 0.65 * u; // wider further out
      const across = Math.exp(-Math.pow(v / spread, 2) * 2.2);
      const a = along * across;
      const i = (y * 256 + x) * 4;
      img.data[i] = 255;
      img.data[i + 1] = 240;
      img.data[i + 2] = 205;
      img.data[i + 3] = Math.round(a * 255);
    }
  }
  g.putImageData(img, 0, 0);
  return texture(c);
}
