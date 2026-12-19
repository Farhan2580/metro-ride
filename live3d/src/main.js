// Live in 3D: Line 6 over the real city. Streets and buildings come from
// OpenStreetMap through OpenFreeMap tiles (no key), drawn by MapLibre GL JS;
// the line, its stations and its trains are three.js models drawn into the
// same picture. Trains are where the timetable says, not live positions.
//
// The app talks to this page through window.Live (init, clock, setStation,
// setFollow, sound, pause) and hears back through the Sathi channel. The
// trains are heard as well as seen (sound.js), except from the cab.

import * as THREE from 'three';
import { Track } from './track.js';
import { Schedule } from './schedule.js';
import { sunAt, sunVector } from './sun.js';
import { buildLine, materials } from './line.js';
import { Fleet } from './fleet.js';
import { setMaxAnisotropy } from './textures.js';
import { H } from './consts.js';
import { nightTint, parseColor, mix, css } from './night.js';
import { earPoint } from './soundlogic.js';
import { createSound } from './sound.js';
import { tuneScene, setShadows } from './tune.js';
import { frameLoop } from './loop.js';

const maplibregl = window.maplibregl;
const STYLE = 'https://tiles.openfreemap.org/styles/liberty';
const DHAKA = [90.3865, 23.7985];

const post = (msg) => {
  try {
    window.Sathi?.postMessage(JSON.stringify(msg));
  } catch (_) {}
};
window.addEventListener('error', (e) => post({ type: 'error', msg: `${e.message} @${e.lineno}` }));

const state = {
  data: null,
  track: null,
  at: [],
  mine: 0,
  follow: false,
  paused: false,
  reduced: false,
  closed: false,
  schedule: null,
  clock: { minute: 0, at: 0 },
  scene: null,
  ready: false,
  sound: null,
  soundOn: false,
};

// ------------------------------------------------------------------ map

const map = new maplibregl.Map({
  container: 'map',
  style: STYLE,
  center: DHAKA,
  zoom: 12.2,
  pitch: 0,
  maxPitch: 80,
  antialias: true,
  pixelRatio: Math.min(window.devicePixelRatio || 1, 2),
  attributionControl: false,
  fadeDuration: 150,
});
map.addControl(new maplibregl.AttributionControl({ compact: true }), 'top-right');
// The credits fold into their (i) button; a tap opens them.
const foldCredits = () =>
  document.querySelectorAll('.maplibregl-compact-show').forEach((e) => e.classList.remove('maplibregl-compact-show'));
let styleLoaded = false;
map.on('load', () => {
  styleLoaded = true;
  foldCredits();
  setTimeout(foldCredits, 50);
  tryStart();
});

// Local metres (x east, y north, z up) around the middle of the line, in
// the map's own Mercator units, so the models sit exactly on its streets.
let origin, unit, modelMatrix;
function setOrigin(lng, lat) {
  origin = maplibregl.MercatorCoordinate.fromLngLat([lng, lat], 0);
  unit = origin.meterInMercatorCoordinateUnits();
  modelMatrix = new THREE.Matrix4().makeTranslation(origin.x, origin.y, 0).scale(new THREE.Vector3(unit, -unit, unit));
}
const toLocal = (lng, lat) => {
  const m = maplibregl.MercatorCoordinate.fromLngLat([lng, lat], 0);
  return [(m.x - origin.x) / unit, -(m.y - origin.y) / unit];
};
const toLngLat = (x, y) => new maplibregl.MercatorCoordinate(origin.x + x * unit, origin.y - y * unit, 0).toLngLat();

// ------------------------------------------------------------------ scene

function buildScene() {
  const d = state.data;
  const mid = d.stations[Math.floor(d.stations.length / 2)];
  setOrigin(mid.lon, mid.lat);
  const track = new Track(d.track.map(([lat, lon]) => toLocal(lon, lat)));
  const at = d.stations.map((s) => track.project(...toLocal(s.lon, s.lat)));
  state.track = track;
  state.at = at;

  const scene = new THREE.Scene();
  const sky = new THREE.HemisphereLight(0xe2ecf7, 0x8d877d, 1.1);
  sky.position.set(0, 0, 1);
  scene.add(sky);
  const sun = new THREE.DirectionalLight(0xfff3df, 2.4);
  sun.castShadow = true;
  sun.shadow.mapSize.set(2048, 2048);
  sun.shadow.bias = -0.0004;
  sun.shadow.normalBias = 0.04;
  scene.add(sun, sun.target);
  // The shadows the line casts on the street.
  const ground = new THREE.Mesh(
    new THREE.PlaneGeometry(1, 1),
    new THREE.ShadowMaterial({ opacity: 0.26, depthWrite: false }),
  );
  ground.receiveShadow = true;
  ground.position.z = 0.05;
  ground.renderOrder = -1;
  scene.add(ground);

  const M = materials();
  const line = buildLine(track, at, d.stations.map((s) => s.name), M);
  scene.add(line.group);
  const fleet = new Fleet(track, at);
  scene.add(...fleet.meshes);
  // Drawn without a shader lookup on any frame (see tune.js).
  const shared = tuneScene(scene);
  if (shared.length && q.has('dev')) console.warn(`${shared.length} materials are shared by instanced and single meshes`);
  state.scene = { scene, sun, sky, ground, line, fleet, camera: new THREE.PerspectiveCamera() };
  state.scene.camera.matrixAutoUpdate = false;
  state.scene.camera.matrixWorldAutoUpdate = false;
}

let renderer;
let compiled = false; // the line's shaders are built (see tryStart)

// What shiny surfaces reflect: open sky above a bright horizon and the
// street below (z is up here, as everywhere in this scene).
function skyEnvironment() {
  const env = new THREE.Scene();
  const geo = new THREE.SphereGeometry(100, 48, 24);
  const p = geo.getAttribute('position');
  const top = new THREE.Color(0x6fa8e0), horizon = new THREE.Color(0xf2f6f9), street = new THREE.Color(0x7d786f);
  const colours = [];
  for (let i = 0; i < p.count; i++) {
    const z = p.getY(i) / 100; // the sphere's poles become up and down below
    const c = z >= 0 ? horizon.clone().lerp(top, Math.pow(z, 0.6)) : horizon.clone().lerp(street, Math.min(1, -z * 4));
    colours.push(c.r * 1.3, c.g * 1.3, c.b * 1.3);
  }
  geo.setAttribute('color', new THREE.Float32BufferAttribute(colours, 3));
  geo.rotateX(Math.PI / 2);
  env.add(new THREE.Mesh(geo, new THREE.MeshBasicMaterial({ vertexColors: true, side: THREE.BackSide })));
  // A bright patch of sun, high in the south.
  const sun = new THREE.Mesh(new THREE.SphereGeometry(6, 16, 8), new THREE.MeshBasicMaterial({ color: new THREE.Color(12, 11, 9.5) }));
  sun.position.set(0, -60, 70);
  env.add(sun);
  return env;
}
const layer = {
  id: 'line6-3d',
  type: 'custom',
  renderingMode: '3d',
  onAdd(m, gl) {
    if (renderer) return;
    renderer = new THREE.WebGLRenderer({ canvas: m.getCanvas(), context: gl, antialias: true });
    renderer.autoClear = false;
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFShadowMap;
    renderer.toneMapping = THREE.NeutralToneMapping;
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    setMaxAnisotropy(renderer.capabilities.getMaxAnisotropy());
    const pmrem = new THREE.PMREMGenerator(renderer);
    state.scene.scene.environment = pmrem.fromScene(skyEnvironment(), 0.02).texture;
    state.scene.scene.environmentIntensity = 0.65;
  },
  render(gl, matrix) {
    const s = state.scene;
    if (!s || !renderer || !compiled) return;
    const M = new THREE.Matrix4().fromArray(matrix).multiply(modelMatrix);
    // Where the eye is, in local metres: the point M sends to infinity
    // straight ahead. Lighting and reflections need it.
    const h = new THREE.Vector4(0, 0, 1, 0).applyMatrix4(M.clone().invert());
    const eye = new THREE.Vector3(h.x / h.w, h.y / h.w, h.z / h.w);
    const cam = s.camera;
    cam.matrixWorld.makeTranslation(eye.x, eye.y, eye.z);
    cam.matrixWorldInverse.makeTranslation(-eye.x, -eye.y, -eye.z);
    cam.projectionMatrix.copy(M).multiply(cam.matrixWorld);
    cam.projectionMatrixInverse.copy(cam.projectionMatrix).invert();
    renderer.resetState();
    renderer.setViewport(0, 0, gl.drawingBufferWidth, gl.drawingBufferHeight);
    renderer.render(s.scene, cam);
  },
};

// Station names beside the line; yours larger.
function labels() {
  const f = state.data.stations.map((st, i) => {
    const fr = state.track.frame(state.at[i]);
    const p = state.track.offsetAt(state.at[i], 30);
    const ll = toLngLat(p[0], p[1]);
    return {
      type: 'Feature',
      properties: { name: st.name, mine: i === state.mine },
      geometry: { type: 'Point', coordinates: [ll.lng, ll.lat] },
    };
  });
  return { type: 'FeatureCollection', features: f };
}

function addLayers() {
  // A calmer city, so the line stands out: no shop and office icons, no flat
  // rail line under our viaduct, and lighter buildings.
  for (const l of map.getStyle().layers) {
    if (/^poi_|transit_rail|road_area_pattern/.test(l.id)) map.setLayoutProperty(l.id, 'visibility', 'none');
    // The canvas smooths edges itself, so a fill outlined in its own colour
    // needn't be drawn a second time just for its outline.
    else if (l.type === 'fill' && l.paint?.['fill-antialias'] == null && !l.paint?.['fill-outline-color'] && !l.paint?.['fill-pattern']) {
      map.setPaintProperty(l.id, 'fill-antialias', false);
    }
  }
  if (map.getLayer('building-3d')) {
    map.setPaintProperty('building-3d', 'fill-extrusion-color', 'hsl(36,16%,90%)');
    // Solid, so they're drawn in one pass, not a depth pass and then colour.
    map.setPaintProperty('building-3d', 'fill-extrusion-opacity', 1);
  }
  // Above the map's own labels, so street names don't print across the roofs.
  map.addLayer(layer);
  map.addSource('line6-names', { type: 'geojson', data: labels() });
  map.addLayer({
    id: 'line6-names',
    type: 'symbol',
    source: 'line6-names',
    layout: {
      'text-field': ['get', 'name'],
      'text-font': ['Noto Sans Bold'],
      'text-size': ['case', ['get', 'mine'], 16, 13],
      'text-anchor': 'left',
      'text-offset': [0.6, 0],
      'text-allow-overlap': false,
    },
    paint: { 'text-color': '#0f3d34', 'text-halo-color': '#ffffff', 'text-halo-width': 2 },
  });
}

// Day and night colours for the sky and our station names.
const DAY = { sky: '#bcd8ef', horizon: '#e4ebef', fog: '#dde4e8', text: '#0f3d34', halo: '#ffffff', light: '#ffffff' };
const NIGHT = { sky: '#0a1628', horizon: '#26354d', fog: '#162236', text: '#d6f3e8', halo: '#0b1512', light: '#9fb2d6' };
const between = (key, k) => css(mix(parseColor(DAY[key]), parseColor(NIGHT[key]), k));
function mapNight(k) {
  state.tint?.(k);
  // Past the furthest tiles the page shows through: the same haze.
  document.getElementById('map').style.background = between('fog', k);
  try {
    map.setPaintProperty('line6-names', 'text-color', between('text', k));
    map.setPaintProperty('line6-names', 'text-halo-color', between('halo', k));
    map.setSky({
      'sky-color': between('sky', k),
      'horizon-color': between('horizon', k),
      'fog-color': between('fog', k),
      'sky-horizon-blend': 0.6,
      // From the cab the city fades into Dhaka's haze well before the horizon.
      'horizon-fog-blend': cab.on ? 0.45 : 0.8,
      'fog-ground-blend': cab.on ? 0.35 : 0.9,
    });
  } catch (_) {}
}

// ------------------------------------------------------------------ camera

const deg = (r) => (r * 180) / Math.PI;
const bearingOf = (t) => deg(Math.atan2(t[0], t[1]));

// The map centres on a point on the street. To put something [h] metres up
// in the middle of the screen, centre on the street that far beyond it.
function lifted(x, y, h, bearing, pitch) {
  const b = (bearing * Math.PI) / 180, k = h * Math.tan((pitch * Math.PI) / 180);
  return toLngLat(x + Math.sin(b) * k, y + Math.cos(b) * k);
}

function home(i) {
  const f = state.track.frame(state.at[i]);
  const bearing = bearingOf(f.t) + 38, pitch = 64;
  const ll = lifted(f.p[0], f.p[1], 13, bearing, pitch);
  return { center: [ll.lng, ll.lat], zoom: 17.7, pitch, bearing };
}

function flyHome(first) {
  const target = home(state.mine);
  const dev = state.data.devCam;
  if (first && dev) {
    // Dev: along,right,zoom,pitch,turn from the station.
    const [ds, dr, zoom, pitch, turn] = dev;
    const s = state.at[state.mine] + ds, p = state.track.offsetAt(s, dr), ll = toLngLat(p[0], p[1]);
    map.jumpTo({ center: [ll.lng, ll.lat], zoom, pitch, bearing: bearingOf(state.track.dirAt(s)) + turn });
    return;
  }
  if (state.reduced) map.jumpTo(target);
  else map.flyTo({ ...target, duration: first ? 4200 : 1600, curve: 1.5, essential: true });
}

// Riding along with a train: ahead of it and to one side, looking back at
// its face as it comes, eased so it glides.
let chase = null;
let userUntil = 0;
for (const ev of ['dragstart', 'zoomstart', 'rotatestart', 'pitchstart']) {
  map.on(ev, (e) => {
    if (e.originalEvent) userUntil = performance.now() + 6000;
  });
}
function followCamera(target, dt) {
  if (!target || performance.now() < userUntil) {
    chase = null;
    return;
  }
  const want = { x: target.x, y: target.y, bearing: deg(Math.atan2(target.fx, target.fy)) + 150, zoom: 18.6, pitch: 62 };
  if (!chase) {
    const c = map.getCenter(), p = toLocal(c.lng, c.lat);
    chase = { x: p[0], y: p[1], bearing: map.getBearing(), zoom: map.getZoom(), pitch: map.getPitch() };
  }
  const k = state.reduced ? 1 : 1 - Math.exp(-dt * 2.2);
  chase.x += (want.x - chase.x) * k;
  chase.y += (want.y - chase.y) * k;
  let db = (((want.bearing - chase.bearing) % 360) + 540) % 360 - 180;
  chase.bearing += db * k;
  chase.zoom += (want.zoom - chase.zoom) * k;
  chase.pitch += (want.pitch - chase.pitch) * k;
  const ll = lifted(chase.x, chase.y, 13.5, chase.bearing, chase.pitch);
  map.jumpTo({ center: [ll.lng, ll.lat], bearing: chase.bearing, zoom: chase.zoom, pitch: chase.pitch });
}

// ------------------------------------------------------------------ cab

// Ride's view from the driver's seat of the train you're on. The app sends
// where the phone is (in stations from Uttara North), how fast it moves and
// which way. Between readings the train runs on at that speed, eased back
// towards each new reading so it never jumps. At a stop the train stands
// centred on its platform, which shows how far from the train's middle the
// phone rides (which car you're in); after that the train is placed by its
// middle, not by the phone.
const cab = { on: false, p: null, v: 0, pace: 1, south: true, at: 0, id: null, s: null, shift: 0, doors: 0, still: 0 };
const EYE_AHEAD = 59; // the driver's eyes, metres ahead of the train's middle
const EYE_UP = H.railTop + 2.75;
const LOOK = 140; // metres ahead the driver looks, along the track

const segOf = (p) => {
  const at = state.at, k = Math.max(0, Math.min(at.length - 2, Math.floor(p)));
  return [k, at[k + 1] - at[k]];
};
const sOf = (p) => {
  const [k, len] = segOf(p);
  return state.at[k] + (p - k) * len;
};
function nearestStation(s) {
  let best = 0;
  for (let i = 1; i < state.at.length; i++) if (Math.abs(state.at[i] - s) < Math.abs(state.at[best] - s)) best = i;
  return best;
}

function cabSetup() {
  cab.on = true;
  document.body.classList.add('cab');
  map.setMaxPitch(85);
  try {
    map.transform.fov = 62; // wider than a map's, as through a windscreen
  } catch (_) {}
  for (const h of ['dragPan', 'scrollZoom', 'boxZoom', 'dragRotate', 'keyboard', 'doubleClickZoom', 'touchZoomRotate', 'touchPitch']) {
    try {
      map[h].disable();
    } catch (_) {}
  }
  // Map labels stand up flat on the screen; from the cab they'd float in the
  // air. The ground a little darker, as a built-up city looks from above it.
  for (const l of map.getStyle().layers) {
    if (l.type === 'symbol') map.setLayoutProperty(l.id, 'visibility', 'none');
  }
  if (map.getLayer('background')) map.setPaintProperty('background', 'background-color', 'hsl(38,12%,84%)');
}

function cabFrame(dt) {
  const c = cab, at = state.at;
  let target, v = 0;
  if (c.p == null) {
    // No ride: standing at your station, ready to leave.
    c.south = state.mine < at.length - 1;
    target = at[state.mine];
    c.shift = 0;
  } else {
    v = c.v * segOf(c.p)[1] * c.pace; // metres a second on the clock
    const age = Math.min(3, (performance.now() - c.at) / 1000);
    const phone = sOf(c.p) + (c.south ? 1 : -1) * v * age;
    const i = nearestStation(phone);
    if (v < 0.4 && Math.abs(phone - at[i]) < 95) {
      c.shift += (phone - at[i] - c.shift) * (1 - Math.exp(-dt * 0.6));
      c.shift = Math.max(-62, Math.min(62, c.shift));
    }
    target = phone - c.shift;
  }
  const dir = c.south ? 1 : -1;
  if (c.s == null || Math.abs(target - c.s) > 400) c.s = target;
  c.s += dir * v * dt;
  c.s += (target - c.s) * (1 - Math.exp(-dt * 2.2));
  // Standing at a platform, the screen doors open after a moment.
  const stop = nearestStation(c.s);
  c.still = v < 0.3 && Math.abs(c.s - at[stop]) < 45 ? c.still + dt : 0;
  const want = c.still > 2.5 ? 1 : 0;
  c.doors += Math.max(-dt / 2.5, Math.min(dt / 2.5, want - c.doors));
  c.stop = stop;

  const off = c.south ? -H.lane : H.lane;
  const se = c.s + dir * EYE_AHEAD;
  const eye = state.track.offsetAt(se, off), look = state.track.offsetAt(se + dir * LOOK, off);
  const from = toLngLat(eye[0], eye[1]), to = toLngLat(look[0], look[1]);
  try {
    // The lens shifted down a little, as a windscreen sits: more sky, the track lower.
    const h = map.getCanvas().clientHeight;
    map.jumpTo({ ...map.calculateCameraOptionsFromTo(from, EYE_UP, to, 0), padding: { top: h * 0.34, bottom: 0, left: 0, right: 0 } });
  } catch (_) {}
}

// ------------------------------------------------------------------ sound

// You hear from a little way back from the middle of the screen, toward the
// camera (soundlogic.js earPoint): on the platform when zoomed in, high over
// the city when zoomed out.
function listen(trains, zoom) {
  let cam;
  try {
    cam = map.transform.getCameraPosition(); // {lngLat, altitude in metres}
  } catch (_) {
    return;
  }
  const c = map.getCenter(), mid = toLocal(c.lng, c.lat);
  const eye = [...toLocal(cam.lngLat.lng, cam.lngLat.lat), cam.altitude];
  const b = (map.getBearing() * Math.PI) / 180;
  state.sound.update({
    trains: trains.map((t) => ({ ...t, mid: t.along })),
    ear: earPoint([mid[0], mid[1], H.platformTop], eye),
    right: [Math.cos(b), -Math.sin(b)],
    zoom,
    night: state.scene.night ?? 0,
  });
}

function startSound() {
  if (state.sound || !state.scene || state.data.cab) return;
  const Ctx = window.AudioContext || window.webkitAudioContext;
  if (!Ctx) return;
  const track = state.track;
  state.sound = createSound(new Ctx({ latencyHint: 'playback' }), {
    offsetAt: (s, off) => track.offsetAt(s, off),
    dirAt: (s) => track.dirAt(s),
    project: (x, y) => track.project(x, y),
  });
  state.sound.setOn(state.soundOn && !state.paused);
}

// A page may only start sound after a touch; any touch on the map will do.
document.addEventListener('pointerdown', () => {
  if (state.sound && state.soundOn && !state.paused) state.sound.setOn(true);
});

// ------------------------------------------------------------------ loop

const nowMinute = () => state.clock.minute + (performance.now() - state.clock.at) / 60000;

function trainsNow() {
  const out = [];
  if (state.closed) return out;
  const now = nowMinute();
  const sch = state.schedule, track = state.track, at = state.at;
  for (const south of [true, false]) {
    for (const d of south ? sch.south : sch.north) {
      const st = sch.at(d, now, south);
      if (!st) continue;
      const k = Math.min(Math.floor(st.p), at.length - 2);
      const along = at[k] + (st.p - k) * (at[k + 1] - at[k]);
      out.push({
        along,
        south,
        doors: st.doors,
        station: st.station,
        p: st.p,
        // For its sounds: which train, how fast (m/s) and how it moves.
        key: (south ? 's' : 'n') + d,
        mps: (st.rate * (at[k + 1] - at[k])) / 60,
        phase: st.phase,
        stand: st.stand,
        dwellSec: sch.dwell * 60,
      });
    }
  }
  return out;
}

// The train coming next to your station (or, failing that, any train).
function nextToMine(trains) {
  let best = null, gap = Infinity;
  for (const t of trains) {
    const g = t.south ? state.mine - t.p : t.p - state.mine;
    if (g >= 0 && g < gap) {
      gap = g;
      best = t;
    }
  }
  return best ?? trains[0];
}

let last = performance.now(), frames = 0, fpsAt = last, sunAtMs = 0, heardAt = 0, shown = 0;
function frame() {
  if (state.paused) return false; // the loop stops; pause(false) starts it again
  const now = performance.now();
  const dt = Math.min(0.1, (now - last) / 1000);
  last = now;
  const s = state.scene;
  let trains = trainsNow();
  if (cab.on) {
    cabFrame(dt);
    // The timetable's trains on our own track would be our own train, shifted.
    trains = trains.filter((t) => t.south !== cab.south);
  }
  const c = map.getCenter(), focus = toLocal(c.lng, c.lat);
  const zoom = map.getZoom();
  s.fleet.update(cab.on ? [...trains, { along: cab.s, south: cab.south, doors: 0, own: true }] : trains, focus, zoom > 15 ? 2600 : 30000);
  // Screen doors open with the train standing at them.
  const open = new Map();
  for (const t of trains) if (t.station >= 0) open.set(t.station * 2 + (t.south ? 0 : 1), t.doors);
  if (cab.on && cab.doors > 0) open.set(cab.stop * 2 + (cab.south ? 0 : 1), cab.doors);
  for (let i = 0; i < state.at.length; i++) for (const side of [0, 1]) s.line.screens.set(i, side, open.get(i * 2 + side) ?? 0);

  if (state.follow && !cab.on) {
    const t = nextToMine(trains);
    if (t) {
      const dir = t.south ? 1 : -1;
      // Centred on the lead car, so its face is in the middle of the screen.
      const lead = t.along + dir * 42;
      const p = state.track.offsetAt(lead, t.south ? -2.1 : 2.1);
      const f = state.track.dirAt(lead, 30);
      followCamera({ x: p[0], y: p[1], fx: f[0] * dir, fy: f[1] * dir }, dt);
    }
  }
  // The sounds follow the trains some 30 times a second; every frame would
  // only cost the phone more.
  if (state.sound && state.soundOn && !state.paused && !cab.on && now - heardAt >= 32) {
    heardAt = now;
    listen(trains, zoom);
  }
  if (now - sunAtMs > 20000) {
    sunAtMs = now;
    light();
  }
  // Keep the sun's shadow box over what's on screen.
  const span = Math.max(250, Math.min(900, 300 * 2 ** (17.2 - zoom)));
  s.sun.target.position.set(focus[0], focus[1], 0);
  s.sun.position.set(focus[0] + s.sunDir[0] * 600, focus[1] + s.sunDir[1] * 600, Math.max(60, s.sunDir[2] * 600));
  const sc = s.sun.shadow.camera;
  sc.left = sc.bottom = -span;
  sc.right = sc.top = span;
  sc.near = 1;
  sc.far = 1600;
  sc.updateProjectionMatrix();
  // The first frame draws shadows whatever the zoom, so their shaders are
  // built under the loading cover too.
  if (renderer) setShadows(renderer, s.sun, shown === 0 || (zoom > 14.5 && s.sunDir[2] > 0.05 && s.night < 0.35));
  s.ground.position.set(focus[0], focus[1], 0.05);
  s.ground.scale.set(span * 2.4, span * 2.4, 1);

  map.triggerRepaint();
  frames++;
  if (now - fpsAt > 3000) {
    const fps = Math.round((frames * 1000) / (now - fpsAt));
    post({ type: 'fps', fps, trains: trains.length });
    const el = document.getElementById('fps');
    if (el && state.data.debug) el.textContent = `${fps} fps`;
    frames = 0;
    fpsAt = now;
  }
  // Ready once the first frame has been drawn (and its last shaders built).
  if (shown < 2 && ++shown === 2) post({ type: 'ready' });
}
const loop = frameLoop(frame);

// After sunset the light comes from the moon, high and pale.
const MOON = (() => {
  const v = [0.32, -0.42, 0.85], n = Math.hypot(...v);
  return v.map((x) => x / n);
})();
const MOONLIGHT = new THREE.Color(0xb4c3dc);
const SKY = [new THREE.Color(0xe2ecf7), new THREE.Color(0x93a3c0)];
const GROUND = [new THREE.Color(0x8d877d), new THREE.Color(0x2e2c2a)];

// The sun over Dhaka now: its direction, strength and colour; and how far
// into the night it is, from 0 while the sun is 3° up to 1 once it is 6° down.
function light() {
  const s = state.scene;
  const devShift = (nowMinute() - minuteOfDate(new Date())) * 60000;
  const sun = sunAt(new Date(Date.now() + devShift), 23.78, 90.39);
  const v = sunVector(sun);
  const up = Math.max(0, Math.sin(sun.el));
  const k = Math.min(1, Math.max(0, (3 - deg(sun.el)) / 9));
  s.night = k;
  const day = v[2] > 0.08 ? v : [v[0], v[1], 0.08];
  const dir = mix(day, MOON, k), n = Math.hypot(...dir);
  s.sunDir = dir.map((x) => x / n);
  const dayI = 0.4 + 2.4 * Math.min(1, up * 2.2);
  s.sun.intensity = dayI + (0.3 - dayI) * k;
  s.sun.color.setHSL(0.1, 0.55 + 0.4 * (1 - Math.min(1, up * 3)), 0.9 - 0.12 * (1 - Math.min(1, up * 3))).lerp(MOONLIGHT, k);
  const hemi = 0.55 + 0.7 * Math.min(1, up * 3);
  s.sky.intensity = hemi + (0.6 - hemi) * k;
  s.sky.color.copy(SKY[0]).lerp(SKY[1], k);
  s.sky.groundColor.copy(GROUND[0]).lerp(GROUND[1], k);
  s.scene.environmentIntensity = 0.65 + (0.24 - 0.65) * k;
  s.line.night(k);
  s.fleet.night(k);
  mapNight(k);
  try {
    map.setLight({
      anchor: 'map',
      position: [1.5, k > 0.5 ? 200 : (deg(sun.az) + 360) % 360, 35],
      intensity: 0.22 - 0.1 * k,
      color: between('light', k),
    });
  } catch (_) {}
}
const minuteOfDate = (d) => d.getHours() * 60 + d.getMinutes() + d.getSeconds() / 60;

// ------------------------------------------------------------------ app api

function tryStart() {
  if (!styleLoaded || !state.data || state.ready) return;
  state.ready = true;
  try {
    buildScene();
    addLayers();
    if (state.data.cab) cabSetup();
    // Remember the day's colours, so dusk can move them towards night.
    state.tint = nightTint(map);
    light();
    // The line's shaders are built in the background before it's first drawn;
    // built on the first frame, they would hold a phone still for seconds.
    // Until then the map shows under the loading cover.
    const go = () => {
      compiled = true;
      if (!state.data.cab) flyHome(true);
      if (state.soundOn) startSound();
      loop.start();
    };
    if (renderer) {
      // Hidden parts too (the night's lamps), so none is built when it shows.
      const hidden = [];
      state.scene.scene.traverse((o) => {
        if (!o.visible) hidden.push(o);
        o.visible = true;
      });
      const built = renderer.compileAsync(state.scene.scene, state.scene.camera);
      for (const o of hidden) o.visible = false;
      built.then(go, go);
    } else go();
  } catch (e) {
    post({ type: 'error', msg: String(e && e.stack ? e.stack : e) });
    throw e;
  }
}

function setClock(c) {
  state.clock = { minute: c.minute, at: performance.now() };
  if (state.schedule) state.schedule.set(c.timetable);
  else state.schedule = new Schedule(c.timetable);
  state.closed = !!c.closed;
}

window.Live = {
  init(data) {
    state.data = data;
    state.mine = data.mine;
    state.follow = !!data.follow;
    state.reduced = !!data.reducedMotion;
    state.soundOn = !!data.sound;
    setClock(data);
    tryStart();
  },
  clock(c) {
    setClock(c);
  },
  setStation(i) {
    state.mine = i;
    if (!state.scene) return;
    map.getSource('line6-names')?.setData(labels());
    if (!state.follow) flyHome(false);
  },
  setFollow(on) {
    state.follow = on;
    chase = null;
    userUntil = 0;
    if (!on && state.scene) flyHome(false);
  },
  /** Train sounds on or off (the app's speaker button, and the phone's ringer). */
  sound(on) {
    state.soundOn = !!on;
    if (state.sound) state.sound.setOn(state.soundOn && !state.paused);
    else if (state.soundOn) startSound();
  },
  /** Where the ride is: {p, v, pace, south, id}, or {p: null} with no ride. */
  ride(r) {
    if (r.id !== cab.id) {
      cab.id = r.id;
      cab.shift = 0;
    }
    cab.p = r.p ?? null;
    cab.v = r.v ?? 0;
    cab.pace = r.pace ?? 1;
    if (r.south != null) cab.south = r.south;
    cab.at = performance.now();
  },
  pause(p) {
    const was = state.paused;
    state.paused = p;
    if (state.sound) {
      state.sound.suspend(p);
      if (!p) state.sound.setOn(state.soundOn);
    }
    if (was && !p && compiled) {
      last = performance.now();
      loop.start();
    }
  },
};

post({ type: 'loaded' });

// On a computer, ?dev loads sample data: &t=HH:MM, &station=8, &follow=1, &nofly=1.
const q = new URLSearchParams(location.search);
if (q.has('dev')) {
  window.__map = map;
  fetch('dev.json')
    .then((r) => r.json())
    .then((d) => {
      if (q.has('t')) {
        const [h, mm, ss = 0] = q.get('t').split(':').map(Number);
        d.minute = h * 60 + mm + ss / 60;
      }
      if (q.has('station')) d.mine = Number(q.get('station'));
      d.follow = q.get('follow') === '1';
      d.reducedMotion = q.get('nofly') === '1';
      if (q.has('cam')) d.devCam = q.get('cam').split(',').map(Number);
      d.debug = true;
      d.cab = q.get('cab') === '1';
      d.sound = q.get('sound') === '1';
      Object.defineProperty(window, '__sound', { get: () => state.sound && state.sound.state });
      window.Live.init(d);
      if (q.has('p')) {
        // &p=7.4 (stations from Uttara North) &kmh=60 &north=1: a steady pretend ride.
        let p = Number(q.get('p'));
        const kmh = Number(q.get('kmh') ?? 0), south = q.get('north') !== '1';
        const send = () => {
          const len = state.at.length ? segOf(p)[1] : 1300;
          window.Live.ride({ p, v: kmh / 3.6 / len, pace: 1, south, id: 1 });
          p += ((south ? 1 : -1) * kmh) / 3.6 / len;
        };
        send();
        setInterval(send, 1000);
      }
    });
}
