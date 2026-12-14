// Where the sun is in Dhaka's sky at a moment, for the light and the
// shadows: azimuth in radians clockwise from north, elevation above the
// horizon. A standard low-precision solar position (good to a fraction of a
// degree), enough for shadows.

export function sunAt(date, lat, lon) {
  const rad = Math.PI / 180;
  const d = date.getTime() / 86400000 - 10957.5; // days since 2000-01-01 12:00 UTC
  const g = (357.529 + 0.98560028 * d) * rad;
  const q = 280.459 + 0.98564736 * d;
  const ecl = (q + 1.915 * Math.sin(g) + 0.02 * Math.sin(2 * g)) * rad;
  const e = (23.439 - 0.00000036 * d) * rad;
  const ra = Math.atan2(Math.cos(e) * Math.sin(ecl), Math.cos(ecl));
  const dec = Math.asin(Math.sin(e) * Math.sin(ecl));
  const gmst = (((18.697374558 + 24.06570982441908 * d) % 24) + 24) % 24;
  const ha = (gmst * 15 + lon) * rad - ra;
  const phi = lat * rad;
  const el = Math.asin(Math.sin(phi) * Math.sin(dec) + Math.cos(phi) * Math.cos(dec) * Math.cos(ha));
  const az = Math.atan2(-Math.sin(ha), Math.tan(dec) * Math.cos(phi) - Math.sin(phi) * Math.cos(ha));
  return { az: (az + 2 * Math.PI) % (2 * Math.PI), el };
}

/** A unit vector toward the sun in local metres (x east, y north, z up). */
export function sunVector(sun) {
  const c = Math.cos(sun.el);
  return [Math.sin(sun.az) * c, Math.cos(sun.az) * c, Math.sin(sun.el)];
}
