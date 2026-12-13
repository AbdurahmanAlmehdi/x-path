// Writes public/audio/soundtrack.wav: a synthesized music bed plus the UI sounds of the demo,
// timed to the frames of src/XPathDemo.tsx (30 fps). Run: node tool/soundtrack.mjs
import {mkdirSync, writeFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';

const FPS = 30;
const FRAMES = 1706;
const RATE = 48000;
const LENGTH = Math.ceil((FRAMES / FPS) * RATE);
const L = new Float32Array(LENGTH);
const R = new Float32Array(LENGTH);
const TAU = Math.PI * 2;
const f = (frame) => frame / FPS;

let seed = 7;
const random = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
const noise = () => random() * 2 - 1;
const hz = (note) => {
  const names = {C: -9, 'C#': -8, D: -7, 'D#': -6, E: -5, F: -4, 'F#': -3, G: -2, 'G#': -1, A: 0, 'A#': 1, B: 2};
  const [, name, octave] = note.match(/^([A-G]#?)(\d)$/);
  return 440 * 2 ** ((names[name] + (Number(octave) - 4) * 12) / 12);
};

/** Adds [fn(t)] (mono, or [l, r]) to the mix from [start] seconds for [duration] seconds. */
const add = (start, duration, fn, pan = 0, gain = 1) => {
  const from = Math.max(0, Math.floor(start * RATE));
  const to = Math.min(LENGTH, Math.floor((start + duration) * RATE));
  const gl = gain * Math.cos(((pan + 1) * Math.PI) / 4) * Math.SQRT2;
  const gr = gain * Math.sin(((pan + 1) * Math.PI) / 4) * Math.SQRT2;
  for (let i = from; i < to; i++) {
    const v = fn((i - from) / RATE);
    L[i] += v * gl;
    R[i] += v * gr;
  }
};

// ---- Music ---------------------------------------------------------------------------------
const START = f(96); // the beat starts with the logo
const BEAT = 0.5; // 120 bpm
const END = FRAMES / FPS;
const OUTRO = f(1576);
const chords = [
  {root: 'D2', tones: ['F#3', 'A3', 'C#4', 'E4']}, // Dmaj9
  {root: 'B1', tones: ['D3', 'F#3', 'A3', 'C#4']}, // Bm9
  {root: 'G1', tones: ['B2', 'D3', 'F#3', 'A3']}, // Gmaj9
  {root: 'A1', tones: ['C#3', 'E3', 'B3', 'E4']}, // Aadd9
];
const CHORD = 8 * BEAT;
const chordAt = (t) => chords[Math.floor(Math.max(0, t - START) / CHORD) % chords.length];

// Hook: a low drone and a clock tick, tense and sparse.
add(0, START + 0.4, (t) => {
  const env = Math.min(1, t / 0.6) * Math.min(1, (START + 0.4 - t) / 0.4);
  return env * 0.09 * (Math.sin(TAU * hz('D2') * t) + 0.6 * Math.sin(TAU * hz('A2') * t * 1.002) + 0.25 * Math.sin(TAU * hz('D3') * t));
});
for (let t = 0.1; t < START - 0.3; t += BEAT) {
  add(t, 0.05, (x) => noise() * Math.exp(-x * 90) * 0.12, 0.3);
  add(t, 0.05, (x) => Math.sin(TAU * 2400 * x) * Math.exp(-x * 120) * 0.05, 0.3);
}
// Riser into the logo, then an impact.
add(START - 1.6, 1.6, (t) => {
  const p = t / 1.6;
  return noise() * p ** 2.5 * 0.16 + Math.sin(TAU * (200 + 600 * p * p) * t) * p ** 3 * 0.05;
});
const impact = (start, gain = 1) => {
  add(start, 1.4, (t) => Math.sin(TAU * (40 + 90 * Math.exp(-t * 14)) * t) * Math.exp(-t * 3.2) * 0.55 * gain);
  add(start, 0.6, (t) => noise() * Math.exp(-t * 9) * 0.12 * gain);
};
impact(START);

// Pad: detuned, soft-filtered harmonics; each chord fades into the next.
for (let start = START; start < END; start += CHORD) {
  const chord = chordAt(start + 0.01);
  const duration = CHORD + 0.8;
  for (const [n, note] of chord.tones.entries()) {
    const freq = hz(note);
    add(
      start,
      duration,
      (t) => {
        const env = Math.min(1, t / 0.7) * Math.min(1, (duration - t) / 0.8);
        let v = 0;
        for (let h = 1; h <= 5; h++) {
          const a = Math.exp(-h * 0.55) / h;
          v += a * (Math.sin(TAU * freq * h * t * 1.0015) + Math.sin(TAU * freq * h * t * 0.9985));
        }
        return env * v * 0.05 * (0.85 + 0.15 * Math.sin(TAU * 0.3 * t + n));
      },
      n % 2 ? 0.35 : -0.35,
    );
  }
}

// Arpeggio on eighths an octave up, with a dotted-eighth echo.
const arp = [0, 1, 2, 3, 2, 1, 3, 1];
const echoes = [];
for (let t = START; t < OUTRO + 3 && t < END - 0.3; t += BEAT / 2) {
  const step = Math.round((t - START) / (BEAT / 2));
  const chord = chordAt(t + 0.001);
  const freq = hz(chord.tones[arp[step % arp.length]]) * 2;
  const accent = step % 4 === 0 ? 1 : 0.7;
  const pluck = (x) => (Math.sin(TAU * freq * x) + 0.25 * Math.sin(TAU * freq * 2 * x)) * Math.min(1, x / 0.003) * Math.exp(-x * 9);
  add(t, 0.6, pluck, step % 2 ? 0.45 : -0.45, 0.11 * accent);
  echoes.push([t + 0.375, pluck, step % 2 ? -0.6 : 0.6, 0.11 * accent * 0.35]);
}
for (const echo of echoes) add(echo[0], 0.6, echo[1], echo[2], echo[3]);

// Drums and sub bass, until the outro.
for (let t = START; t < OUTRO; t += BEAT) {
  const beat = Math.round((t - START) / BEAT) % 4;
  const root = hz(chordAt(t + 0.001).root);
  add(t, BEAT, (x) => Math.sin(TAU * root * x) * Math.min(1, x / 0.01) * Math.exp(-x * 2.5) * 0.2);
  if (beat === 0 || beat === 2) {
    add(t, 0.35, (x) => Math.sin(TAU * (48 + 110 * Math.exp(-x * 30)) * x) * Math.exp(-x * 11) * 0.42);
  } else {
    // A soft clap: band-limited noise.
    let low = 0;
    let lower = 0;
    add(t, 0.25, (x) => {
      low += (noise() - low) * 0.45;
      lower += (low - lower) * 0.08;
      return (low - lower) * Math.exp(-x * 24) * 0.09;
    });
  }
  // Hats: the off-beat eighth, and two quieter sixteenths.
  for (const [offset, gain] of [[0.25, 0.026], [0.125, 0.011], [0.375, 0.011]]) {
    let last = 0;
    add(t + offset, 0.04, (x) => {
      const n = noise();
      const v = n - last;
      last = n;
      return v * Math.exp(-x * 120) * gain;
    }, 0.25);
  }
}
impact(OUTRO, 0.5);
// The last chord rings out.
for (const note of ['D3', 'F#3', 'A3', 'C#4', 'E4', 'A4']) {
  add(OUTRO, END - OUTRO, (t) => {
    const env = Math.min(1, t / 0.3) * Math.max(0, 1 - t / (END - OUTRO));
    return env * (Math.sin(TAU * hz(note) * t) + 0.3 * Math.sin(TAU * hz(note) * 2 * t)) * 0.035;
  });
}

// ---- Sounds --------------------------------------------------------------------------------
const click = (frame, gain = 1) => {
  add(f(frame), 0.06, (t) => (noise() * Math.exp(-t * 400) * 0.5 + Math.sin(TAU * 1900 * t) * Math.exp(-t * 90) * 0.4) * 0.5 * gain);
};
const key = (time, gain = 1) => {
  const pitch = 2600 + random() * 900;
  add(time, 0.03, (t) => (noise() * 0.6 + Math.sin(TAU * pitch * t) * 0.4) * Math.exp(-t * 260) * 0.16 * gain, (random() - 0.5) * 0.4);
};
const enter = (frame) => {
  add(f(frame), 0.08, (t) => (noise() * 0.5 + Math.sin(TAU * 900 * t)) * Math.exp(-t * 110) * 0.2);
};
const typing = (frame, chars, cps) => {
  for (let i = 0; i < chars; i += 1 + Math.floor(random() * 2)) key(f(frame) + i / cps + random() * 0.01);
};
const bell = (time, note, gain = 1, pan = 0) => {
  const freq = hz(note);
  add(time, 1.4, (t) => {
    const env = Math.min(1, t / 0.004) * Math.exp(-t * 3.2);
    return env * (Math.sin(TAU * freq * t) + 0.35 * Math.sin(TAU * freq * 2.76 * t) * Math.exp(-t * 6) + 0.2 * Math.sin(TAU * freq * 5.4 * t) * Math.exp(-t * 12));
  }, pan, 0.11 * gain);
};
const chime = (frame, notes = ['A5', 'E6'], gain = 1) => notes.forEach((note, i) => bell(f(frame) + i * 0.085, note, gain, i ? 0.25 : -0.25));
const blip = (frame, note, gain = 0.6) => bell(f(frame), note, gain * 0.55);
const whoosh = (frame) => {
  const start = f(frame) - 0.28;
  let low = 0;
  add(start, 0.55, (t) => {
    const p = t / 0.55;
    const cutoff = 0.02 + 0.5 * Math.sin(Math.PI * p);
    low += (noise() - low) * cutoff;
    return low * Math.sin(Math.PI * p) ** 2 * 0.22;
  });
};
const scratch = (frame) => {
  let low = 0;
  add(f(frame), 0.11, (t) => {
    low += (noise() - low) * 0.35;
    return low * Math.sin((Math.PI * t) / 0.11) * 0.11;
  }, 0.35);
};

// Hook: each chore struck out.
for (let i = 0; i < 8; i++) scratch(52 + i * 4);
// Logo: the six verbs.
['D5', 'E5', 'F#5', 'A5', 'B5', 'D6'].forEach((note, i) => blip(96 + 40 + i * 4, note, 0.5));
// Scene changes.
for (const frame of [172, 298, 404, 540, 771, 922, 1108, 1259, 1455]) whoosh(frame);
// Dispatch: pick prod-release, then dispatch with ⌘↩.
click(404 + 36);
click(404 + 110);
// Pipeline (starts at 540): approve, each job done, all done.
click(540 + 40);
chime(540 + 42, ['D6', 'A6'], 0.6);
[72, 94, 96, 168, 182, 198, 206].forEach((frame, i) => blip(540 + frame, ['A5', 'B5', 'B5', 'C#6', 'D6', 'E6', 'F#6'][i], 0.45));
chime(540 + 224, ['D6', 'F#6', 'A6'], 0.9);
// Runners (starts at 771): install, pair, install the service; the rows land, the Linux runner joins and takes the Android build.
typing(771 + 8, 82, 110);
enter(771 + 32);
typing(771 + 44, 72, 110);
enter(771 + 68);
typing(771 + 82, 25, 80);
enter(771 + 92);
[70, 76].forEach((frame) => blip(771 + frame, 'B5', 0.3));
chime(771 + 92, ['A5', 'D6'], 0.6);
blip(771 + 112, 'E6', 0.45);
// Stores (starts at 922): each step, both live, merge.
[16, 26, 70, 84, 100].forEach((frame, i) => blip(922 + frame, ['F#5', 'A5', 'B5', 'C#6', 'D6'][i], 0.4));
chime(922 + 112, ['D6', 'F#6', 'A6', 'D7'], 1);
click(922 + 140);
chime(922 + 144, ['G5', 'D6'], 0.6);
// CLI (starts at 1108).
typing(1108 + 10, 96, 66);
enter(1108 + 58);
typing(1108 + 92, 31, 50);
enter(1108 + 112);
// Agent (starts at 1259).
typing(1259 + 6, 78, 80);
enter(1259 + 38);
typing(1259 + 50, 6, 30);
enter(1259 + 58);
typing(1259 + 66, 34, 40);
enter(1259 + 102);
[106, 116, 128, 140].forEach((frame) => blip(1259 + frame, 'E6', 0.3));
chime(1259 + 154, ['E6', 'C#6'], 0.8);
// Features: tiles land.
for (let i = 0; i < 6; i++) blip(1455 + 16 + i * 5, ['D5', 'F#5', 'A5', 'B5', 'C#6', 'E6'][i], 0.25);
// Outro.
chime(1576 + 44, ['D6', 'A6'], 0.7);

// ---- Master --------------------------------------------------------------------------------
let peak = 0;
for (let i = 0; i < LENGTH; i++) {
  const t = i / RATE;
  const fade = Math.min(1, t / 0.15) * Math.min(1, (END - t) / 1.2);
  L[i] = Math.tanh(L[i] * 1.1) * fade;
  R[i] = Math.tanh(R[i] * 1.1) * fade;
  peak = Math.max(peak, Math.abs(L[i]), Math.abs(R[i]));
}
const scale = 0.89 / peak;
const data = Buffer.alloc(44 + LENGTH * 4);
data.write('RIFF', 0);
data.writeUInt32LE(36 + LENGTH * 4, 4);
data.write('WAVEfmt ', 8);
data.writeUInt32LE(16, 16);
data.writeUInt16LE(1, 20);
data.writeUInt16LE(2, 22);
data.writeUInt32LE(RATE, 24);
data.writeUInt32LE(RATE * 4, 28);
data.writeUInt16LE(4, 32);
data.writeUInt16LE(16, 34);
data.write('data', 36);
data.writeUInt32LE(LENGTH * 4, 40);
for (let i = 0; i < LENGTH; i++) {
  data.writeInt16LE(Math.round(L[i] * scale * 32767), 44 + i * 4);
  data.writeInt16LE(Math.round(R[i] * scale * 32767), 46 + i * 4);
}
const out = join(dirname(fileURLToPath(import.meta.url)), '..', 'public', 'audio', 'soundtrack.wav');
mkdirSync(dirname(out), {recursive: true});
writeFileSync(out, data);
console.log(`Wrote ${out} (${(LENGTH / RATE).toFixed(2)} s, peak ${peak.toFixed(2)} before normalising)`);
