// The map's frame loop. It's started when the line is ready and again when
// the app comes back; only one may run, or each frame's work is done twice.

/**
 * Calls [step] on every animation frame once started, until [step] returns
 * false. start() while it runs does nothing.
 */
export function frameLoop(step, raf = (f) => requestAnimationFrame(f)) {
  let running = false;
  const tick = (t) => {
    if (step(t) === false) {
      running = false;
      return;
    }
    raf(tick);
  };
  return {
    start() {
      if (running) return;
      running = true;
      raf(tick);
    },
    get running() {
      return running;
    },
  };
}
