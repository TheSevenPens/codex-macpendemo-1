import Foundation

package struct InkColor {
  package var hue = 0.0, saturation = 1.0, value = 0.0
  package init() {}
  package static func decode(_ text: String) -> Pixel? {
    var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.hasPrefix("#") { s.removeFirst() }
    if s.count == 3 { s = s.map { String(repeating: String($0), count: 2) }.joined() }
    guard s.count == 6, s.allSatisfy({ $0.isHexDigit }), let c = UInt32(s, radix: 16) else {
      return nil
    }
    return Pixel(UInt8(c >> 16), UInt8(c >> 8 & 255), UInt8(c & 255), 255)
  }
  package mutating func read(_ p: Pixel) {
    let r = Double(p.x)
    let g = Double(p.y)
    let b = Double(p.z)
    let hi = max(r, g, b)
    let lo = min(r, g, b)
    let delta = hi - lo
    value = hi / 255
    if hi > 0 { saturation = delta / hi }
    guard delta > 0 else { return }
    let sector = hi == r ? (g - b) / delta : hi == g ? 2 + (b - r) / delta : 4 + (r - g) / delta
    hue = sector < 0 ? 360 + sector * 60 : sector * 60
  }
  package var rgb: Pixel {
    let h = hue / 60
    func channel(_ offset: Double) -> UInt8 {
      let k = (h + offset).truncatingRemainder(dividingBy: 6)
      return UInt8((255 * value * (1 - saturation * max(0, min(1, k, 4 - k)))).rounded())
    }
    return Pixel(channel(5), channel(3), channel(1), 255)
  }
  package var hex: String {
    let p = rgb
    return String(format: "#%02X%02X%02X", Int(p.x), Int(p.y), Int(p.z))
  }
  package mutating func onRing(_ p: P) {
    hue = (atan2(p.y, p.x) * 180 / .pi + 510).truncatingRemainder(dividingBy: 360)
  }
  package var ring: P {
    let a = (hue - 150) * Double.pi / 180
    return P(cos(a), sin(a))
  }
  package var point: P {
    let c = value * saturation
    let w = value - c
    let k = 1 - value
    return P(1.5 * c - 0.5, (k - w) * sqrt(0.75))
  }
  @discardableResult package mutating func triangle(_ p: P) -> Bool {
    let c = (p.x + 0.5) / 1.5
    let w = (1 - c - p.y / sqrt(0.75)) / 2
    let k = 1 - c - w
    if min(c, w, k) < -1e-9 {
      // Closest point on an equilateral triangle in barycentric coordinates.
      let weights = [c, w, k].sorted(by: >)
      let t = max(weights[0] - 1, (weights[0] + weights[1] - 1) / 2)
      assign(max(0, c - t), max(0, w - t))
      return false
    }
    assign(max(0, c), max(0, w))
    return true
  }
  private mutating func assign(_ c: Double, _ w: Double) {
    value = min(1, c + w)
    if value > 0 { saturation = min(1, c / value) }
  }
}
