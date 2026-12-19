import Foundation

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
        dt = 1 / sampleRate
        attack = Float(1 / (sampleRate * 0.24))
    }

    private var b0: Float = 0, b1: Float = 0, b2: Float = 0, b3: Float = 0, b4: Float = 0, b5: Float = 0, b6: Float = 0
    private var brown: Float = 0
    private var t: Double = 0
    private var drop: Float = 0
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
            return pink(w) * 0.8
        case .brown:
            return brownStep(w) * 0.8
        case .rain:
            // Pink bed plus random droplets.
            if white() > 0.9993 { drop = 0.6 + 0.4 * abs(white()) }
            drop *= 0.992
            lp += 0.35 * (w - lp)
            return pink(w) * 0.55 + (w - lp) * drop * 0.5
        case .ocean:
            // Brown noise swelling on a ~9 second wave.
            let swell = Float(0.5 + 0.5 * sin(2 * Double.pi * t / 9.0))
            let env = 0.25 + 0.75 * swell * swell
            return (brownStep(w) * 0.7 + pink(w) * 0.25) * env
        case .fan:
            lp += 0.08 * (w - lp)
            let hum = Float(sin(2 * Double.pi * 60 * t)) * 0.02
            return lp * 1.6 + hum
        case .white:
            return w * 0.35
        case .creek: return creek(w)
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

    private func creek(_ w: Float) -> Float {
        // Flowing hiss and short rising bubbles of different sizes.
        lp += 0.32 * (w - lp)
        deep += 0.055 * (lp - deep)
        if t >= nextEvent {
            eventStart = t
            nextEvent = t + random(0.035, 0.18)
            eventPitch = random(360, 1550)
            eventLevel = Float(random(0.03, 0.12))
        }
        let age = t - eventStart
        let bubble = wave(eventPitch * age * (1 + 3.2 * age))
        let envelope = Float(min(1, age * 300) * exp(-85 * age))
        return pink(w) * 0.28 + (lp - deep) * 0.32 + bubble * envelope * eventLevel
    }

    private func wind(_ w: Float) -> Float {
        // Slow, independent gusts change both the level and the cutoff.
        let gust = 0.54 + 0.25 * wave(t / 11) + 0.18 * wave(t / 6.35)
        lp += (0.024 + 0.082 * gust) * (w - lp)
        deep += 0.012 * (lp - deep)
        return (lp - deep) * (0.54 + gust * 0.85) + pink(w) * 0.1
    }

    private func storm(_ w: Float) -> Float {
        // Rain with softened, low rolls of distant thunder.
        if t >= nextEvent {
            eventStart = t
            nextEvent = t + random(12, 27)
            eventLevel = Float(random(0.72, 1))
        }
        let age = t - eventStart
        let rumble = Float(min(1, age / 1.2) * exp(-0.38 * age))
        let flutter = 0.88 + 0.17 * wave(age * 1.4) + 0.1 * wave(age * 2.6)
        lp += 0.018 * (w - lp)
        deep += 0.016 * (lp - deep)
        return pink(w) * 0.46 + (lp - w) * 0.03 + deep * 5.7 * flutter * rumble * eventLevel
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
        let near = chirp(t, 3180) * (0.035 + 0.015 * wave(t / 9))
        let far = chirp(t * 0.87 + 0.64, 4200) * 0.022
        return brownStep(w) * 0.25 + pink(w) * 0.14 + near + far
    }

    private func fireplace(_ w: Float) -> Float {
        if t >= nextEvent {
            eventStart = t
            nextEvent = t + random(0.022, 0.34)
            eventLevel = Float(random(0.06, 0.3))
            eventPitch = random(95, 390)
        }
        let age = t - eventStart
        let crackle = eventLevel * Float(exp(-age * eventPitch))
        lp += 0.14 * (w - lp)
        let embers = 0.32 + 0.06 * wave(t / 3.7) + 0.04 * wave(t / 1.8)
        return brownStep(w) * embers + lp * 0.17 + (w - lp) * crackle
    }

    private func train(_ w: Float) -> Float {
        lp += 0.051 * (w - lp)
        deep += 0.015 * (lp - deep)
        let travel = t + 0.054 * sin(t * 0.51)
        let cycle = travel.truncatingRemainder(dividingBy: 0.92)
        let age = cycle < 0.19 ? cycle : cycle - 0.19
        let wheels = Float(min(1, age * 95) * exp(-age * 21))
        let rails = wave(86 * travel) * 0.034 + wave(172.2 * travel) * 0.014
        return (lp + deep) * 0.49 + rails + (0.31 * wave(age * 128) + lp) * wheels * 0.55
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
            let envelope = min(1, age * (bell ? 19 : 13)) * exp(-age * 0.8) * min(1, 6 - age)
            let body = sin(p) + 0.4 * sin(p * 1.002)
            let overtones = bell ? sin(p * 2.71) + 0.38 * sin(p * 4.06) : sin(2 * p) + 0.35 * sin(3 * p)
            return level * Float(envelope * (body + 0.24 * exp(-age * 1.6) * overtones))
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
            let tone = Tone(start: t, pitch: pitch * (bell ? 2 : 1), level: Float(random(0.135, 0.19)))
            switch voiceIndex {
            case 0: voices.0 = tone
            case 1: voices.1 = tone
            default: voices.2 = tone
            }
            voiceIndex = (voiceIndex + 1) % 3
            nextEvent = t + (bell ? random(2.1, 4.2) : random(2, 2.8))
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
