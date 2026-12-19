// The traction inverter's whine, made the way the real one is: three motor
// phases switched by comparing their sine waves against a triangle carrier
// (pulse-width modulation). What you hear from a motor is its current
// rippling at the switching, so the line voltage is smoothed into a current
// and its steady part taken away. Runs four times over each sample and
// averages, so the hard switching doesn't fold back into false tones.
// Phases are kept in turns (0 to 1); the motor's sine is turned on by a
// small rotation each step rather than worked out afresh, and set exactly
// again at each block so it can't drift from the carrier.
//
// Parameters, set by sound.js from soundlogic.js's inverter():
//   hz       the motors' supply frequency
//   carrier  the switching frequency while it runs free (pulses 0)
//   pulses   pulses locked to each motor cycle (0: free running)
//   m        how deep the modulation is (the motor's voltage); above 1 the
//            pulses merge toward a square wave
//   pitch    Doppler: everything a little higher or lower
//   level    how loud; at 0 nothing is worked out

export const VVVF = `
const TAU = Math.PI * 2;
const OS = 4;
const SIN120 = Math.sqrt(3) / 2;

class Vvvf extends AudioWorkletProcessor {
  static get parameterDescriptors() {
    const k = (name, defaultValue, maxValue) => ({ name, defaultValue, minValue: 0, maxValue, automationRate: 'k-rate' });
    return [k('hz', 0, 400), k('carrier', 1050, 20000), k('pulses', 0, 64), k('m', 0, 4), k('pitch', 1, 2), k('level', 0, 4)];
  }

  constructor() {
    super();
    this.turn = 0; // the motor's phase
    this.car = 0; // the free-running carrier's phase
    this.cur = 0;
    this.slow = 0;
    // 'end': the voice is gone; stop once faded out, so the node can go.
    this.ending = false;
    this.port.onmessage = (e) => {
      if (e.data === 'end') this.ending = true;
    };
  }

  process(inputs, outputs, params) {
    const out = outputs[0] && outputs[0][0];
    if (!out) return true;
    const level = params.level[0];
    if (level < 1e-4) {
      if (this.ending) return false;
      out.fill(0);
      this.cur *= 0.5;
      this.slow *= 0.5;
      return true;
    }
    const sr = sampleRate * OS;
    const pitch = params.pitch[0];
    const hz = params.hz[0] * pitch;
    const pulses = Math.round(params.pulses[0]);
    const fc = (pulses === 0 ? params.carrier[0] : hz * pulses) * pitch;
    const m = params.m[0];
    const dTurn = hz / sr, dCar = fc / sr;
    const rc = Math.cos(TAU * dTurn), rs = Math.sin(TAU * dTurn);
    let turn = this.turn, car = this.car;
    let sn = Math.sin(TAU * turn), cs = Math.cos(TAU * turn);
    // The motor's winding smooths the voltage into current (about 260 Hz);
    // the slow part of that current is the motor turning, not the whine.
    const kCur = 1 - Math.exp((-TAU * 260) / sampleRate);
    const kSlow = 1 - Math.exp((-TAU * 140) / sampleRate);
    // Thin modulation makes thin pulses; keep the whine heard as it starts.
    const gain = (level * 2.4) / Math.sqrt(Math.max(m, 0.12));
    for (let i = 0; i < out.length; i++) {
      let acc = 0;
      for (let k = 0; k < OS; k++) {
        turn += dTurn;
        if (turn >= 1) turn -= 1;
        const next = sn * rc + cs * rs;
        cs = cs * rc - sn * rs;
        sn = next;
        let u;
        if (pulses === 0) {
          car += dCar;
          if (car >= 1) car -= 1;
          u = car;
        } else {
          u = turn * pulses + 0.25;
          u -= Math.floor(u);
        }
        const c = u < 0.5 ? 4 * u - 1 : 3 - 4 * u;
        const a = m * sn > c ? 1 : -1;
        // The second phase, a third of a turn behind: sin(θ − 120°).
        const b = m * (-0.5 * sn - SIN120 * cs) > c ? 1 : -1;
        acc += a - b;
      }
      const v = acc / (2 * OS);
      this.cur += (v - this.cur) * kCur;
      this.slow += (this.cur - this.slow) * kSlow;
      out[i] = (this.cur - this.slow) * gain;
    }
    this.turn = turn;
    this.car = car;
    return true;
  }
}

registerProcessor('vvvf', Vvvf);
`;
