import Foundation

public struct AudioSettings: Codable, Sendable, Equatable {
    /// Decibels, -12...12.
    public var bass: Float = 0
    public var mid: Float = 0
    public var treble: Float = 0
    /// 0...1: lifts the speech band and the centre of the stereo picture.
    public var dialogue: Float = 0
    /// 0...1: wider stereo image (virtual surround).
    public var surround: Float = 0
    /// 0...1: quiet parts louder, loud parts softer.
    public var night: Float = 0
    public var spatial = true

    public init(bass: Float = 0, mid: Float = 0, treble: Float = 0, dialogue: Float = 0,
                surround: Float = 0, night: Float = 0) {
        self.bass = bass
        self.mid = mid
        self.treble = treble
        self.dialogue = dialogue
        self.surround = surround
        self.night = night
    }

    public var isNeutral: Bool {
        bass == 0 && mid == 0 && treble == 0 && dialogue == 0 && surround == 0 && night == 0
    }

    public static let presets: [(id: String, english: String, arabic: String, settings: AudioSettings)] = [
        ("flat", "Flat", "بدون تعديل", AudioSettings()),
        ("cinema", "Cinema", "سينما", AudioSettings(bass: 4, treble: 2, surround: 0.45)),
        ("dialogue", "Clear speech", "حوار واضح", AudioSettings(bass: -3, mid: 2, dialogue: 0.8)),
        ("gaming", "Gaming", "ألعاب", AudioSettings(bass: 2, treble: 4, surround: 0.7)),
        ("night", "Night", "ليلي", AudioSettings(bass: -4, dialogue: 0.4, night: 0.8)),
        ("music", "Music", "موسيقى", AudioSettings(bass: 3, treble: 3, surround: 0.2))
    ]
}

/// Second-order filter (RBJ cookbook).
public struct Biquad: Sendable, Equatable {
    var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    private var z1: Float = 0, z2: Float = 0

    public init() {}

    public enum Shape: Sendable { case lowShelf, peak, highShelf }

    public init(_ shape: Shape, frequency: Float, gain: Float, q: Float = 0.707, sampleRate: Float) {
        let a = powf(10, gain / 40)
        let w = 2 * Float.pi * min(frequency, sampleRate * 0.45) / sampleRate
        let cosw = cosf(w), sinw = sinf(w)
        let alpha = sinw / (2 * q)
        var n0: Float, n1: Float, n2: Float, d0: Float, d1: Float, d2: Float
        switch shape {
        case .peak:
            n0 = 1 + alpha * a; n1 = -2 * cosw; n2 = 1 - alpha * a
            d0 = 1 + alpha / a; d1 = -2 * cosw; d2 = 1 - alpha / a
        case .lowShelf:
            let s = 2 * sqrtf(a) * alpha
            n0 = a * ((a + 1) - (a - 1) * cosw + s)
            n1 = 2 * a * ((a - 1) - (a + 1) * cosw)
            n2 = a * ((a + 1) - (a - 1) * cosw - s)
            d0 = (a + 1) + (a - 1) * cosw + s
            d1 = -2 * ((a - 1) + (a + 1) * cosw)
            d2 = (a + 1) + (a - 1) * cosw - s
        case .highShelf:
            let s = 2 * sqrtf(a) * alpha
            n0 = a * ((a + 1) + (a - 1) * cosw + s)
            n1 = -2 * a * ((a - 1) + (a + 1) * cosw)
            n2 = a * ((a + 1) + (a - 1) * cosw - s)
            d0 = (a + 1) - (a - 1) * cosw + s
            d1 = 2 * ((a - 1) - (a + 1) * cosw)
            d2 = (a + 1) - (a - 1) * cosw - s
        }
        b0 = n0 / d0; b1 = n1 / d0; b2 = n2 / d0; a1 = d1 / d0; a2 = d2 / d0
    }

    /// Keeps the filter memory when settings change during playback.
    public mutating func adopt(_ other: Biquad) {
        b0 = other.b0; b1 = other.b1; b2 = other.b2; a1 = other.a1; a2 = other.a2
    }

    @inline(__always)
    public mutating func run(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}

/// Processes stereo or mono float audio in place. Not thread safe: one instance per audio tap.
public struct AudioChain: Sendable {
    private var sampleRate: Float
    private var left = [Biquad](repeating: Biquad(), count: 4)
    private var right = [Biquad](repeating: Biquad(), count: 4)
    private var settings = AudioSettings()
    private var envelope: Float = 0

    public init(sampleRate: Float) {
        self.sampleRate = sampleRate
    }

    public mutating func update(_ new: AudioSettings) {
        guard new != settings else { return }
        settings = new
        let filters = [
            Biquad(.lowShelf, frequency: 150, gain: new.bass, sampleRate: sampleRate),
            Biquad(.peak, frequency: 900, gain: new.mid, q: 0.8, sampleRate: sampleRate),
            Biquad(.highShelf, frequency: 6000, gain: new.treble, sampleRate: sampleRate),
            Biquad(.peak, frequency: 2500, gain: new.dialogue * 6, q: 0.9, sampleRate: sampleRate)
        ]
        for i in 0..<4 {
            left[i].adopt(filters[i])
            right[i].adopt(filters[i])
        }
    }

    public mutating func process(left l: UnsafeMutablePointer<Float>, right r: UnsafeMutablePointer<Float>?,
                                 count: Int, stride: Int = 1) {
        if settings.isNeutral { return }
        // Headroom for the boosts.
        let boost = max(settings.bass, settings.mid, settings.treble, settings.dialogue * 6, 0)
        let preGain = powf(10, -boost / 40)
        let attack: Float = 0.01, release: Float = 0.0005
        for n in 0..<count {
            let index = n * stride
            var a = l[index] * preGain
            var b = r.map { $0[index] * preGain } ?? a
            for i in 0..<4 {
                a = left[i].run(a)
                b = right[i].run(b)
            }
            if r != nil, settings.surround > 0 || settings.dialogue > 0 {
                var centre = (a + b) * 0.5
                var side = (a - b) * 0.5
                centre *= 1 + settings.dialogue * 0.25
                side *= 1 + settings.surround * 0.9 - settings.dialogue * 0.3
                a = centre + side
                b = centre - side
            }
            if settings.night > 0 {
                let level = max(abs(a), abs(b))
                envelope += (level - envelope) * (level > envelope ? attack : release)
                let threshold: Float = 0.12
                var gain: Float = 1 + settings.night * 0.8
                if envelope > threshold {
                    gain *= powf(envelope / threshold, -0.6 * settings.night)
                }
                a *= gain
                b *= gain
            }
            l[index] = max(min(a, 1), -1)
            r?[index] = max(min(b, 1), -1)
        }
    }
}
