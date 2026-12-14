// Dusk and night for the map's own colours: every colour in the style is
// moved towards a night version of itself, by [k] from 0 (day) to 1 (dark).
// Streets keep a warm, lamp-lit tone; text turns light on dark halos.

const PROPS = [
  'background-color',
  'fill-color',
  'fill-outline-color',
  'line-color',
  'fill-extrusion-color',
  'text-color',
  'text-halo-color',
  'icon-color',
  'circle-color',
];

export function parseColor(s) {
  if (typeof s !== 'string') return null;
  s = s.trim();
  let m;
  if ((m = /^#([0-9a-f]{3,8})$/i.exec(s))) {
    let h = m[1];
    if (h.length === 3 || h.length === 4) h = [...h].map((c) => c + c).join('');
    if (h.length !== 6 && h.length !== 8) return null;
    const n = (i) => parseInt(h.slice(i, i + 2), 16) / 255;
    return [n(0), n(2), n(4), h.length === 8 ? n(6) : 1];
  }
  if ((m = /^(rgba?|hsla?)\(([^)]*)\)$/i.exec(s))) {
    const p = m[2].split(/[\s,/]+/).filter(Boolean).map(parseFloat);
    if (p.length < 3 || p.some(Number.isNaN)) return null;
    const a = p.length > 3 ? p[3] : 1;
    if (m[1][0].toLowerCase() === 'r') return [p[0] / 255, p[1] / 255, p[2] / 255, a];
    return [...hslToRgb(p[0] / 360, p[1] / 100, p[2] / 100), a];
  }
  const named = { white: [1, 1, 1, 1], black: [0, 0, 0, 1], transparent: [0, 0, 0, 0] };
  return named[s.toLowerCase()] ?? null;
}

function hslToRgb(h, s, l) {
  h = ((h % 1) + 1) % 1;
  if (s === 0) return [l, l, l];
  const q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q;
  const f = (t) => {
    t = ((t % 1) + 1) % 1;
    if (t < 1 / 6) return p + (q - p) * 6 * t;
    if (t < 1 / 2) return q;
    if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6;
    return p;
  };
  return [f(h + 1 / 3), f(h), f(h - 1 / 3)];
}

function rgbToHsl([r, g, b]) {
  const max = Math.max(r, g, b), min = Math.min(r, g, b), l = (max + min) / 2;
  if (max === min) return [0, 0, l];
  const d = max - min;
  const s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
  let h;
  if (max === r) h = (g - b) / d + (g < b ? 6 : 0);
  else if (max === g) h = (b - r) / d + 2;
  else h = (r - g) / d + 4;
  return [h / 6, s, l];
}

/** The night version of colour [c] in a layer of kind [role]. */
function nightOf(c, role) {
  const [h, s, l] = rgbToHsl(c);
  let H = 0.6, S, L;
  switch (role) {
    case 'text':
      H = h;
      S = s * 0.35;
      L = l < 0.5 ? 0.9 - 0.45 * l : l;
      break;
    case 'halo':
      S = 0.3;
      L = 0.05 + 0.05 * l;
      break;
    case 'road':
      H = 0.1;
      S = 0.12;
      L = 0.15 + 0.15 * l;
      break;
    case 'casing':
      S = 0.2;
      L = 0.05 + 0.05 * l;
      break;
    case 'building':
      S = 0.14;
      L = 0.15 + 0.07 * l;
      break;
    case 'water':
      H = 0.58;
      S = 0.45;
      L = 0.07 + 0.05 * l;
      break;
    default:
      H = 0.6;
      S = 0.16 + 0.08 * s;
      L = 0.06 + 0.07 * l;
  }
  return [...hslToRgb(H, S, L), c[3]];
}

function roleOf(layer, prop) {
  if (prop === 'text-color' || prop === 'icon-color') return 'text';
  if (prop === 'text-halo-color') return 'halo';
  if (layer.type === 'fill-extrusion' || /building/.test(layer.id)) return 'building';
  if (/water/.test(layer.id)) return 'water';
  if (layer.type === 'line' && /highway|road|bridge|tunnel/.test(layer.id)) return /casing/.test(layer.id) ? 'casing' : 'road';
  return 'other';
}

export const css = ([r, g, b, a]) => `rgba(${Math.round(r * 255)},${Math.round(g * 255)},${Math.round(b * 255)},${+a.toFixed(3)})`;
export const mix = (a, b, k) => a.map((v, i) => v + (b[i] - v) * k);

// Every colour inside a value, plain or an expression, passed through [f].
function mapColors(v, f) {
  if (typeof v === 'string') {
    const c = parseColor(v);
    return c ? f(c) : v;
  }
  if (Array.isArray(v)) return v.map((x, i) => (i === 0 && typeof x === 'string' ? x : mapColors(x, f)));
  if (v && typeof v === 'object') {
    const o = {};
    for (const key of Object.keys(v)) o[key] = mapColors(v[key], f);
    return o;
  }
  return v;
}

/**
 * Remembers the style's day colours (call after the style has loaded and
 * been adjusted), and returns tint(k), which moves them towards night.
 */
export function nightTint(map, skip = /^line6/) {
  const day = [];
  for (const l of map.getStyle().layers) {
    if (skip.test(l.id)) continue;
    for (const p of PROPS) {
      let v;
      try {
        v = map.getPaintProperty(l.id, p);
      } catch (_) {
        continue;
      }
      if (v !== undefined) day.push({ id: l.id, prop: p, value: v, role: roleOf(l, p) });
    }
  }
  let last = -1;
  return (k) => {
    if (Math.abs(k - last) < 0.015) return;
    last = k;
    for (const d of day) {
      const v = k === 0 ? d.value : mapColors(d.value, (c) => css(mix(c, nightOf(c, d.role), k)));
      try {
        map.setPaintProperty(d.id, d.prop, v, { validate: false });
      } catch (_) {}
    }
  };
}
