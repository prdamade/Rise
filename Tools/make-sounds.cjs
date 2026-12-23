// Run from the repository root with node Tools/make-sounds.cjs.
// Original synthesized alarm sounds. No recordings or samples are used.
const fs = require('node:fs')
const rate = 22050, TAU = Math.PI * 2
let seed = 7
const rnd = () => ((seed = (seed * 1664525 + 1013904223) >>> 0) / 4294967296) * 2 - 1
const hz = n => 440 * 2 ** ((n - 69) / 12)

class Track {
  constructor (seconds) { this.x = new Float64Array(Math.round(seconds * rate)) }
  // Everything wraps, so the file loops without a click.
  add (start, length, f) {
    const s = Math.round(start * rate), n = Math.round(length * rate), N = this.x.length
    for (let i = 0; i < n; i++) this.x[(s + i) % N] += f(i / rate, i / n)
    return this
  }
  note (start, midi, length, gain, partials, attack = 0.005) {
    const f0 = hz(midi)
    return this.add(start, length, t => {
      const a = Math.min(1, t / attack, (length - t) / 0.03)
      return partials.reduce((v, [ratio, g, decay]) =>
        f0 * ratio < rate * 0.45 ? v + g * Math.exp(-decay * t) * Math.sin(TAU * f0 * ratio * t) : v, 0) * a * gain
    })
  }
  save (id) {
    const peak = this.x.reduce((m, v) => Math.max(m, Math.abs(v)), 0)
    const wav = Buffer.alloc(44 + this.x.length * 2)
    wav.write('RIFF'); wav.writeUInt32LE(36 + this.x.length * 2, 4); wav.write('WAVEfmt ', 8)
    wav.writeUInt32LE(16, 16); wav.writeUInt16LE(1, 20); wav.writeUInt16LE(1, 22)
    wav.writeUInt32LE(rate, 24); wav.writeUInt32LE(rate * 2, 28); wav.writeUInt16LE(2, 32); wav.writeUInt16LE(16, 34)
    wav.write('data', 36); wav.writeUInt32LE(this.x.length * 2, 40)
    this.x.forEach((v, i) => wav.writeInt16LE(Math.round(v / peak * 0.89 * 32767), 44 + i * 2))
    fs.writeFileSync(`Rise/Resources/Sounds/${id}.wav`, wav)
  }
}
const mallet = [[1, 1, 6], [4, 0.35, 14], [10, 0.1, 30]]
const glass = [[1, 1, 2.2], [2.76, 0.5, 3.5], [5.4, 0.25, 6]]
const pluck = [[1, 1, 3], [2, 0.5, 4.5], [3, 0.3, 6], [4, 0.18, 8]]
const organ = [[1, 1, 0], [2, 0.5, 0], [3, 0.25, 0], [4, 0.2, 0]]
const pad = [[1, 1, 0], [1.004, 0.8, 0], [2, 0.3, 0], [0.5, 0.4, 0]]
const seq = (len, step, notes, fn) => { const t = new Track(len); for (let i = 0; i * step < len - 1e-6; i++) { const n = notes[i % notes.length]; if (n != null) fn(t, i * step, n, i) } return t }
const square = (f, t, duty = 0.5) => ((f * t) % 1) < duty ? 1 : -1
const noise = (t, start, len, gain, decay) => t.add(start, len, s => rnd() * gain * Math.exp(-decay * s) * Math.min(1, s / 0.002))

// Classic
seq(6, 0.5, [84, 84, null, 84], (t, s, n) => t.note(s, n, 0.35, 1, organ)).save('kitchen')
seq(8, 0.125, [76, 81, 76, 81, 76, 81, 76, 81, 76, 81, 76, 81, null, null, null, null], (t, s, n) => t.note(s, n, 0.4, 1, glass)).save('rotary')
seq(8, 1, [79, 76, 72, 67, 67, 72, 76, 79], (t, s, n) => t.note(s, n, 2.6, 1, glass)).save('clocktower')
seq(6, 0.25, [88, null, 88, null, 91, null, null, null], (t, s, n) => t.add(s, 0.12, u => square(hz(n), u) * Math.min(1, u / 0.002, (0.12 - u) / 0.004))).save('oven')
// Gentle
seq(9.6, 0.3, [60, 67, 72, 76, 79, 76, 72, 67, 65, 69, 72, 77, 81, 77, 72, 69], (t, s, n) => t.note(s, n, 2, 0.8, pluck)).save('strings')
seq(12, 0.75, [72, 79, 76, 84, 74, 81, 77, 86], (t, s, n) => t.note(s, n, 3, 1, glass, 0.02)).save('glassbowl')
{ const t = new Track(12); [[57, 64, 69, 73], [53, 60, 65, 69], [55, 62, 67, 71]].forEach((c, i) => c.forEach(n => t.add(i * 4, 5.5, (u, k) => pad.reduce((v, [r, g]) => v + g * Math.sin(TAU * hz(n) * r * u), 0) * Math.sin(Math.PI * k) ** 1.5 * 0.4))); t.save('warmlight') }
seq(9.6, 0.4, [67, 71, 74, 79, 78, 74, 71, null, 64, 67, 71, 76, 74, 71, 67, null, 60, 64, 67, 72, 71, 67, 64, null], (t, s, n) => t.note(s, n, 1.2, 1, mallet)).save('kalimba')
// Nature
{ const t = new Track(12); for (let i = 0; i < 26; i++) { const s = (i * 0.457 + (i % 3) * 0.05) % 12, f = 2300 + (i * 377) % 1500; t.add(s, 0.3, (u, k) => Math.sin(TAU * (f * u + 420 * Math.sin(TAU * 17 * u) / (TAU * 17) * 2)) * Math.sin(Math.PI * k) ** 2 * (0.4 + (i % 4) * 0.2)) } t.save('garden') }
{ const t = new Track(12); for (let k = 0; k < 3; k++) for (let j = 0; j < 9; j++) t.add(k * 4 + j * 0.055 + (j % 2) * 0.004, 0.045, (u, q) => Math.sin(TAU * 4300 * u) * Math.sin(Math.PI * q)); for (let k = 0; k < 6; k++) for (let j = 0; j < 4; j++) t.add(k * 2 + 1.1 + j * 0.075, 0.05, (u, q) => Math.sin(TAU * 3700 * u) * Math.sin(Math.PI * q) * 0.6); t.save('crickets') }
{ const t = new Track(10); [0, 5].forEach(o => [[0, 0.22, 520, 760], [0.28, 0.2, 700, 900], [0.52, 0.32, 820, 1050], [0.88, 0.95, 1000, 560]].forEach(([s, l, a, b]) => { let ph = 0; t.add(o + s, l, (u, k) => { ph += (a + (b - a) * k) / rate; const w = ph % 1; return (Math.sin(TAU * w) + 0.7 * Math.sin(2 * TAU * w) + 0.5 * Math.sin(3 * TAU * w) + 0.3 * Math.sin(5 * TAU * w)) * Math.sin(Math.PI * Math.min(1, k * 1.02)) ** 0.5 }) })); t.save('rooster') }
{ const t = new Track(12); let lp = 0; t.add(0, 12, u => { lp += (rnd() - lp) * 0.06; return lp * (0.5 + 0.3 * Math.sin(TAU * u / 4)) }); [0.8, 3.1, 5.2, 7.7, 9.9].forEach((s, i) => t.note(s, 74 + [0, 3, 7, 5, 10][i], 3, 0.35, glass)); t.save('windchime') }
// Electronic
seq(8, 0.25, [48, 60, 55, 60, 51, 63, 58, 63, 53, 65, 60, 65, 55, 67, 62, 67], (t, s, n) => t.add(s, 0.24, u => square(hz(n), u, 0.3) * Math.exp(-7 * u) + 0.6 * square(hz(n + 12), u, 0.2) * Math.exp(-12 * u))).save('neon')
{ const t = seq(8, 0.5, [36, 36, 39, 41], (q, s, n) => q.note(s, n, 0.45, 1.1, [[1, 1, 2], [2, 0.7, 3], [3, 0.4, 5]])); for (let i = 0; i < 16; i++) { t.add(i * 0.5, 0.25, u => Math.sin(TAU * (50 * u + 6 * (1 - Math.exp(-30 * u)))) * Math.exp(-14 * u) * 1.6); noise(t, i * 0.5 + 0.25, 0.08, 0.5, 45) } t.save('nightdrive') }
seq(8, 0.125, [72, 76, 79, 84, 79, 76, 72, 67, 74, 77, 81, 86, 81, 77, 74, 69], (t, s, n) => t.add(s, 0.12, u => (Math.sin(TAU * hz(n) * u + 2.5 * Math.exp(-18 * u) * Math.sin(TAU * hz(n) * 2 * u))) * Math.min(1, u / 0.003) * Math.exp(-9 * u))).save('glitter')
{ const t = new Track(8); for (let i = 0; i < 8; i++) { let ph = 0; t.add(i, 0.7, (u, k) => { ph += (260 + 1500 * k * k) / rate; return Math.sin(TAU * ph) * Math.sin(Math.PI * k) ** 0.6 }) } t.save('liftoff') }
// Loud
{ const t = new Track(6); for (let i = 0; i < 24; i++) t.add(i * 0.25, 0.17, u => (square(i % 2 ? 1480 : 1110, u) + 0.6 * square(i % 2 ? 2960 : 2220, u, 0.25)) * Math.min(1, u / 0.001, (0.17 - u) / 0.003)); t.save('evacuate') }
{ const t = new Track(8); for (let i = 0; i < 4; i++) t.add(i * 2, 1.5, (u, k) => [196, 247, 294, 392].reduce((v, f) => v + ((f * u) % 1 - 0.5) * 2, 0) * Math.min(1, u / 0.05, (1.5 - u) / 0.08)); t.save('trainhorn') }
{ const t = new Track(8); let ph = 0; t.add(0, 8, u => { ph += (900 + 600 * Math.sin(TAU * u * 4)) / rate; const w = ph % 1; return (w < 0.5 ? 1 : -1) + 0.5 * Math.sin(TAU * 3 * w) }); t.save('yelp') }
{ const t = new Track(8); for (let b = 0; b < 4; b++) for (const h of [0, 0.25, 0.5, 0.75, 1, 1.125, 1.25, 1.5]) { noise(t, b * 2 + h, 0.16, 1, 22); t.add(b * 2 + h, 0.16, u => Math.sin(TAU * 190 * u) * Math.exp(-20 * u)) } t.save('drumline') }
{ const t = new Track(8); for (let i = 0; i < 64; i++) t.note(i * 0.125, i % 2 ? 93 : 89, 0.3, 1, [[1, 1, 5], [2.4, 0.8, 7], [3.9, 0.5, 9]]); t.save('schoolbell') }
