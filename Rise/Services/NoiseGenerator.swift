import Foundation
import os

enum SleepSound: String, CaseIterable, Identifiable {
    case white, pink, brown
    case rain, ocean, creek
    case wind, storm, crickets
    case fan, fireplace, train
    case chimes, keys, drift
    var id: String { rawValue }
    var title: String {
        switch self {
        case .white: return "White Noise"
        case .pink: return "Pink Noise"
        case .brown: return "Brown Noise"
        case .rain: return "Rain"
        case .ocean: return "Ocean"
        case .fan: return "Fan"
        case .creek: return "Creek"
        case .wind: return "Wind"
        case .storm: return "Thunder"
        case .crickets: return "Crickets"
        case .fireplace: return "Fireplace"
        case .train: return "Night Train"
        case .chimes: return "Chimes"
        case .keys: return "Soft Keys"
        case .drift: return "Drift"
        }
    }
    var icon: String {
        switch self {
        case .white: return "waveform"
        case .pink: return "waveform.path"
        case .brown: return "water.waves"
        case .rain: return "cloud.rain.fill"
        case .ocean: return "beach.umbrella.fill"
        case .fan: return "fan.fill"
        case .creek: return "drop.fill"
        case .wind: return "wind"
        case .storm: return "cloud.bolt.rain.fill"
        case .crickets: return "moon.stars.fill"
        case .fireplace: return "flame.fill"
        case .train: return "tram.fill"
        case .chimes: return "bell.fill"
        case .keys: return "pianokeys"
        case .drift: return "sparkles"
        }
    }
}

/// Noise synthesis. Only touched from the audio thread after setup.
final class NoiseGenerator: @unchecked Sendable {
    private let kind: SleepSound
    private let dt: Double
    private let attack: Float
    private var gain: Float = 0

    init(_ kind: SleepSound, sampleRate: Double) {
        self.kind = kind
        // Independent streams keep simultaneous noise sources from reinforcing each other.
        seed &+= UInt32(SleepSound.allCases.firstIndex(of: kind) ?? 0) &* 97_123
        dt = 1 / sampleRate
        attack = Float(1 / (sampleRate * 0.24))
    }

    private var b0: Float = 0, b1: Float = 0, b2: Float = 0, b3: Float = 0, b4: Float = 0, b5: Float = 0, b6: Float = 0
    private var brown: Float = 0
    private var t: Double = 0
    private var phase = 0.0
    private var noteIndex = 0
    private var drip = (Droplet(), Droplet(), Droplet())
    private var lp: Float = 0
    private var seed: UInt32 = 22_222

    private func white() -> Float {
        // xorshift: fast and allocation-free for the audio thread
        seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
        return Float(seed) / Float(UInt32.max) * 2 - 1
    }

    private func pink(_ w: Float) -> Float {
        b0 = 0.99886 * b0 + w * 0.0555179
        b1 = 0.99332 * b1 + w * 0.0750759
        b2 = 0.96900 * b2 + w * 0.1538520
        b3 = 0.86650 * b3 + w * 0.3104856
        b4 = 0.55000 * b4 + w * 0.5329522
        b5 = -0.7616 * b5 - w * 0.0168980
        let out = b0 + b1 + b2 + b3 + b4 + b5 + b6 + w * 0.5362
        b6 = w * 0.115926
        return out * 0.11
    }

    private func brownStep(_ w: Float) -> Float {
        brown = (brown + 0.02 * w) / 1.02
        return brown * 3.5
    }

    private var deep: Float = 0
    private var nextEvent = 0.0
    private var eventStart = 0.0
    private var eventPitch = 0.0
    private var eventLevel: Float = 0
    private var voices = (Tone(), Tone(), Tone())
    private var voiceIndex = 0

    func next() -> Float {
        let w = white()
        t += dt
        gain = min(1, gain + attack)
        return gain * max(-0.98, min(0.98, sample(w)))
    }

    private func sample(_ w: Float) -> Float {
        switch kind {
        case .pink:
            // Emphasize the middle octaves between bright white and deep brown.
            let noise = pink(w)
            lp += 0.39 * (noise - lp)
            return lp * 0.74
        case .brown:
            deep += 0.019 * (brownStep(w) - deep)
            return deep * 1.08
        case .rain, .creek: return droplets(w, rain: kind == .rain)
        case .ocean:
            // Each breaker rises quickly, folds into foam, then recedes slowly.
            let cycle = (t / 7.8).truncatingRemainder(dividingBy: 1)
            let breaker = Float(min(1, cycle / 0.28) * exp(-max(0, cycle - 0.28) * 5))
            let foam = Float(exp(-pow((cycle - 0.39) * 6, 2)))
            lp += 0.2 * (w - lp)
            deep += 0.012 * (lp - deep)
            return deep * (0.54 + 2.8 * breaker) + (lp - deep) * (0.065 + 0.57 * foam)
        case .fan:
            // Motor, blade pass, and air from a rotating desk fan.
            lp += 0.12 * (w - lp)
            let motor = wave(92 * t) * 0.09 + wave(184.3 * t) * 0.048
            let blades = 0.22 + 0.047 * wave(23 * t)
            return motor + (lp + 0.10 * wave(276 * t)) * blades
        case .white:
            return w * 0.23
        case .wind: return wind(w)
        case .storm: return storm(w)
        case .crickets: return crickets(w)
        case .fireplace: return fireplace(w)
        case .train: return train(w)
        case .chimes, .keys: return melody()
        case .drift: return drift()
        }
    }

    private func random(_ low: Double, _ high: Double) -> Double {
        low + (high - low) * (Double(white()) + 1) * 0.5
    }

    private func wave(_ cycles: Double) -> Float {
        Float(sin(2 * Double.pi * cycles))
    }

    // Three staggered voices create individual impacts over a much quieter bed.
    // Rain taps a surface, while creek bubbles glide up in pitch as they rise.
    private struct Droplet {
        var start = -1.0
        var pitch = 0.0
        var level: Float = 0

        func sample(_ time: Double, rain: Bool, noise: Float) -> Float {
            let age = time - start
            guard age < 0.15 else { return 0 }
            let envelope = Float(min(1, age * 950) * exp(-(rain ? 106 : 47) * age))
            let cycles = pitch * age * (rain ? 1 : (1 + 4 * age))
            let tone = Float(sin(2 * Double.pi * cycles))
            let tap = rain ? 0.36 * tone + 0.48 * noise : tone
            return level * envelope * tap
        }
    }

    private func droplets(_ w: Float, rain: Bool) -> Float {
        if t >= nextEvent {
            let pitch = rain ? random(525, 2800) : random(240, 1040)
            let note = Droplet(start: t, pitch: pitch, level: Float(random(0.065, 0.24)))
            switch voiceIndex {
            case 0: drip.0 = note
            case 1: drip.1 = note
            default: drip.2 = note
            }
            voiceIndex = (voiceIndex + 1) % 3
            nextEvent = t + (rain ? random(0.004, 0.054) : random(0.017, 0.086))
        }
        lp += 0.22 * (w - lp)
        let drops = drip.0.sample(t, rain: rain, noise: w) + drip.1.sample(t, rain: rain, noise: w)
            + drip.2.sample(t, rain: rain, noise: w)
        if rain { return 0.052 * (w - lp) + pink(w) * 0.19 + drops }
        return lp * 0.145 + brownStep(w) * 0.13 + drops
    }

    private func wind(_ w: Float) -> Float {
        let gust = 0.5 + 0.27 * wave(t / 8.7) + 0.21 * wave(t / 4.75)
        lp += (0.014 + 0.035 * gust) * (w - lp)
        deep += 0.009 * (lp - deep)
        // A breathy, wandering whistle swells only at the top of each gust.
        phase += dt * (216 + 93 * Double(gust) + 33 * Double(lp))
        let whistle = 0.087 * wave(phase) + 0.032 * wave(phase * 1.491)
        return (lp - deep) * (0.22 + gust) + whistle * gust * gust
    }

    private func storm(_ w: Float) -> Float {
        if t >= nextEvent {
            eventStart = t
            nextEvent = t + random(8, 16)
            eventLevel = Float(random(0.76, 1))
        }
        let age = t - eventStart
        let swell = Float(min(1, age * 2.3) * exp(-0.53 * age))
        let echo = Float(exp(-pow((age - 2.3) * 1.6, 2)))
        lp += 0.028 * (w - lp)
        deep += 0.016 * (lp - deep)
        phase += dt * (49 + 32 * exp(-0.98 * age) + 108 * Double(deep))
        let bass = wave(phase) * 0.12 + wave(phase * 2.036) * 0.078
        let roll = (deep * 4.2 + bass) * (0.82 + 0.22 * wave(age * 2.1))
        return pink(w) * 0.17 + roll * (swell + 0.48 * echo) * eventLevel
    }

    private func crickets(_ w: Float) -> Float {
        // Two soft chirp patterns, a little out of step, above a bed of leaves.
        func chirp(_ time: Double, _ pitch: Double) -> Float {
            let group = time.truncatingRemainder(dividingBy: 1.74)
            guard group < 0.65 else { return 0 }
            let pulse = wave(group / 0.26)
            let trill = 0.6 + 0.4 * wave(group * 32)
            return wave(time * pitch + 0.32 * Double(wave(group * 7))) * pulse * pulse * trill
        }
        let near = chirp(t, 3180) * (0.054 + 0.021 * wave(t / 9))
        let far = chirp(t * 0.87 + 0.64, 4200) * 0.036
        return brownStep(w) * 0.13 + pink(w) * 0.08 + near + far
    }

    private func fireplace(_ w: Float) -> Float {
        if t >= nextEvent {
            eventStart = t
            nextEvent = t + random(0.035, 0.44)
            eventLevel = Float(random(0.1, 0.36))
            eventPitch = random(48, 290)
        }
        let age = t - eventStart
        let crackle = eventLevel * Float(exp(-age * eventPitch))
        lp += 0.14 * (w - lp)
        let embers = 0.21 + 0.07 * wave(t / 3.7) + 0.04 * wave(t / 1.8)
        let pop = wave(age * (170 + eventPitch)) * Float(exp(-age * 82))
        return brownStep(w) * embers + lp * 0.06 + (w - lp + pop * 0.55) * crackle
    }

    private func train(_ w: Float) -> Float {
        lp += 0.051 * (w - lp)
        deep += 0.015 * (lp - deep)
        let travel = t + 0.054 * sin(t * 0.51)
        let cycle = travel.truncatingRemainder(dividingBy: 0.92)
        let age = cycle < 0.19 ? cycle : cycle - 0.19
        let wheels = Float(min(1, age * 95) * exp(-age * 21))
        let rails = wave(86 * travel) * 0.034 + wave(172.2 * travel) * 0.014
        let clack = wave(age * 115) * 0.23 + wave(age * 396) * 0.09 + lp
        return (lp + deep) * 0.29 + rails + clack * wheels * 0.85
    }

    // Three preallocated voices let notes ring out as the next note begins.
    private struct Tone {
        var start = -100.0
        var pitch = 0.0
        var level: Float = 0

        func sample(at time: Double, bell: Bool) -> Float {
            let age = time - start
            guard age < 6 else { return 0 }
            let p = age * 2 * Double.pi * pitch
            let attack = min(1, age * (bell ? 64 : 24))
            let envelope = attack * exp(-age * (bell ? 0.65 : 1.04)) * min(1, 6 - age)
            let body = sin(p) + 0.4 * sin(p * 1.002)
            let metal = 0.46 * sin(p * 2.71) + 0.23 * sin(p * 4.06) + 0.16 * sin(p * 5.42)
            let felt = 0.43 * sin(2 * p) + 0.19 * sin(3 * p) + 0.10 * sin(4.01 * p)
            let partials = bell ? metal * exp(-age * 0.6) : felt * exp(-age * 2.8)
            return level * Float(envelope * (body + partials))
        }
    }

    private func melody() -> Float {
        let bell = kind == .chimes
        if t >= nextEvent {
            let pitch: Double
            switch Int(random(0, 7)) {
            case 0: pitch = 146.83
            case 1: pitch = 185.00
            case 2: pitch = 220.00
            case 3: pitch = 246.94
            case 4: pitch = 293.66
            case 5: pitch = 329.63
            default: pitch = 369.99
            }
            // Piano follows a repeating broken chord. Bells arrive at irregular intervals.
            let piano: Double
            switch noteIndex % 8 {
            case 0: piano = 130.81
            case 1, 6: piano = 196
            case 2, 4: piano = 246.94
            case 3: piano = 329.63
            case 5: piano = 146.83
            default: piano = 220
            }
            noteIndex += 1
            let tone = Tone(start: t, pitch: bell ? pitch * 2 : piano, level: Float(random(0.12, 0.175)))
            switch voiceIndex {
            case 0: voices.0 = tone
            case 1: voices.1 = tone
            default: voices.2 = tone
            }
            voiceIndex = (voiceIndex + 1) % 3
            nextEvent = t + (bell ? random(2.1, 4.2) : (voiceIndex == 0 ? 2.1 : 1.3))
        }
        return voices.0.sample(at: t, bell: bell) + voices.1.sample(at: t, bell: bell)
            + voices.2.sample(at: t, bell: bell)
    }

    private func drift() -> Float {
        // A slowly changing D major add-nine chord.
        let root = wave(146.83 * t) * 0.096 + wave(147.01 * t) * 0.031
        let fifth = wave(220 * t) * (0.055 + 0.034 * wave(t / 17))
        let upper = wave(369.99 * t) * (0.033 + 0.029 * wave(t / 13))
        let ninth = wave(329.63 * t) * (0.026 + 0.024 * wave(t / 21))
        return root + fifth + upper + ninth
    }
}

/// One audio source for the whole mix. UI changes are copied once per render
/// buffer. The audio thread never waits on the UI or mutates UI-owned state.
final class SleepMixer: @unchecked Sendable {
    private struct Settings: Sendable {
        var gains = SIMD16<Float>(repeating: 0)
        var horn = false
    }

    private let controls = OSAllocatedUnfairLock(initialState: Settings())
    private let voices: [NoiseGenerator]
    private let train: Int
    private let dt: Double
    private let smoothing: Float
    private var target = Settings()
    private var gains = SIMD16<Float>(repeating: 0)
    private var hornTime = 0.0
    private var hornGain: Float = 0

    init(sampleRate: Double) {
        let sounds = SleepSound.allCases
        precondition(sounds.count <= 16)
        voices = sounds.map { NoiseGenerator($0, sampleRate: sampleRate) }
        train = sounds.firstIndex(of: .train)!
        dt = 1 / sampleRate
        smoothing = Float(1 - exp(-dt / 0.018))
    }

    func configure(levels: [SleepSound: Float], horn: Bool) {
        var next = Settings()
        var energy: Float = 0
        for (i, sound) in SleepSound.allCases.enumerated() {
            let level = min(1, max(0, levels[sound] ?? 0))
            next.gains[i] = level
            energy += level * level
        }
        next.gains /= max(1, sqrt(energy))
        next.horn = horn && next.gains[train] > 0
        controls.withLock { $0 = next }
    }

    func beginBuffer() {
        if let latest = controls.withLockIfAvailable({ $0 }) { target = latest }
    }

    func next() -> Float {
        var sample: Float = 0
        for i in voices.indices {
            let level = target.gains[i]
            if level == 0 && gains[i] < 0.0001 { continue }
            gains[i] += (level - gains[i]) * smoothing
            sample += gains[i] * voices[i].next()
        }
        hornGain += ((target.horn ? 1 : 0) - hornGain) * smoothing
        if hornGain > 0.0001 {
            sample += gains[train] * hornGain * horn()
        } else { hornTime = 0 }
        // Leave quiet material unchanged and smoothly limit coincident peaks.
        let excess = abs(sample) - 0.72
        guard excess > 0 else { return sample }
        let limited = 0.72 + 0.26 * tanh(excess / 0.26)
        return sample < 0 ? -limited : limited
    }

    /// Seconds from one pair of horn calls to the next. A pair lasts about 6 seconds.
    static let hornInterval = 20.0

    // Two distant calls with a soft attack and a receding pitch.
    private func horn() -> Float {
        hornTime += dt
        if hornTime >= Self.hornInterval { hornTime -= Self.hornInterval }
        let t = hornTime - 0.65
        guard t >= 0 && t < 5.8 else { return 0 }
        func call(_ age: Double, _ length: Double) -> Double {
            guard age > 0 else { return 0 }
            let attack = min(1, age / 0.38)
            let decay = exp(-max(0, age - length) * 2.6)
            return attack * attack * (3 - 2 * attack) * decay
        }
        let envelope = call(t, 1.35) + 0.74 * call(t - 2.05, 0.96)
        let phase = 2 * Double.pi * (t - 0.0026 * t * t)
        let fundamental = sin(246.94 * phase) + 0.8 * sin(311.13 * phase) + 0.7 * sin(369.99 * phase)
        let brass = 0.27 * sin(493.88 * phase) + 0.16 * sin(739.98 * phase)
        return Float((fundamental + brass) * envelope * 0.052)
    }
}
