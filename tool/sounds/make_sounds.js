// Makes the app's short sounds, assets/sounds/*.wav: soft bells drawn from a
// few sine partials, each dying away at its own rate. Mono, 16-bit, 32 kHz,
// peaks at -3 dBFS. Run from the project folder: node tool/sounds/make_sounds.js

const fs = require('fs');
const path = require('path');

const SR = 32000;
const OUT = path.join(__dirname, '..', '..', 'assets', 'sounds');

/** A struck note at [t] s: [f] Hz, [amp], dying over [decay] s, with [partials] as [ratio, level]. */
function note(buf, t, f, amp, decay, partials) {
  const start = Math.floor(t * SR);
  partials.forEach(([ratio, level], i) => {
    const d = decay / (1 + i * 0.8);
    const end = Math.min(buf.length, start + Math.floor(d * 6 * SR));
    for (let n = start; n < end; n++) {
      const s = (n - start) / SR;
      const attack = Math.min(1, s / 0.004);
      buf[n] += amp * level * attack * Math.exp(-s / d) * Math.sin(2 * Math.PI * f * ratio * s);
    }
  });
}

const BELL = [
  [1, 1],
  [2.0, 0.28],
  [3.0, 0.09],
  [4.16, 0.03],
];
const SOFT = [
  [1, 1],
  [3.0, 0.16],
  [5.0, 0.04],
];

const sounds = {
  // A card read: a quick, bright "ti-ding", rising.
  card_read: [0.6, (b) => {
    note(b, 0, 1318.5, 0.7, 0.09, BELL);
    note(b, 0.075, 1975.5, 1, 0.16, BELL);
  }],
  // The card couldn't be read: two soft notes, falling.
  card_error: [0.55, (b) => {
    note(b, 0, 440, 1, 0.1, SOFT);
    note(b, 0.16, 349.2, 1, 0.14, SOFT);
  }],
  // "I've paid": one warm note.
  paid: [0.4, (b) => {
    note(b, 0, 1046.5, 1, 0.1, BELL);
    note(b, 0, 523.3, 0.35, 0.08, SOFT);
  }],
  // The money is on the card: a bright run up, and a sparkle.
  landed: [1.0, (b) => {
    note(b, 0, 1046.5, 0.8, 0.12, BELL);
    note(b, 0.09, 1318.5, 0.8, 0.12, BELL);
    note(b, 0.18, 1568.0, 1, 0.22, BELL);
    note(b, 0.27, 3136.0, 0.25, 0.12, BELL);
    note(b, 0.31, 4186.0, 0.15, 0.1, BELL);
  }],
  // Your station is next: "ding-dong", three times.
  alarm: [2.4, (b) => {
    for (let i = 0; i < 3; i++) {
      note(b, i * 0.75, 880, 1, 0.22, BELL);
      note(b, i * 0.75 + 0.28, 659.3, 1, 0.3, BELL);
    }
  }],
};

function wav(samples) {
  const out = Buffer.alloc(44 + samples.length * 2);
  out.write('RIFF', 0);
  out.writeUInt32LE(36 + samples.length * 2, 4);
  out.write('WAVE', 8);
  out.write('fmt ', 12);
  out.writeUInt32LE(16, 16);
  out.writeUInt16LE(1, 20); // PCM
  out.writeUInt16LE(1, 22); // mono
  out.writeUInt32LE(SR, 24);
  out.writeUInt32LE(SR * 2, 28);
  out.writeUInt16LE(2, 32);
  out.writeUInt16LE(16, 34);
  out.write('data', 36);
  out.writeUInt32LE(samples.length * 2, 40);
  samples.forEach((s, i) => out.writeInt16LE(Math.round(s * 32767), 44 + i * 2));
  return out;
}

fs.mkdirSync(OUT, { recursive: true });
for (const [name, [seconds, draw]] of Object.entries(sounds)) {
  const b = new Float64Array(Math.floor(seconds * SR));
  draw(b);
  // A short fade at the end, and peaks at -3 dBFS.
  const fade = Math.floor(0.03 * SR);
  for (let i = 0; i < fade; i++) b[b.length - 1 - i] *= i / fade;
  const peak = b.reduce((m, s) => Math.max(m, Math.abs(s)), 0);
  const k = Math.pow(10, -3 / 20) / peak;
  const file = path.join(OUT, name + '.wav');
  fs.writeFileSync(file, wav(Array.from(b, (s) => s * k)));
  console.log(`${name}.wav  ${seconds} s  ${fs.statSync(file).size} bytes`);
}
