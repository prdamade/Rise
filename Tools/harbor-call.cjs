// Run from the repository root with node Tools/harbor-call.cjs.
// Preserve the file name for existing alarm schedules. No input recordings.
const fs = require('node:fs')
const rate = 44100, frames = 4 * rate
const wav = Buffer.alloc(44 + frames * 2)
wav.write('RIFF')
wav.writeUInt32LE(36 + frames * 2, 4)
wav.write('WAVEfmt ', 8)
wav.writeUInt32LE(16, 16)
wav.writeUInt16LE(1, 20)
wav.writeUInt16LE(1, 22)
wav.writeUInt32LE(rate, 24)
wav.writeUInt32LE(rate * 2, 28)
wav.writeUInt16LE(2, 32)
wav.writeUInt16LE(16, 34)
wav.write('data', 36)
wav.writeUInt32LE(frames * 2, 40)
const notes = [[0, 0.49, 329.63], [0.66, 0.49, 493.88], [1.34, 1.9, 587.33]]
for (let i = 0; i < frames; i++) {
  for (const [start, length, pitch] of notes) {
    const t = i / rate - start
    if (t < 0 || t >= length) continue
    const env = Math.min(1, t / 0.032, (length - t) / 0.15)
    const phase = 2 * Math.PI * pitch * t
    const tone = Math.sin(phase) + 0.52 * Math.sin(1.5 * phase)
      + 0.32 * Math.sin(2 * phase) + 0.16 * Math.sin(3 * phase)
    wav.writeInt16LE(Math.round(14700 * env * tone), 44 + i * 2)
  }
}
fs.writeFileSync('Rise/Resources/Sounds/airraid.wav', wav)
