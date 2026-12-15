import Foundation

extension ViewMap {
  package static let ladder: [Double] = [
    1 / 32, 1 / 16, 1 / 12, 1 / 8, 1 / 6, 1 / 4, 1 / 3, 1 / 2, 2 / 3, 1, 1.5, 2, 3, 4, 6, 8, 12, 16,
    24, 32, 64,
  ]
  package mutating func adjust(
    about anchor: P, scale: Double, zoom target: Double? = nil, degrees: Double? = nil,
    flipX: Bool = false, flipY: Bool = false
  ) {
    let p = doc(anchor)
    if let target { zoom = min(64, max(1 / 32, target)) / scale }
    if let degrees { angle = degrees.truncatingRemainder(dividingBy: 360) * .pi / 180 }
    if flipX { mirror.toggle() }
    if flipY { vertical.toggle() }
    pan += anchor - screen(p)
    snap(scale)
  }
  package mutating func snap(_ scale: Double) {
    if abs(zoom * scale - 1) < 1e-9 && abs(sin(2 * angle)) < 1e-9 {
      pan = (pan * scale).rounded(.toNearestOrAwayFromZero) / scale
    }
  }
  package func documentVector(_ vector: P) -> P { (doc(pan + vector) - doc(pan)) * zoom }
  package mutating func step(_ up: Bool, center: P, scale: Double) {
    let level = zoom * scale
    let next = up ? Self.ladder.first { $0 > level + 1e-7 } : Self.ladder.last { $0 < level - 1e-7 }
    if let next { adjust(about: center, scale: scale, zoom: next) }
  }
}
