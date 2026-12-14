import Foundation

/// How strongly each part of a format's look is laid on. 1 is the machine as it was;
/// 0 takes that part away, 2 doubles it.
struct LookTweaks: Codable, Hashable {
    /// Noise, dropouts, the head-switch band, wobble, the pocket camera's crunch.
    var wear: Float = 1
    /// The colour smearing sideways and lagging behind.
    var bleed: Float = 1
    /// Blur and bloom.
    var softness: Float = 1
    /// How much colour there is.
    var colour: Float = 1
    /// Warmer (+) or cooler (-), added to the format's own cast.
    var warmth: Float = 0
    /// The date in the corner.
    var stamp = true

    static let standard = LookTweaks()

    /// Keeps every value in range, whatever was decoded.
    var safe: LookTweaks {
        func clamp(_ v: Float, _ lo: Float, _ hi: Float, _ d: Float) -> Float { v.isFinite ? max(lo, min(v, hi)) : d }
        var t = self
        t.wear = clamp(wear, 0, 2, 1)
        t.bleed = clamp(bleed, 0, 2, 1)
        t.softness = clamp(softness, 0, 2, 1)
        t.colour = clamp(colour, 0, 2, 1)
        t.warmth = clamp(warmth, -1, 1, 0)
        return t
    }

    func apply(_ base: LookParams) -> LookParams {
        let t = safe
        var p = base
        p.noise *= t.wear
        p.chromaNoise *= t.wear
        p.dropout *= t.wear
        p.headSwitch *= t.wear
        p.wobble *= t.wear
        p.crunch = min(p.crunch * t.wear, 1)
        p.chromaBlur *= t.bleed
        p.chromaShift *= t.bleed
        p.chromaLag = min(p.chromaLag * t.bleed, 0.9)
        p.lumaBlur *= t.softness
        p.blockSoft = min(p.blockSoft * t.softness, 1)
        p.bloom *= t.softness
        p.saturation *= t.colour
        p.warmth += t.warmth * 0.8
        return p
    }
}

/// What a clip looks like: one of the formats with its tweaks, or the original as shot.
struct ClipLook: Codable, Hashable {
    /// nil: the original, no look at all.
    var format: TapeFormat?
    var tweaks = LookTweaks()
}
