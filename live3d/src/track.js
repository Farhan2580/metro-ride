// Line 6's centreline in local metres (x east, y north), Uttara North to
// Motijheel. Smoothed through the surveyed points (a centripetal Catmull-Rom
// curve passes through every one of them), so the deck and the trains bend
// the way the real line does instead of kinking at each point.

export class Track {
  /** @param {number[][]} raw [x, y] points from Uttara North */
  constructor(raw) {
    this.p = smooth(dedupe(raw));
    this.d = [0];
    for (let i = 1; i < this.p.length; i++) {
      const a = this.p[i - 1], b = this.p[i];
      this.d.push(this.d[i - 1] + Math.hypot(b[0] - a[0], b[1] - a[1]));
    }
    this.length = this.d[this.d.length - 1];
    this.knots = this._knots();
  }

  _seg(s) {
    let lo = 0, hi = this.d.length - 2;
    while (lo < hi) {
      const mid = (lo + hi + 1) >> 1;
      if (this.d[mid] <= s) lo = mid;
      else hi = mid - 1;
    }
    return lo;
  }

  /** The point [s] metres along; past either end it carries straight on. */
  pointAt(s) {
    const i = this._seg(s), a = this.p[i], b = this.p[i + 1];
    const t = (s - this.d[i]) / (this.d[i + 1] - this.d[i]);
    return [a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])];
  }

  /** Unit direction toward Motijheel at [s], taken over [span] metres. */
  dirAt(s, span = 5) {
    const a = this.pointAt(s - span), b = this.pointAt(s + span);
    const dx = b[0] - a[0], dy = b[1] - a[1], l = Math.hypot(dx, dy) || 1;
    return [dx / l, dy / l];
  }

  /** Where [s] is, which way the line runs (t), and its right-hand side (r). */
  frame(s) {
    const p = this.pointAt(s), t = this.dirAt(s);
    return { s, p, t, r: [t[1], -t[0]] };
  }

  /** The point [off] metres right of the centreline, facing Motijheel. */
  offsetAt(s, off) {
    const f = this.frame(s);
    return [f.p[0] + f.r[0] * off, f.p[1] + f.r[1] * off];
  }

  /** Metres along the line nearest to (x, y). */
  project(x, y) {
    // The sounds ask on every frame, across thousands of points: compare
    // squared distances, which find the same point without a square root each.
    const p = this.p, d = this.d;
    let best = 0, bestD = Infinity;
    for (let i = 0; i + 1 < p.length; i++) {
      const a = p[i], b = p[i + 1];
      const dx = b[0] - a[0], dy = b[1] - a[1];
      const t = Math.min(1, Math.max(0, ((x - a[0]) * dx + (y - a[1]) * dy) / (dx * dx + dy * dy)));
      const ex = a[0] + t * dx - x, ey = a[1] + t * dy - y;
      const e = ex * ex + ey * ey;
      if (e < bestD) {
        bestD = e;
        best = d[i] + t * (d[i + 1] - d[i]);
      }
    }
    return best;
  }

  // Places to cut the line for drawing: close together on curves, up to 40 m
  // apart on straights.
  _knots() {
    const out = [];
    const from = -300, to = this.length + 300;
    let last = from, lastDir = this.dirAt(from);
    out.push(from);
    for (let s = from + 2; s < to; s += 2) {
      const d = this.dirAt(s);
      const turn = Math.acos(Math.min(1, d[0] * lastDir[0] + d[1] * lastDir[1]));
      if (turn > 0.01 || s - last >= 40) {
        out.push(s);
        last = s;
        lastDir = d;
      }
    }
    out.push(to);
    return out;
  }

  /** Cut points from [s0] to [s1], both ends included. */
  samples(s0, s1) {
    const out = [s0];
    for (const k of this.knots) if (k > s0 + 0.5 && k < s1 - 0.5) out.push(k);
    out.push(s1);
    return out;
  }
}

function dedupe(pts) {
  const out = [pts[0]];
  for (const p of pts) {
    const q = out[out.length - 1];
    if (Math.hypot(p[0] - q[0], p[1] - q[1]) > 0.5) out.push(p);
  }
  return out;
}

function smooth(pts) {
  const n = pts.length;
  const at = (i) => {
    if (i < 0) return [2 * pts[0][0] - pts[1][0], 2 * pts[0][1] - pts[1][1]];
    if (i >= n) return [2 * pts[n - 1][0] - pts[n - 2][0], 2 * pts[n - 1][1] - pts[n - 2][1]];
    return pts[i];
  };
  const out = [];
  for (let i = 0; i + 1 < n; i++) {
    const p0 = at(i - 1), p1 = at(i), p2 = at(i + 1), p3 = at(i + 2);
    const steps = Math.max(1, Math.ceil(Math.hypot(p2[0] - p1[0], p2[1] - p1[1]) / 4));
    for (let k = 0; k < steps; k++) out.push(catmull(p0, p1, p2, p3, k / steps));
  }
  out.push(pts[n - 1]);
  return out;
}

// One point of a centripetal Catmull-Rom curve between p1 and p2.
function catmull(p0, p1, p2, p3, u) {
  const knot = (t, a, b) => t + Math.max(1e-6, Math.sqrt(Math.hypot(b[0] - a[0], b[1] - a[1])));
  const t0 = 0, t1 = knot(t0, p0, p1), t2 = knot(t1, p1, p2), t3 = knot(t2, p2, p3);
  const t = t1 + (t2 - t1) * u;
  const mix = (a, b, ta, tb) => {
    const w = (t - ta) / (tb - ta);
    return [a[0] + (b[0] - a[0]) * w, a[1] + (b[1] - a[1]) * w];
  };
  const a1 = mix(p0, p1, t0, t1), a2 = mix(p1, p2, t1, t2), a3 = mix(p2, p3, t2, t3);
  const b1 = mix(a1, a2, t0, t2), b2 = mix(a2, a3, t1, t3);
  return mix(b1, b2, t1, t2);
}
