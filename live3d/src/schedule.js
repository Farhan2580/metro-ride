// Where the timetable puts each train. The same rule as the app's
// services/timetable.dart (trainAt): the same stations at the same minutes,
// each stretch taking as long as its distance says (the app sends the
// minutes to each station as `stops`).
// In between, trains speed up and slow down instead of gliding at one speed,
// they stand at the far terminal for a dwell before leaving the line, and
// their doors open while they stand at a platform.

const ACCEL = 0.2; // share of each run spent speeding up, and again slowing down

/** Share of the way between two stations after share [t] of the time. */
export function ease(t) {
  if (t <= 0) return 0;
  if (t >= 1) return 1;
  const a = ACCEL, v = 1 / (1 - a);
  if (t < a) return (0.5 * v * t * t) / a;
  if (t > 1 - a) return 1 - (0.5 * v * (1 - t) * (1 - t)) / a;
  return 0.5 * v * a + v * (t - a);
}

/** How fast [ease] moves at share [t] of the time, in shares of the way per share of the time. */
export function easeRate(t) {
  if (t <= 0 || t >= 1) return 0;
  const a = ACCEL, v = 1 / (1 - a);
  if (t < a) return (v * t) / a;
  if (t > 1 - a) return (v * (1 - t)) / a;
  return v;
}

const smoothstep = (t) => {
  t = Math.min(1, Math.max(0, t));
  return t * t * (3 - 2 * t);
};

export class Schedule {
  constructor(tt) {
    this.set(tt);
  }

  set(tt) {
    this.south = tt.south;
    this.north = tt.north;
    this.run = tt.run;
    this.dwell = tt.dwell;
    this.segs = tt.segments;
    // Minutes from Uttara North's departure to each station, going south;
    // even stretches if the app sends none.
    this.stops = tt.stops ?? Array.from({ length: tt.segments + 1 }, (_, i) => (i * tt.run) / tt.segments);
  }

  /** Minutes after leaving its first station that a train reaches [hops] stations on. */
  reach(hops, south) {
    return south ? this.stops[hops] : this.run - this.stops[this.segs - hops];
  }

  /**
   * A train that left its first station at minute [d], at minute [now]:
   * p, in stations from Uttara North; the station it stands at (or -1); and
   * how far open its doors are, 0 to 1; and, for its sounds, how it moves:
   * [phase] 'stand', 'power' (pulling away), 'coast' or 'brake', [rate] in
   * stations a minute, and [stand], seconds since it stopped (-1 on the move).
   * Null when it isn't on the line.
   */
  at(d, now, south) {
    const el = now - d;
    if (el < 0 || el > this.run + this.dwell) return null;
    let k = 0;
    while (k < this.segs && this.reach(k + 1, south) <= el) k++;
    const within = el - this.reach(k, south);
    const stretch = k < this.segs ? this.reach(k + 1, south) - this.reach(k, south) : this.dwell;
    const standing = within <= this.dwell || k >= this.segs;
    const u = (within - this.dwell) / (stretch - this.dwell);
    const f = standing ? 0 : ease(u);
    const phase = standing ? 'stand' : u < ACCEL ? 'power' : u > 1 - ACCEL ? 'brake' : 'coast';
    const p = Math.min(k + f, this.segs);
    return {
      p: south ? p : this.segs - p,
      station: standing ? (south ? k : this.segs - k) : -1,
      doors: standing ? doors(within * 60, this.dwell * 60) : 0,
      phase,
      rate: standing ? 0 : easeRate(u) / (stretch - this.dwell),
      stand: standing ? within * 60 : -1,
    };
  }
}

// Doors open 2 to 4 s after the train stops and close 5 s before it leaves.
function doors(sec, dwellSec) {
  return Math.min(smoothstep((sec - 2) / 2), smoothstep((dwellSec - 5 - sec) / 2));
}
