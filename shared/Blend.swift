import Foundation

typealias RGB = SIMD3<Double>
func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
func lum(_ c: RGB) -> Double { 0.3 * c.x + 0.59 * c.y + 0.11 * c.z }
func straight(_ p: Pixel) -> RGB {
  RGB(Double(p.x), Double(p.y), Double(p.z)) / Double(max(1, p.w))
}
func pixel8(_ c: RGB, _ a: Double) -> Pixel {
  let p = SIMD4<Double>(c.x, c.y, c.z, a)
  return Pixel(clamping: SIMD4<Int>((p * 255).rounded(.toNearestOrAwayFromZero)))
}

package enum Blend: String, CaseIterable {
  case normal = "Normal"
  case multiply = "Multiply"
  case darken = "Darken"
  case burn = "Color burn"
  case screen = "Screen"
  case lighten = "Lighten"
  case dodge = "Color dodge"
  case add = "Add"
  case overlay = "Overlay"
  case soft = "Soft light"
  case hard = "Hard light"
  case difference = "Difference"
  case exclusion = "Exclusion"
  case hue = "Hue"
  case saturation = "Saturation"
  case color = "Color"
  case luminosity = "Luminosity"

  func channel(_ b: Double, _ s: Double) -> Double {
    switch self {
    case .multiply: return b * s
    case .darken: return min(b, s)
    case .burn: return b == 1 ? 1 : s == 0 ? 0 : 1 - min(1, (1 - b) / s)
    case .screen: return b + s - b * s
    case .lighten: return max(b, s)
    case .dodge: return b == 0 ? 0 : s == 1 ? 1 : min(1, b / (1 - s))
    case .add: return min(1, b + s)
    case .overlay: return Blend.hard.channel(s, b)
    case .soft:
      let d = b <= 0.25 ? ((16 * b - 12) * b + 4) * b : sqrt(b)
      return b + (2 * s - 1) * (s <= 0.5 ? b * (1 - b) : d - b)
    case .hard: return s <= 0.5 ? 2 * b * s : 1 - 2 * (1 - b) * (1 - s)
    case .difference: return abs(b - s)
    case .exclusion: return b + s - 2 * b * s
    default: return s
    }
  }
  func mix(_ b: RGB, _ s: RGB) -> RGB {
    func setLum(_ c: RGB, _ l: Double) -> RGB {
      var v = c + RGB(repeating: l - lum(c))
      let low = v.min()
      let high = v.max()
      if low < 0 { v = l + (v - l) * (l / (l - low)) }
      if high > 1 { v = l + (v - l) * ((1 - l) / (high - l)) }
      return v
    }
    func matchSat(_ c: RGB, _ ref: RGB) -> RGB {
      let span = c.max() - c.min()
      return span == 0 ? .zero : (c - c.min()) * ((ref.max() - ref.min()) / span)
    }
    switch self {
    case .hue: return setLum(matchSat(s, b), lum(b))
    case .saturation: return setLum(matchSat(b, s), lum(b))
    case .color: return setLum(s, lum(b))
    case .luminosity: return setLum(b, lum(s))
    default: return RGB(channel(b.x, s.x), channel(b.y, s.y), channel(b.z, s.z))
    }
  }
  package func over(_ base: Pixel, _ src: Pixel, _ strength: Double) -> Pixel {
    if src.w == 0 || strength <= 0 { return base }
    if self == .normal || base.w == 0 {
      if strength == 1 && (src.w == 255 || base.w == 0) { return src }
      if strength == 1 {
        let v = SIMD4<UInt16>(truncatingIfNeeded: base) &* UInt16(255 - src.w) &+ 128
        return src &+ Pixel(truncatingIfNeeded: (v &+ (v &>> 8)) &>> 8)
      }
      return composite(base, src, strength, erase: false)
    }
    let a = Double(base.w) / 255
    let t = Double(src.w) / 255 * strength
    let b = straight(base)
    let s = straight(src)
    let rgb = b * (a * (1 - t)) + s * (t * (1 - a)) + mix(b, s) * (a * t)
    return pixel8(rgb, a + t - a * t)
  }
}

package struct Adjustment: Equatable {
  package enum Kind: String, CaseIterable {
    case invert = "Invert"
    case hsl = "Hue / saturation / lightness"
    case levels = "Levels"
  }
  package let kind: Kind
  package var values: [Double]
  package init(_ kind: Kind) {
    self.kind = kind
    values = kind == .invert ? [] : kind == .hsl ? [0, 0, 0] : [0, 1, 1, 0, 1]
  }
  func transform(_ c: RGB) -> RGB {
    let v = values
    switch kind {
    case .invert: return 1 - c
    case .levels:
      func map(_ x: Double) -> Double {
        let t = clamp01((x - v[0]) / max(0.0001, v[1] - v[0]))
        return v[3] + (v[4] - v[3]) * pow(t, 1 / max(0.01, v[2]))
      }
      return RGB(map(c.x), map(c.y), map(c.z))
    case .hsl:
      let hi = c.max()
      let lo = c.min()
      let delta = hi - lo
      var l = (hi + lo) / 2
      var h = 0.0
      var s = 0.0
      if delta > 0 {
        s = clamp01(delta / (1 - abs(2 * l - 1)) * (1 + v[1]))
        if hi == c.x {
          h = (c.y - c.z) / delta
        } else if hi == c.y {
          h = 2 + (c.z - c.x) / delta
        } else {
          h = 4 + (c.x - c.y) / delta
        }
      }
      h += v[0] / 60 + 12
      l += v[2] * (v[2] > 0 ? 1 - l : l)
      func f(_ n: Double) -> Double {
        let k = (n + 2 * h).truncatingRemainder(dividingBy: 12)
        return l - s * min(l, 1 - l) * max(-1, min(k - 3, 9 - k, 1))
      }
      return RGB(f(0), f(8), f(4))
    }
  }
  package func apply(_ p: Pixel, _ strength: Double) -> Pixel {
    if p.w == 0 || strength == 0 { return p }
    if kind == .invert && strength == 1 { return Pixel(p.w - p.x, p.w - p.y, p.w - p.z, p.w) }
    let c = straight(p)
    let a = Double(p.w) / 255
    return pixel8((c + (transform(c) - c) * strength) * a, a)
  }
}
