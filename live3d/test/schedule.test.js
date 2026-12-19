// How a train moves between stations, as the sounds need it: standing,
// pulling away, running steady, or braking into the next platform.

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Schedule } from '../src/schedule.js';

// Two stretches of 5 minutes each, standing half a minute at every stop.
const tt = { south: [], north: [], run: 10, dwell: 0.5, segments: 2, stops: [0, 5, 10] };
const moving = 4.5; // minutes on the move in each stretch
const sch = new Schedule(tt);
const at = (share) => sch.at(0, 0.5 + share * moving, true);

test('standing at a platform: how long it has stood, and no speed', () => {
  const s = sch.at(0, 0.25, true);
  assert.equal(s.phase, 'stand');
  assert.equal(s.stand, 15);
  assert.equal(s.rate, 0);
});

test('pulling away, running steady and braking, in that order', () => {
  assert.equal(at(0.1).phase, 'power');
  assert.equal(at(0.5).phase, 'coast');
  assert.equal(at(0.9).phase, 'brake');
  for (const share of [0.1, 0.5, 0.9]) assert.equal(at(share).stand, -1);
});

test('speed in stations a minute: steady speed covers the stretch on time', () => {
  assert.ok(at(0.1).rate > 0);
  assert.ok(Math.abs(at(0.5).rate - 1 / 0.8 / moving) < 1e-9);
  assert.ok(at(0.9).rate < at(0.5).rate);
});

test('speed has no jump where pulling away turns into running steady', () => {
  const a = at(0.2 - 1e-7).rate, b = at(0.2 + 1e-7).rate;
  assert.ok(Math.abs(a - b) < 1e-5);
});

test('going north the train moves just the same', () => {
  const n = sch.at(0, 0.5 + 0.5 * moving, false);
  assert.equal(n.phase, 'coast');
  assert.ok(Math.abs(n.rate - at(0.5).rate) < 1e-9);
});

test('standing at the last station counts from its arrival', () => {
  const s = sch.at(0, 10.2, true);
  assert.equal(s.phase, 'stand');
  assert.ok(Math.abs(s.stand - 12) < 1e-9);
});
