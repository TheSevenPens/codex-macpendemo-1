import Foundation

package struct Driver: Codable, Equatable {
  package var source = 0, low = 0.0, high = 1.0, bend = 0.0
  package init(_ source: Int = 0) { self.source = source }
  func value(_ input: Double) -> Double {
    if source == 0 { return 1 }
    return pow(clamp01((input - low) / max(0.01, high - low)), pow(4, -bend))
  }
}
package struct Motion: Codable, Equatable {
  package var shape = 0, angleMode = 0, angle = 0.0, spacing = 0.15, texture = 0.0,
    textureScale = 1.0, scatter = 0.0
  package var explicitSpacing: Bool?
  package var strength = 0.65, length = 0.87, pigment = 0.12, visible = false
  package var drivers = [Driver(), Driver(), Driver(), Driver(), Driver(), Driver(1)]
  package init() {}
}
package struct Guides: Equatable {
  package var string = 0.0, catchUp = true, symmetry = 0, copies = 6
  package var center: P?
  package init() {}
  func transforms(_ p: P, _ angle: Double, _ center: P) -> [(P, Double, Double)] {
    let v = p - center
    switch symmetry {
    case 1: return [(p, angle, 1), (center + v * P(-1, 1), .pi - angle, -1)]
    case 2: return [(p, angle, 1), (center + v * P(1, -1), -angle, -1)]
    case 3:
      return [
        (p, angle, 1), (center + v * P(-1, 1), .pi - angle, -1),
        (center + v * P(1, -1), -angle, -1), (center - v, angle + Double.pi, 1),
      ]
    case 4:
      return (0..<copies).map { i in
        let a = Double(i) * 2 * Double.pi / Double(copies)
        let u = P(v.x * cos(a) - v.y * sin(a), v.x * sin(a) + v.y * cos(a))
        return (center + u, angle + a, 1.0)
      }
    default: return [(p, angle, 1)]
    }
  }
}

struct Signals {
  var tilt = 0.0, bearing = 0.0, twist = 0.0, speed = 0.0, direction = 0.0
  var previous: P?
  mutating func update(_ raw: Sample, _ view: ViewMap, _ dt: Double) {
    let s = view.documentSample(raw)
    if let a = s.orientation {
      tilt = 1 - a.y / 90
      bearing = a.x / 360
    }
    twist = (s.twist ?? 0) / 360
    if let previous {
      let v = raw.p - previous
      let local = view.documentVector(v)
      if v != .zero { direction = atan2(local.y, local.x) }
      if dt > 0 {
        let rate = hypot(v.x, v.y) / dt
        speed += (rate - speed) * (speed == 0 ? 1 : 1 - exp(-dt / 0.025))
      }
    }
    previous = raw.p
  }
  func output(_ d: Driver, _ pressure: Double, _ random: Double) -> Double {
    switch d.source {
    case 1: return d.value(pressure)
    case 2: return d.value(tilt)
    case 3: return d.value(bearing)
    case 4: return d.value(twist)
    case 5: return d.value(speed / 2000)
    case 6: return d.value(random)
    default: return 1
    }
  }
}

// Greyscale tip images sampled in the dab's own coordinate system.
enum Tips {
  static let images: [[UInt8]] = (1...3).map { shape in
    var image = [UInt8](repeating: 0, count: 128 * 128)
    for y in 0..<128 {
      for x in 0..<128 {
        let u = (Double(x) + 0.5) / 64 - 1
        let v = (Double(y) + 0.5) / 64 - 1
        if u * u + v * v > 1 { continue }
        switch shape {
        case 1: image[y * 128 + x] = abs(v) < 0.21 && u < 0.86 + v * 0.45 ? 255 : 0
        case 2:
          image[y * 128 + x] =
            (y % 11 < 6 && abs(v) < 0.8 && abs(u) < 0.8) ? UInt8(130 + y % 8 * 16) : 0
        default: image[y * 128 + x] = UInt8(80 + (x * 7919 ^ y * 104729) % 176)
        }
      }
    }
    return image
  }
  static let grain: [Double] = (0..<16384).map { i in
    var hash = UInt32(truncatingIfNeeded: i &* 0x9e37_79b1)
    hash = (hash ^ (hash >> 16)) &* 0x7feb_352d
    return Double(hash >> 24) / 255
  }
  static func coverage(_ image: [UInt8]?, _ u: Double, _ v: Double) -> Double {
    guard let image else { return 1 }
    guard abs(u) < 1, abs(v) < 1 else { return 0 }
    return Double(image[Int((v + 1) * 64) * 128 + Int((u + 1) * 64)]) / 255
  }
  static func texture(_ x: Int, _ y: Int, _ amount: Double, _ scale: Double) -> Double {
    if amount == 0 { return 1 }
    let i = Int(Double(x) / scale) & 127
    let j = Int(Double(y) / scale) & 127
    return 1 - amount * grain[j * 128 + i]
  }
}
