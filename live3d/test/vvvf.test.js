// The inverter's whine: the worklet must make the same sound as the plain
// model it is written from (three phases, sine against triangle, four steps
// a sample), whatever shortcuts it takes to be cheap on a phone.

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { VVVF } from '../src/vvvf.js';

const SR = 48000;

// The worklet, loaded with stand-ins for the audio thread's globals.
function worklet() {
  let Proc;
  class Base {
    constructor() {
      this.port = { onmessage: null };
    }
  }
  new Function('AudioWorkletProcessor', 'registerProcessor', 'sampleRate', VVVF)(Base, (_, c) => (Proc = c), SR);
  return new Proc();
}

// The plain model, sample by sample.
function reference() {
  const TAU = Math.PI * 2, OS = 4;
  const tri = (x) => {
    const u = x / TAU - Math.floor(x / TAU);
    return u < 0.5 ? 4 * u - 1 : 3 - 4 * u;
  };
  let th = 0, ph = 0, cur = 0, slow = 0;
  return (out, p) => {
    const sr = SR * OS, hz = p.hz * p.pitch, pulses = Math.round(p.pulses);
    const fc = (pulses === 0 ? p.carrier : hz * pulses) * p.pitch;
    const dth = (TAU * hz) / sr, dph = (TAU * fc) / sr;
    const kCur = 1 - Math.exp((-TAU * 260) / SR), kSlow = 1 - Math.exp((-TAU * 140) / SR);
    const gain = (p.level * 2.4) / Math.sqrt(Math.max(p.m, 0.12));
    for (let i = 0; i < out.length; i++) {
      let acc = 0;
      for (let k = 0; k < OS; k++) {
        th += dth;
        if (th > TAU) th -= TAU;
        let c;
        if (pulses === 0) {
          ph += dph;
          if (ph > TAU) ph -= TAU;
          c = tri(ph);
        } else c = tri(th * pulses + Math.PI / 2);
        acc += (p.m * Math.sin(th) > c ? 1 : -1) - (p.m * Math.sin(th - TAU / 3) > c ? 1 : -1);
      }
      cur += (acc / (2 * OS) - cur) * kCur;
      slow += (cur - slow) * kSlow;
      out[i] = (cur - slow) * gain;
    }
  };
}

// Half a second of both, block by block, the settings changing as a train speeds up.
function compare(steps) {
  const w = worklet(), ref = reference();
  let num = 0, den = 0;
  for (const p of steps) {
    for (let b = 0; b < 24; b++) {
      const a = new Float32Array(128), r = new Float32Array(128);
      const params = Object.fromEntries(Object.entries(p).map(([k, v]) => [k, [v]]));
      w.process([], [[a]], params);
      ref(r, p);
      for (let i = 0; i < 128; i++) {
        num += (a[i] - r[i]) ** 2;
        den += r[i] ** 2;
      }
    }
  }
  return Math.sqrt(num / den);
}

const at = (hz, carrier, pulses, m, pitch = 1) => ({ hz, carrier, pulses, m, pitch, level: 1 });

test('free-running carrier, starting off', () => {
  assert.ok(compare([at(2, 1050, 0, 0.12), at(10, 1050, 0, 0.14), at(25, 1050, 0, 0.36), at(37, 1050, 0, 0.53)]) < 1e-3);
});

test('pulses locked to the motor: 9, 5, 3 and 1', () => {
  assert.ok(compare([at(40, 1050, 9, 0.57), at(55, 1050, 5, 0.79), at(66, 1050, 3, 1.15), at(80, 1050, 1, 3)]) < 1e-3);
});

test('with Doppler, passing by', () => {
  assert.ok(compare([at(30, 1050, 0, 0.43, 1.08), at(45, 1050, 9, 0.64, 1.02), at(45, 1050, 9, 0.64, 0.93)]) < 1e-3);
});

test('silent at level 0', () => {
  const w = worklet(), a = new Float32Array(128).fill(1);
  w.process([], [[a]], { hz: [30], carrier: [1050], pulses: [0], m: [0.4], pitch: [1], level: [0] });
  assert.ok(a.every((x) => x === 0));
});
