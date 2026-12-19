// Live's sounds, made as you listen (Web Audio), from the same timetable
// that moves the trains on the map, so what you hear is what you see.
//
// The three trains loudest where you are each get a voice: the traction
// inverter's whine (vvvf.js) rising as it pulls away and falling as it
// brakes, the roll of the wheels and the boom of the viaduct under it, the
// air conditioning while it stands, and the squeal of the brakes in the last
// metres. At a stop: the body settling, the brakes holding with a hiss, our
// own door chimes, door motors along all six cars and the platform screen
// doors with them, the doors thudding shut, the brakes letting go. On the
// move the wheels strike the viaduct's joints. Behind it all, the city.
//
// Every sound sits where it happens: louder near, duller far, left or right
// as on the screen, a little higher coming and lower going (Doppler), with
// some echo off the street.

import { VVVF } from './vvvf.js';
import { H, CAR } from './consts.js';
import { inverter, hearing, airCutoff, doppler, eventsDue, jointHits, pickVoices, panOf } from './soundlogic.js';

const HALF = 61; // half a six-car train, metres
const LOOK = 0.12; // seconds ahead a stop's sounds are set going
const SEND = 0.3; // how much of each sound reaches the street's echo
const MAX_VOICES = 3;
const TAU = 0.08; // how quickly a voice follows its train, seconds

const rand = (a, b) => a + Math.random() * (b - a);
const clamp = (x, a, b) => Math.min(b, Math.max(a, x));
const dist3 = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]);

/**
 * The sounds of Live, played through [ctx]. [geo] is the line:
 * offsetAt(s, off) → [x, y], dirAt(s) → unit [x, y] toward Motijheel, and
 * project(x, y) → metres along. Call update() some 30 times a second or more (see there),
 * setOn() for the speaker button, suspend() while the app is away.
 */
export function createSound(ctx, geo) {
  const live = typeof OfflineAudioContext === 'undefined' || !(ctx instanceof OfflineAudioContext);

  // -------------------------------------------------------------- the mix

  const master = ctx.createGain();
  master.gain.value = 0;
  const limiter = ctx.createDynamicsCompressor();
  limiter.threshold.value = -10;
  limiter.knee.value = 8;
  limiter.ratio.value = 6;
  limiter.attack.value = 0.004;
  limiter.release.value = 0.25;
  const trim = ctx.createGain();
  trim.gain.value = 1.5;
  // Below 45 Hz nothing a phone can play, only weight for the limiter to push against.
  master.connect(filter('highpass', 45, 0.7)).connect(limiter).connect(trim).connect(ctx.destination);
  const dry = ctx.createGain();
  dry.connect(master);
  const echoIn = ctx.createGain();
  const echo = ctx.createConvolver();
  echo.buffer = impulse(ctx);
  const echoTone = lowpass(5200);
  const echoOut = ctx.createGain();
  echoOut.gain.value = 0.5;
  echoIn.connect(echo).connect(echoTone).connect(echoOut).connect(master);

  const noise = { white: noiseBuffer(ctx, 'white'), pink: noiseBuffer(ctx, 'pink'), brown: noiseBuffer(ctx, 'brown') };

  let ready = false;
  const loaded = ctx.audioWorklet
    .addModule(URL.createObjectURL(new Blob([VVVF], { type: 'application/javascript' })))
    .then(() => true, () => false)
    .then((ok) => {
      ready = true;
      return ok;
    });
  let worklet = false;
  loaded.then((ok) => (worklet = ok));

  // -------------------------------------------------------------- building blocks

  function filter(type, f, q) {
    const n = ctx.createBiquadFilter();
    n.type = type;
    n.frequency.value = f;
    if (q != null) n.Q.value = q;
    return n;
  }
  function lowpass(f, q) {
    return filter('lowpass', f, q);
  }
  function gain(v) {
    const n = ctx.createGain();
    n.gain.value = v;
    return n;
  }
  function osc(type, f) {
    const n = ctx.createOscillator();
    n.type = type;
    n.frequency.value = f;
    return n;
  }
  function loop(buf, t) {
    const s = ctx.createBufferSource();
    s.buffer = buf;
    s.loop = true;
    s.loopEnd = buf.loopEnd;
    s.start(t, rand(0, buf.loopEnd));
    return s;
  }
  function burst(buf, t, dur) {
    const s = ctx.createBufferSource();
    s.buffer = buf;
    s.start(t, rand(0, buf.duration - dur - 0.05));
    s.stop(t + dur + 0.05);
    return s;
  }
  /** Up to [peak] in [a] s, held [hold] s, then away over about [rel] s. */
  function env(param, t, a, hold, rel, peak) {
    param.setValueAtTime(0, t);
    param.linearRampToValueAtTime(peak, t + a);
    param.setValueAtTime(peak, t + a + hold);
    param.setTargetAtTime(0, t + a + hold, rel / 4);
  }
  /** Sets a sound at [src] going into the mix; null when too far to hear. */
  function place(src, f, level) {
    const d = dist3(src, f.ear);
    const g = hearing(d) * level;
    if (g < 0.002) return null;
    const air = lowpass(airCutoff(d), 0.5);
    const amp = gain(g);
    const pan = ctx.createStereoPanner();
    pan.pan.value = panOf(src, f.ear, f.right);
    air.connect(amp).connect(pan);
    pan.connect(dry);
    pan.connect(gain(SEND)).connect(echoIn);
    return air;
  }
  /** Lets go of [node]'s chain once [last] has finished. */
  function after(last, node) {
    last.onended = () => {
      try {
        node.disconnect();
      } catch (_) {}
    };
  }

  // -------------------------------------------------------------- one-off sounds

  function thump(out, t, f0, dur, amp) {
    const o = osc('sine', f0 * 1.6);
    o.frequency.setValueAtTime(f0 * 1.6, t);
    o.frequency.exponentialRampToValueAtTime(f0, t + 0.04);
    const g = gain(0);
    env(g.gain, t, 0.003, 0, dur, amp);
    o.connect(g).connect(out);
    o.start(t);
    o.stop(t + dur * 1.6);
    const n = burst(noise.brown, t, 0.09);
    const ng = gain(0);
    env(ng.gain, t, 0.002, 0, 0.08, amp * 0.5);
    n.connect(lowpass(260)).connect(ng).connect(out);
    return o;
  }
  function hiss(out, t, dur, centre, amp) {
    const n = burst(noise.white, t, dur * 1.4);
    const g = gain(0);
    env(g.gain, t, 0.03, dur * 0.3, dur * 0.7, amp);
    n.connect(filter('bandpass', centre, 0.8)).connect(filter('highpass', 1800, 0.7)).connect(g).connect(out);
    return n;
  }
  // A bell: a few partials of a struck metal bar, the high ones dying first.
  const PARTIALS = [
    [1, 1],
    [2.0, 0.36],
    [3.0, 0.15],
    [4.16, 0.07],
    [5.43, 0.035],
  ];
  function bell(out, t, f, amp, decay) {
    let last = null;
    PARTIALS.forEach(([r, a], i) => {
      const o = osc('sine', f * r * (1 + (i ? rand(-0.002, 0.002) : 0)));
      const g = gain(0);
      env(g.gain, t, 0.004, 0, decay / (1 + i * 0.7), amp * a);
      o.connect(g).connect(out);
      o.start(t);
      o.stop(t + decay * 1.3);
      last = o;
    });
    return last;
  }
  // Our own chimes: rising when the doors open, "pin-pon" before they close.
  function openChime(out, t) {
    bell(out, t, 1174.7, 0.5, 1.3);
    bell(out, t + 0.17, 1480.0, 0.48, 1.3);
    return bell(out, t + 0.34, 1760.0, 0.5, 1.6);
  }
  function closeChime(out, t) {
    let last;
    for (let i = 0; i < 3; i++) {
      bell(out, t + i * 0.56, 1318.5, 0.46, 0.9);
      last = bell(out, t + i * 0.56 + 0.22, 1046.5, 0.46, 1.1);
    }
    return last;
  }
  // A door motor driving the leaves along their track, and the leaves' rumble.
  function doorMotor(out, t, opening, amp, base = 96) {
    const o = osc('sawtooth', opening ? base : base * 1.25);
    o.frequency.setValueAtTime(opening ? base : base * 1.25, t);
    o.frequency.linearRampToValueAtTime(opening ? base * 1.33 : base * 0.95, t + 1.8);
    const g = gain(0);
    env(g.gain, t, 0.08, 1.5, 0.3, amp);
    o.connect(lowpass(650, 1.4)).connect(g).connect(out);
    o.start(t);
    o.stop(t + 2.4);
    const n = burst(noise.pink, t, 2.0);
    const ng = gain(0);
    env(ng.gain, t, 0.15, 1.3, 0.4, amp * 0.55);
    n.connect(filter('bandpass', 900, 0.6)).connect(ng).connect(out);
    return o;
  }
  function rubberStop(out, t, amp) {
    return thump(out, t, 150, 0.07, amp);
  }
  function doorShut(out, t, amp) {
    const o = thump(out, t, 85, 0.16, amp);
    const c = burst(noise.white, t + 0.04, 0.012);
    const cg = gain(0);
    env(cg.gain, t + 0.04, 0.001, 0, 0.012, amp * 0.45);
    c.connect(filter('highpass', 3500, 0.7)).connect(cg).connect(out);
    return o;
  }
  // The platform screen doors' warning while they close.
  function beeps(out, t, dur, amp) {
    const o = osc('square', 2250);
    const g = gain(0);
    for (let s = 0; s < dur; s += 0.25) {
      g.gain.setValueAtTime(0, t + s);
      g.gain.linearRampToValueAtTime(amp, t + s + 0.01);
      g.gain.setValueAtTime(amp, t + s + 0.12);
      g.gain.linearRampToValueAtTime(0, t + s + 0.13);
    }
    o.connect(filter('bandpass', 2250, 4)).connect(g).connect(out);
    o.start(t);
    o.stop(t + dur + 0.1);
    return o;
  }
  // A wheel over a joint in the viaduct.
  function clack(out, t, amp) {
    const n = burst(noise.white, t, 0.06);
    const g = gain(0);
    env(g.gain, t, 0.001, 0, 0.05, amp);
    n.connect(filter('bandpass', 650, 1.4)).connect(g).connect(out);
    return thump(out, t, 105, 0.08, amp * 0.8);
  }
  // Out in the street: a car horn, or a rickshaw's bell.
  function horn(out, t, f1, dur, amp) {
    const g = gain(0);
    env(g.gain, t, 0.02, dur, 0.06, amp);
    const tone = filter('bandpass', 900, 0.7);
    tone.connect(lowpass(1800)).connect(g).connect(out);
    let last;
    for (const f of [f1, f1 * 1.26]) {
      last = osc('square', f);
      last.connect(tone);
      last.start(t);
      last.stop(t + dur + 0.4);
    }
    return last;
  }
  function rickshawBell(out, t, amp) {
    let last;
    const rings = 2 + Math.floor(Math.random() * 3);
    for (let i = 0; i < rings; i++) {
      for (const [f, a] of [
        [2150, 1],
        [3410, 0.5],
        [5230, 0.25],
      ]) {
        last = osc('sine', f);
        const g = gain(0);
        env(g.gain, t + i * 0.11, 0.002, 0, 0.25, amp * a);
        last.connect(g).connect(out);
        last.start(t + i * 0.11);
        last.stop(t + i * 0.11 + 0.4);
      }
    }
    return last;
  }

  // -------------------------------------------------------------- the trains

  /** The train's point nearest the ear, how far it is, and which way it moves. */
  function nearOf(tr, f, sEar) {
    const lane = tr.south ? -H.lane : H.lane;
    const s = clamp(sEar, tr.mid - HALF, tr.mid + HALF);
    const p = geo.offsetAt(s, lane);
    const src = [p[0], p[1], H.railTop + 1.2];
    const dir = geo.dirAt(s);
    const k = (tr.south ? 1 : -1) * tr.mps;
    const v = [dir[0] * k, dir[1] * k];
    const d = dist3(src, f.ear);
    const away = d > 1e-3 ? (v[0] * (src[0] - f.ear[0]) + v[1] * (src[1] - f.ear[1])) / d : 0;
    return { src, d, away, lane };
  }

  function makeVoice(key, t0) {
    const out = gain(0);
    out.gain.setTargetAtTime(1, t0, 0.25);
    const air = lowpass(16000, 0.5);
    const amp = gain(0);
    const pan = ctx.createStereoPanner();
    out.connect(air).connect(amp).connect(pan);
    pan.connect(dry);
    const send = gain(SEND);
    pan.connect(send).connect(echoIn);
    const sources = [];
    const start = (n) => {
      n.start(t0);
      sources.push(n);
      return n;
    };

    let inv = null;
    if (worklet) {
      inv = new AudioWorkletNode(ctx, 'vvvf', { numberOfInputs: 0, numberOfOutputs: 1, outputChannelCount: [1] });
      const body = filter('peaking', 1150, 0.9);
      body.gain.value = 4;
      inv.connect(body).connect(lowpass(6000)).connect(gain(0.2)).connect(out);
    }
    // The wheels on the rails, and the viaduct booming under them.
    const roll = lowpass(400, 0.6);
    const rollG = gain(0);
    // Each wheel turning (2.7 m round) roughens the roll a little, and the body sways.
    const turn = gain(1);
    const wheel = start(osc('sine', 1));
    const wheelDepth = gain(0);
    wheel.connect(wheelDepth).connect(turn.gain);
    const sway = start(osc('sine', rand(0.35, 0.6)));
    sway.connect(gain(0.08)).connect(turn.gain);
    sources.push(loop(noise.pink, t0));
    sources.at(-1).connect(roll).connect(turn).connect(rollG).connect(out);
    const boomG = gain(0);
    sources.push(loop(noise.brown, t0));
    sources.at(-1).connect(lowpass(150, 0.9)).connect(boomG).connect(out);
    // Air conditioning and the auxiliary inverter, on all the time.
    sources.push(loop(noise.pink, t0));
    sources.at(-1).connect(filter('bandpass', 420, 0.7)).connect(gain(0.05)).connect(out);
    start(osc('sine', 1960)).connect(gain(0.0015)).connect(out);
    // The brakes' squeal in the last metres.
    const squeal = start(osc('sine', 2650));
    const wobble = start(osc('sine', 6.2));
    wobble.connect(gain(22)).connect(squeal.frequency);
    const squealG = gain(0);
    squeal.connect(squealG).connect(out);

    const set = (param, v, t, tau = TAU) => param.setTargetAtTime(v, t, tau);
    let pulses = -1;
    return {
      key,
      update(tr, near, f, t) {
        const dop = doppler(near.away);
        if (inv) {
          const iv = inverter(tr.mps, tr.phase);
          const m = iv.pulses === 1 ? 3 : iv.pulses === 3 ? 1.15 : clamp(iv.hz / 70, 0.12, 1);
          const p = inv.parameters;
          set(p.get('hz'), iv.hz, t);
          set(p.get('carrier'), iv.carrier, t);
          if (iv.pulses !== pulses) {
            p.get('pulses').setValueAtTime(iv.pulses, t);
            pulses = iv.pulses;
          }
          set(p.get('m'), m, t);
          set(p.get('pitch'), dop, t);
          set(p.get('level'), iv.level, t, iv.level > 0 ? 0.12 : 0.05);
        }
        const run = tr.mps / 16;
        set(roll.frequency, (180 + 45 * tr.mps) * dop, t);
        set(wheel.frequency, Math.max(0.1, tr.mps / 2.7), t);
        set(wheelDepth.gain, tr.mps > 0.5 ? 0.14 : 0, t);
        set(rollG.gain, 0.42 * Math.pow(run, 1.4), t);
        set(boomG.gain, 0.32 * Math.pow(run, 1.2), t);
        const sq = tr.phase === 'brake' && tr.mps > 0.15 && tr.mps < 3.5 ? 0.035 * Math.pow(1 - tr.mps / 3.5, 0.7) : 0;
        set(squealG.gain, sq, t);
        set(squeal.frequency, 2650 * dop, t);
        set(air.frequency, airCutoff(near.d), t);
        set(amp.gain, hearing(near.d), t);
        set(pan.pan, panOf(near.src, f.ear, f.right), t);
      },
      release(t) {
        out.gain.setTargetAtTime(0, t, 0.2);
        for (const s of sources) s.stop(t + 1.2);
        if (inv) {
          set(inv.parameters.get('level'), 0, t, 0.2);
          inv.port.postMessage('end');
        }
        after(sources[0], pan);
      },
    };
  }

  // The sounds of a stop, set going [ahead] seconds from now.
  function stopSound(name, tr, near, f, t) {
    const dir = tr.south ? 1 : -1;
    const side = Math.sign(near.lane);
    const at = (s, off, z) => {
      const p = geo.offsetAt(s, off);
      return [p[0], p[1], z];
    };
    const mid = (z) => at(tr.mid, near.lane, z);
    const cars = (fn) => {
      for (let c = 0; c < 6; c++) fn(tr.mid + dir * (2.5 - c) * CAR.pitch, c);
    };
    const one = (src, level, play) => {
      const out = place(src, f, level);
      if (out) after(play(out), out);
    };
    switch (name) {
      case 'settle':
        return one(mid(H.railTop + 0.5), 0.5, (o) => thump(o, t, 48, 0.35, 0.9));
      case 'air':
        return one(mid(H.railTop + 0.5), 0.35, (o) => hiss(o, t, 0.7, 3000, 0.6));
      case 'openChime':
        return one(mid(H.railTop + 2.6), 0.42, (o) => openChime(o, t));
      case 'closeChime':
        return one(mid(H.railTop + 2.6), 0.42, (o) => closeChime(o, t));
      case 'doorsOpen':
      case 'doorsClose': {
        const opening = name === 'doorsOpen';
        cars((s) => {
          const j = rand(0, 0.12);
          one(at(s, near.lane + side * 1.6, H.railTop + 1.2), 0.22, (o) => doorMotor(o, t + j, opening, 0.5));
          one(at(s, near.lane + side * 2.0, H.platformTop + 1), 0.15, (o) => doorMotor(o, t + 0.25 + j, opening, 0.45, 150));
        });
        if (!opening) one(at(tr.mid, near.lane + side * 2.0, H.platformTop + 2.2), 0.2, (o) => beeps(o, t, 2.2, 0.25));
        return;
      }
      case 'doorsOpened':
        return cars((s) => one(at(s, near.lane + side * 1.6, H.railTop + 1.2), 0.18, (o) => rubberStop(o, t + rand(0, 0.1), 0.6)));
      case 'doorsShut':
        return cars((s) => one(at(s, near.lane + side * 1.6, H.railTop + 1.2), 0.3, (o) => doorShut(o, t + rand(0, 0.15), 1)));
      case 'release':
        return one(mid(H.railTop + 0.5), 0.55, (o) => {
          hiss(o, t + 0.45, 0.6, 4200, 0.4);
          return hiss(o, t, 1.3, 4200, 0.9);
        });
    }
  }

  // -------------------------------------------------------------- the city

  const city = gain(0);
  city.connect(dry);
  // Traffic far off: a hiss in the middle of the range, and a low rumble.
  for (const [buf, f, p, g] of [
    [noise.pink, 900, -0.55, 0.45],
    [noise.pink, 1100, 0.55, 0.45],
    [noise.brown, 300, 0, 0.55],
  ]) {
    const pan = ctx.createStereoPanner();
    pan.pan.value = p;
    loop(buf, ctx.currentTime).connect(lowpass(f, 0.5)).connect(gain(g)).connect(pan).connect(city);
  }
  let nextHonk = 0;
  function street(f, t) {
    const near = clamp((f.zoom - 12) / 4, 0, 1);
    const night = f.night ?? 0;
    city.gain.setTargetAtTime((0.05 + 0.06 * near) * (1 - 0.5 * night), t, 0.5);
    if (f.zoom < 14.5) return;
    if (t < nextHonk) return;
    nextHonk = t + (night > 0.5 ? rand(25, 70) : rand(5, 15));
    const bell = Math.random() < 0.3;
    const a = rand(0, Math.PI * 2), r = bell ? rand(30, 160) : rand(60, 450);
    const src = [f.ear[0] + Math.cos(a) * r, f.ear[1] + Math.sin(a) * r, 1.5];
    const out = place(src, f, bell ? 0.35 : 0.5);
    if (!out) return;
    if (bell) after(rickshawBell(out, t, 0.5), out);
    else {
      const f1 = rand(380, 470);
      let last = horn(out, t, f1, rand(0.15, 0.45), 0.4);
      if (Math.random() < 0.4) last = horn(out, t + rand(0.35, 0.6), f1, rand(0.12, 0.3), 0.4);
      after(last, out);
    }
  }

  // -------------------------------------------------------------- each frame

  const voices = new Map();
  const stops = new Map(); // train → {station, upTo}: the stop sounds already set going
  const mids = new Map(); // train → where its middle was last frame
  let lastT = ctx.currentTime;
  let lastVoiceT = -1;
  let on = false;
  let heardFrom = null; // for checks: where you hear from, and the nearest train

  /**
   * [f] = {trains: [{key, mid, south, mps, phase, stand, dwellSec, station}],
   * ear: [x, y, z], right: [x, y] (the screen's right on the ground), zoom,
   * night (0 to 1)}.
   */
  function update(f) {
    const t = ctx.currentTime;
    const dt = Math.max(0, t - lastT);
    lastT = t;
    if (!ready) return;
    street(f, t);
    const sEar = geo.project(f.ear[0], f.ear[1]);
    const seen = new Set();
    const cands = [];
    const nears = new Map();
    for (const tr of f.trains) {
      seen.add(tr.key);
      const near = nearOf(tr, f, sEar);
      nears.set(tr.key, near);
      const heard = hearing(near.d);
      cands.push({ key: tr.key, gain: heard * (0.3 + 0.7 * Math.min(1, tr.mps / 8)) });

      // A stop's sounds, each once, as its moment comes.
      if (tr.stand >= 0) {
        let st = stops.get(tr.key);
        if (!st || st.station !== tr.station) {
          st = { station: tr.station, upTo: tr.stand > 0.5 ? tr.stand : -1 };
          stops.set(tr.key, st);
        }
        if (heard > 0.01) {
          for (const e of eventsDue(st.upTo, tr.stand + LOOK, tr.dwellSec)) {
            stopSound(e.name, tr, near, f, t + Math.max(0, e.at - tr.stand));
          }
        }
        st.upTo = Math.max(st.upTo, tr.stand + LOOK);
      }

      // The wheels over the viaduct's joints.
      const prev = mids.get(tr.key);
      mids.set(tr.key, tr.mid);
      if (prev != null && near.d < 300 && tr.mps > 1 && Math.abs(tr.mid - prev) < 30 && dt > 0) {
        let n = 0;
        for (const h of jointHits(prev, tr.mid, tr.south ? 1 : -1)) {
          const p = geo.offsetAt(h.s, near.lane);
          const src = [p[0], p[1], H.railTop];
          const out = place(src, f, 0.35 * Math.pow(Math.min(1, tr.mps / 12), 0.8));
          if (out) after(clack(out, t + 0.05 - (1 - h.frac) * dt, 0.6), out);
          if (++n >= 12) break;
        }
      }
    }
    let nearest = Infinity;
    for (const n of nears.values()) nearest = Math.min(nearest, n.d);
    heardFrom = { ear: f.ear.map(Math.round), nearest: Math.round(nearest) };
    for (const k of [...stops.keys()]) if (!seen.has(k)) stops.delete(k);
    for (const k of [...mids.keys()]) if (!seen.has(k)) mids.delete(k);

    // Voices, about 30 times a second.
    if (t - lastVoiceT < 1 / 30) return;
    lastVoiceT = t;
    const want = pickVoices(cands, [...voices.keys()], MAX_VOICES);
    for (const [k, v] of voices) {
      if (!want.includes(k)) {
        v.release(t);
        voices.delete(k);
      }
    }
    const byKey = new Map(f.trains.map((tr) => [tr.key, tr]));
    for (const k of want) {
      if (!voices.has(k)) voices.set(k, makeVoice(k, t));
      voices.get(k).update(byKey.get(k), nears.get(k), f, t);
    }
  }

  let offTimer = null;
  function setOn(next) {
    // Coming back on, a stop half heard before isn't caught up all at once.
    if (next && !on) {
      stops.clear();
      mids.clear();
    }
    on = !!next;
    const t = ctx.currentTime;
    master.gain.cancelScheduledValues(t);
    master.gain.setTargetAtTime(on ? 1 : 0, t, on ? 0.4 : 0.25);
    if (!live) return;
    clearTimeout(offTimer);
    if (on) ctx.resume().catch(() => {});
    else offTimer = setTimeout(() => !on && ctx.suspend().catch(() => {}), 2500);
  }

  function suspend(away) {
    if (!live) return;
    if (away) ctx.suspend().catch(() => {});
    else if (on) ctx.resume().catch(() => {});
  }

  return {
    loaded,
    update,
    setOn,
    suspend,
    get state() {
      return { on, ready, worklet, voices: voices.size, ctx: ctx.state, heardFrom };
    },
  };
}

// -------------------------------------------------------------- sources

/** Five seconds of noise to loop: white, pink (softer top) or brown (all rumble). */
function noiseBuffer(ctx, kind, seconds = 5) {
  const sr = ctx.sampleRate, n = Math.floor(sr * seconds);
  const buf = ctx.createBuffer(1, n, sr);
  const d = buf.getChannelData(0);
  let b0 = 0, b1 = 0, b2 = 0, b3 = 0, b4 = 0, b5 = 0, b6 = 0, last = 0, peak = 0;
  for (let i = 0; i < n; i++) {
    const w = Math.random() * 2 - 1;
    let v;
    if (kind === 'white') v = w;
    else if (kind === 'pink') {
      b0 = 0.99886 * b0 + w * 0.0555179;
      b1 = 0.99332 * b1 + w * 0.0750759;
      b2 = 0.969 * b2 + w * 0.153852;
      b3 = 0.8665 * b3 + w * 0.3104856;
      b4 = 0.55 * b4 + w * 0.5329522;
      b5 = -0.7616 * b5 - w * 0.016898;
      v = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362;
      b6 = w * 0.115926;
    } else {
      last = (last + 0.02 * w) / 1.02;
      v = last;
    }
    d[i] = v;
    peak = Math.max(peak, Math.abs(v));
  }
  for (let i = 0; i < n; i++) d[i] /= peak;
  // Blend the end into the start, so the loop has no seam.
  const fade = Math.floor(sr * 0.05);
  for (let i = 0; i < fade; i++) {
    const k = i / fade;
    d[i] = d[i] * k + d[n - fade + i] * (1 - k);
  }
  buf.loopEnd = (n - fade) / sr;
  return buf;
}

/** The street's echo: a few early reflections, then a dark tail of 1.4 s. */
function impulse(ctx) {
  const sr = ctx.sampleRate, n = Math.floor(sr * 1.4);
  const buf = ctx.createBuffer(2, n, sr);
  const taps = [
    [0.023, 0.5, 0.31],
    [0.041, 0.33, 0.45],
    [0.067, 0.26, 0.2],
    [0.089, 0.16, 0.24],
  ];
  for (let ch = 0; ch < 2; ch++) {
    const d = buf.getChannelData(ch);
    let lp = 0;
    for (let i = 0; i < n; i++) {
      const t = i / sr;
      const w = Math.random() * 2 - 1;
      lp += (w - lp) * 0.35;
      d[i] = t > 0.04 ? lp * 0.5 * Math.exp(-t / 0.36) : 0;
    }
    for (const [t, l, r] of taps) d[Math.floor(t * sr)] += ch ? r : l;
  }
  return buf;
}
