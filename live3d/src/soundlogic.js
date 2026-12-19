// The maths behind Live's sounds, kept apart from Web Audio so it can be
// checked on its own: when the sounds of a stop happen, the tone of the
// traction inverter at each speed, how sound fades and turns with distance,
// where the joints in the viaduct are struck, and which trains get a voice.

import { CAR } from './consts.js';

/**
 * The sounds of one stop, in seconds after the train comes to rest. The doors
 * move as schedule.js opens them (2 to 4 s) and closes them (7 to 5 s before
 * leaving); [dwellSec] is how long the train stands.
 */
export function STOP_EVENTS(dwellSec) {
  return [
    { name: 'settle', at: 0.3 }, // the body rocks back on its springs
    { name: 'air', at: 0.9 }, // the holding brake hisses on
    { name: 'openChime', at: 1.0 },
    { name: 'doorsOpen', at: 2.0 },
    { name: 'doorsOpened', at: 4.0 },
    { name: 'closeChime', at: dwellSec - 10 },
    { name: 'doorsClose', at: dwellSec - 7 },
    { name: 'doorsShut', at: dwellSec - 5 },
    { name: 'release', at: dwellSec - 1.6 }, // brakes off, ready to go
  ];
}

/** The stop's sounds that fall after [from] and up to [to] seconds. */
export function eventsDue(from, to, dwellSec) {
  return STOP_EVENTS(dwellSec).filter((e) => e.at > from && e.at <= to);
}

// The traction inverter: the motors' supply frequency follows the wheels
// (5.24 Hz for each metre a second, with a little slip either way). At low
// speed the switching runs at a steady carrier, the hum heard as a train
// pulls away; faster, the carrier locks to the motor in fewer and fewer
// pulses, each change a step in the tone, up to a single pulse.
const HZ_PER_MPS = 5.24;
const SLIP = 2;
const ASYNC_CARRIER = 1050;
const SYNC = [
  [38, 9],
  [52, 5],
  [64, 3],
  [78, 1],
];

/**
 * The inverter at [mps] metres a second in [phase] ('power', 'coast',
 * 'brake' or 'stand'): its output [hz], its carrier, the pulses locked to
 * the output (0 while the carrier runs free), and how loud it is, 0 to 1.
 */
export function inverter(mps, phase) {
  const slip = phase === 'power' ? SLIP : phase === 'brake' ? -SLIP : 0;
  const hz = Math.max(0, HZ_PER_MPS * mps + slip);
  let pulses = 0;
  for (const [from, p] of SYNC) if (hz >= from) pulses = p;
  const carrier = pulses === 0 ? ASYNC_CARRIER : hz * pulses;
  // Under 2.5 m/s the electric brake hands over to the friction brake.
  const level = phase === 'power' ? 1 : phase === 'brake' ? Math.min(1, mps / 2.5) : 0;
  return { hz, carrier, pulses, level };
}

/** How loud a sound is at [d] metres, from 1 within 20 m. */
export const hearing = (d) => (d <= 20 ? 1 : 20 / d);

/** The highest pitch that carries [d] metres through the air, in Hz. */
export const airCutoff = (d) => Math.min(16000, Math.max(700, 16000 * Math.exp(-d / 700)));

/** Pitch change for a source moving away at [vr] m/s (coming: negative). */
export const doppler = (vr) => Math.min(1.15, Math.max(0.85, 343 / (343 + Math.max(-100, Math.min(100, vr)))));

/** Where the 24 axles are, in metres from the train's middle. */
export const AXLES = (() => {
  const out = [];
  for (let c = 0; c < 6; c++) {
    const centre = (2.5 - c) * CAR.pitch;
    for (const bogie of [CAR.bogie, -CAR.bogie]) for (const axle of [1.25, -1.25]) out.push(centre + bogie + axle);
  }
  return out.sort((a, b) => a - b);
})();

/**
 * The joints in the viaduct (every [spacing] metres along the line) that the
 * axles cross while the middle moves from [prev] to [now]: where each joint
 * is, and how far through the step each crossing falls (0 to 1), in order.
 */
export function jointHits(prev, now, dir, spacing = 105) {
  if (prev === now) return [];
  const out = [];
  for (const o of AXLES) {
    const a = prev + dir * o, b = now + dir * o;
    const lo = Math.min(a, b), hi = Math.max(a, b);
    // Moving up a joint counts once the axle reaches it; moving down, once it leaves it behind.
    const first = b > a ? Math.floor(lo / spacing) + 1 : Math.ceil(lo / spacing);
    for (let j = first; j * spacing <= hi; j++) {
      const s = j * spacing;
      if (b > a ? s > a && s <= b : s >= b && s < a) out.push({ s, frac: (s - a) / (b - a) });
    }
  }
  return out.sort((x, y) => x.frac - y.frac);
}

const KEEP = 0.002; // a voice stays while its train is at least this loud
const START = 0.004; // and starts only for one louder than this

/**
 * Which trains get a voice: [cands] are {key, gain}, [current] the keys
 * that have one now. Voices stay with their trains while they're heard; a
 * newcomer takes the quietest voice only when twice as loud.
 */
export function pickVoices(cands, current, max = 3) {
  const gain = new Map(cands.map((c) => [c.key, c.gain]));
  const kept = current.filter((k) => (gain.get(k) ?? 0) >= KEEP);
  const fresh = cands.filter((c) => c.gain >= START && !kept.includes(c.key)).sort((a, b) => b.gain - a.gain);
  for (const c of fresh) {
    if (kept.length < max) {
      kept.push(c.key);
      continue;
    }
    let weakest = 0;
    for (let i = 1; i < kept.length; i++) if (gain.get(kept[i]) < gain.get(kept[weakest])) weakest = i;
    if (c.gain > 2 * gain.get(kept[weakest])) kept[weakest] = c.key;
    else break;
  }
  return kept;
}

/**
 * Where you hear from: from [centre], the point in the middle of the screen,
 * a twelfth of the way back toward the camera at [cam], but at least 14 m
 * and at most 2.5 km. Zoomed in you stand on the platform; zoomed out you
 * hear the city from high above.
 */
export function earPoint(centre, cam) {
  const d = [cam[0] - centre[0], cam[1] - centre[1], cam[2] - centre[2]];
  const len = Math.hypot(...d) || 1;
  const back = Math.min(2500, Math.max(14, 0.08 * len));
  return centre.map((c, i) => c + (d[i] / len) * back);
}

/** Left (-) or right (+) of a sound at [src] heard at [ear], [right] being the screen's right. */
export function panOf(src, ear, right) {
  const dx = src[0] - ear[0], dy = src[1] - ear[1], d = Math.hypot(dx, dy);
  if (d < 1e-6) return 0;
  const side = (dx * right[0] + dy * right[1]) / d;
  return Math.max(-1, Math.min(1, side)) * 0.85;
}
