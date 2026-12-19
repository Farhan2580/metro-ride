// The map's frame loop: however often it is started (the line being ready,
// the app coming back), only one runs, or every frame's work is done twice.

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { frameLoop } from '../src/loop.js';

// Animation frames, run by hand.
function frames() {
  let queue = [];
  return {
    raf: (f) => queue.push(f),
    run() {
      const now = queue;
      queue = [];
      for (const f of now) f(0);
    },
    get waiting() {
      return queue.length;
    },
  };
}

test('started twice, it runs once', () => {
  const f = frames();
  let steps = 0;
  const loop = frameLoop(() => void steps++, f.raf);
  loop.start();
  loop.start();
  f.run();
  f.run();
  assert.equal(steps, 2);
  assert.equal(f.waiting, 1);
});

test('a step that says stop ends it, and it can start again', () => {
  const f = frames();
  let paused = false, steps = 0;
  const loop = frameLoop(() => {
    if (paused) return false;
    steps++;
  }, f.raf);
  loop.start();
  f.run();
  paused = true;
  f.run();
  assert.equal(f.waiting, 0);
  assert.equal(loop.running, false);
  paused = false;
  loop.start();
  loop.start();
  f.run();
  assert.equal(steps, 2);
  assert.equal(f.waiting, 1);
});

test('started again in the frame it stops, it still runs once', () => {
  const f = frames();
  let paused = false, steps = 0;
  const loop = frameLoop(() => {
    if (paused) return false;
    steps++;
  }, f.raf);
  loop.start();
  paused = true;
  paused = false; // paused and back before the next frame
  loop.start();
  f.run();
  f.run();
  assert.equal(steps, 2);
  assert.equal(f.waiting, 1);
});
