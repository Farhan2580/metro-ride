// The maths behind Live's sounds: when each stop's sounds happen, the
// inverter's tone at each speed, how sound fades with distance, and which
// trains get a voice.

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  STOP_EVENTS,
  eventsDue,
  inverter,
  hearing,
  airCutoff,
  doppler,
  AXLES,
  jointHits,
  pickVoices,
  earPoint,
  panOf,
} from '../src/soundlogic.js';

const near = (a, b, eps = 1e-6) => assert.ok(Math.abs(a - b) < eps, `${a} is not ${b}`);

test('a stop: settle, air, chime, doors open; warning, doors close, brakes off', () => {
  const ev = Object.fromEntries(STOP_EVENTS(30).map((e) => [e.name, e.at]));
  assert.deepEqual(ev, {
    settle: 0.3,
    air: 0.9,
    openChime: 1.0,
    doorsOpen: 2.0,
    doorsOpened: 4.0,
    closeChime: 20,
    doorsClose: 23,
    doorsShut: 25,
    release: 28.4,
  });
});

test('only the sounds due in this step play, each once', () => {
  assert.deepEqual(eventsDue(1.5, 2.1, 30).map((e) => e.name), ['doorsOpen']);
  assert.deepEqual(eventsDue(2.1, 2.2, 30), []);
  assert.deepEqual(eventsDue(0.2, 1.0, 30).map((e) => e.name), ['settle', 'air', 'openChime']);
});

test('pulling away slowly: the steady carrier hum', () => {
  const v = inverter(5, 'power');
  near(v.hz, 5.24 * 5 + 2);
  assert.equal(v.pulses, 0);
  assert.equal(v.carrier, 1050);
  assert.equal(v.level, 1);
});

test('faster, the carrier locks to the motor and its pulses drop', () => {
  assert.equal(inverter(9, 'power').pulses, 9);
  near(inverter(9, 'power').carrier, (5.24 * 9 + 2) * 9);
  assert.equal(inverter(10.5, 'power').pulses, 5);
  assert.equal(inverter(12.5, 'power').pulses, 3);
  assert.equal(inverter(16, 'power').pulses, 1);
});

test('braking the tone falls, and fades out at walking pace', () => {
  near(inverter(10, 'brake').hz, 5.24 * 10 - 2);
  assert.equal(inverter(10, 'brake').level, 1);
  near(inverter(1, 'brake').level, 0.4);
  assert.equal(inverter(0.2, 'brake').hz, 0);
});

test('running steady or standing, the inverter is quiet', () => {
  assert.equal(inverter(14, 'coast').level, 0);
  assert.equal(inverter(0, 'stand').level, 0);
});

test('sound fades with distance, and far sound loses its top', () => {
  assert.equal(hearing(0), 1);
  assert.equal(hearing(10), 1);
  near(hearing(40), 0.5);
  near(airCutoff(0), 16000);
  near(airCutoff(700), 16000 / Math.E);
  near(airCutoff(5000), 700);
});

test('a train coming is a little higher, going away a little lower', () => {
  near(doppler(0), 1);
  near(doppler(20), 343 / 363);
  near(doppler(-1000), 1.15);
  near(doppler(1000), 0.85);
});

test('24 axles: two per bogie, two bogies a car, six cars', () => {
  assert.equal(AXLES.length, 24);
  near(Math.max(...AXLES), 2.5 * 20.3 + 6.9 + 1.25);
  near(Math.min(...AXLES), -(2.5 * 20.3 + 6.9 + 1.25));
});

test('the axles that cross a joint in a step, in the order they cross it', () => {
  const hits = jointHits(100, 105.5, 1);
  assert.equal(hits.length, 2);
  for (const h of hits) assert.equal(h.s, 105);
  near(hits[0].frac, 0.5 / 5.5);
  near(hits[1].frac, 3 / 5.5);
  const back = jointHits(105.5, 100, -1);
  assert.equal(back.length, 2);
  assert.ok(back[0].frac < back[1].frac);
  assert.deepEqual(jointHits(100, 100, 1), []);
});

test('voices go to the loudest trains, and keep them while they are heard', () => {
  const c = (key, gain) => ({ key, gain });
  assert.deepEqual(pickVoices([], []), []);
  assert.deepEqual(pickVoices([c('a', 0.5), c('b', 0.2), c('c', 0.1), c('d', 0.05)], []), ['a', 'b', 'c']);
  // A newcomer only a little louder than the quietest voice waits.
  assert.deepEqual(pickVoices([c('a', 0.5), c('b', 0.4), c('c', 0.003), c('d', 0.005)], ['a', 'b', 'c']).sort(), ['a', 'b', 'c']);
  // A much louder one takes the quietest voice.
  assert.deepEqual(pickVoices([c('a', 0.5), c('b', 0.4), c('c', 0.003), c('d', 0.3)], ['a', 'b', 'c']).sort(), ['a', 'b', 'd']);
  // A voice that can no longer be heard is let go.
  assert.deepEqual(pickVoices([c('a', 0.001)], ['a']), []);
});

test('you hear from a little way back from the middle of the screen', () => {
  const ear = earPoint([0, 0, 12], [0, -300, 412]);
  near(ear[0], 0);
  near(ear[1], -24);
  near(ear[2], 12 + 32);
  const far = earPoint([0, 0, 0], [0, 0, 50000]);
  near(far[2], 2500);
  const close = earPoint([0, 0, 0], [0, 0, 20]);
  near(close[2], 14);
});

test('left and right on the screen are left and right in the ears', () => {
  const ear = [0, 0, 10], right = [1, 0];
  near(panOf([100, 0, 10], ear, right), 0.85);
  near(panOf([-100, 0, 10], ear, right), -0.85);
  near(panOf([0, 100, 10], ear, right), 0);
});
