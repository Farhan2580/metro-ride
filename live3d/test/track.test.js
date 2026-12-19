// Finding how far along the line a point is: the sounds ask on every frame
// where along the line you are listening from.

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Track } from '../src/track.js';

test('a point beside a straight line is as far along as its foot', () => {
  const t = new Track([[0, 0], [500, 0], [1000, 0]]);
  assert.ok(Math.abs(t.project(300, 40) - 300) < 1e-6);
  assert.ok(Math.abs(t.project(720, -15) - 720) < 1e-6);
});

test('points past the ends belong to the ends', () => {
  const t = new Track([[0, 0], [500, 0], [1000, 0]]);
  assert.equal(t.project(-50, 3), 0);
  assert.ok(Math.abs(t.project(1200, 10) - t.length) < 1e-6);
});

test('on a bending line it finds the nearest point', () => {
  const t = new Track([[0, 0], [400, 0], [700, 150], [800, 500], [600, 900]]);
  // The nearest point, found the slow way: every 5 cm along the line.
  const nearest = (x, y) => {
    let best = 0, bestD = Infinity;
    for (let s = 0; s <= t.length; s += 0.05) {
      const p = t.pointAt(s), d = Math.hypot(p[0] - x, p[1] - y);
      if (d < bestD) [best, bestD] = [s, d];
    }
    return best;
  };
  for (const [x, y] of [[200, 60], [650, 60], [760, 300], [900, 450], [650, 800], [500, 300]]) {
    assert.ok(Math.abs(t.project(x, y) - nearest(x, y)) < 0.1, `(${x}, ${y})`);
  }
});
