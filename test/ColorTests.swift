import Foundation
import Testing

@testable import Core

@Test func colorConversions() {
  var wheel = InkColor()
  for r in 0..<18 {
    for g in 0..<18 {
      for b in 0..<18 {
        let p = Pixel(UInt8(r * 15), UInt8(g * 15), UInt8(b * 15), 255)
        wheel.read(p)
        #expect(wheel.rgb == p)
        let point = wheel.point
        let inside = wheel.triangle(point)
        #expect(inside)
        #expect(wheel.rgb == p)
      }
    }
  }
  wheel.read(Pixel(0, 0, 255, 255))
  wheel.read(Pixel(150, 150, 150, 255))
  #expect(wheel.hue == 240)
  wheel.saturation = 1
  #expect(wheel.rgb == Pixel(0, 0, 150, 255))
  #expect(InkColor.decode("#abc") == InkColor.decode("#aabbcc"))
  #expect(InkColor.decode("aa") == nil && InkColor.decode("#12zzff") == nil)
  wheel.onRing(P(0, -1))
  #expect(abs(wheel.hue - 60) < 1e-7)
  wheel.onRing(P(0, 1))
  #expect(abs(wheel.hue - 240) < 1e-7)
  wheel.triangle(P(2, 0))
  #expect(wheel.rgb == Pixel(0, 0, 255, 255))
  wheel.triangle(P(-1, -2))
  #expect(wheel.rgb == Pixel(repeating: 255))
  wheel.triangle(P(-1, 2))
  #expect(wheel.rgb == Pixel(0, 0, 0, 255))
  func lightness(_ r: Double, _ g: Double, _ b: Double) -> Double {
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    return 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s
  }
  #expect(lightness(1, 1, 0) - lightness(0, 0, 1) > 0.5)
}
