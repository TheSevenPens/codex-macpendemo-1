import Foundation

// Derivatives are measured per unit of chord length. Limit each coordinate
// separately so reversals don't overshoot and uneven sample times don't loop.
struct StrokeCurve {
  let start: P, end: P
  let first: P, second: P
  let steps: Int

  init(_ before: P?, _ a: P, _ b: P, _ after: P?, zoom: Double) {
    start = a
    end = b
    let chord = b - a
    let span = length(chord)
    let left = a - (before ?? a)
    let right = (after ?? b) - b
    let l = length(left)
    let r = length(right)
    let scale = max(1, zoom)
    // Avoid inventing a sweeping arc over a single isolated tracking jump.
    if span < 1e-8 || (l > 0 && r > 0 && span * zoom > 6 && span > 4 * max(l, r)) {
      first = chord
      second = chord
      steps = 1
      return
    }
    // Use the derivative of the local quadratic, with a one-sided estimate
    // at pen down and lift. Clamp both ends to the monotone Hermite range.
    func tangent(_ v: P, _ distance: Double, boundary: Bool) -> P {
      guard distance > 1e-8 else { return chord }
      let weight = span / (span + distance)
      func axis(_ x: Double, _ y: Double) -> Double {
        guard y != 0 else { return 0 }
        let ratio = (x / distance) / (y / span)
        if !boundary && ratio <= 0 { return 0 }
        let slope = 1 + (boundary ? -weight : weight) * (ratio - 1)
        let limit = boundary ? 2 : 2 * min(1, ratio)
        return y * max(0, min(limit, slope))
      }
      return P(axis(v.x, chord.x), axis(v.y, chord.y))
    }
    first = l > 0 ? tangent(left, l, boundary: false) : tangent(right, r, boundary: true)
    second = r > 0 ? tangent(right, r, boundary: false) : tangent(left, l, boundary: true)
    // Linear interpolation error is bounded by max |p''| / (8 * steps²).
    // For a cubic, the maximum norm of p'' occurs at one of the ends.
    let u = first - chord
    let v = second - chord
    let curvature = 2 * max(length(2 * u + v), length(u + 2 * v))
    steps = Int(min(128, max(1, ceil(sqrt(curvature * scale / (8 * 0.12))))))
  }

  func point(_ t: Double) -> P {
    let chord = end - start
    return mix2(start, end, t) + t * (1 - t) * ((1 - t) * (first - chord) - t * (second - chord))
  }
}

struct StrokeKnot {
  let p: P, force: Double, nib: P, signals: Signals
}

extension PaintStroke {
  func feedCurve(_ p: P, _ force: Double, zoom: Double, width: Int, height: Int) {
    let knot = StrokeKnot(p: p, force: force, nib: nib, signals: signals)
    curveZoom = zoom
    if pending != nil { flushCurve(next: p, width: width, height: height) }
    if let head, head.p != p {
      pending = knot
    } else {
      // First contact and stationary pressure changes have no chord to fit.
      append(p, force, width: width, height: height)
      head = knot
      previousPoint = nil
    }
  }

  func flushCurve(next: P? = nil, width: Int, height: Int) {
    guard let a = head, let b = pending else { return }
    let curve = StrokeCurve(previousPoint, a.p, b.p, next, zoom: curveZoom)
    // Keep the raw input filter's time, velocity and orientation independent
    // of how many intermediate points the renderer needs.
    let liveNib = nib
    let liveSignals = signals
    defer {
      nib = liveNib
      signals = liveSignals
      previousPoint = a.p
      head = b
      pending = nil
    }
    for i in 1...curve.steps {
      if i == curve.steps {
        nib = b.nib
        signals = b.signals
        append(b.p, b.force, width: width, height: height)
      } else {
        let t = Double(i) / Double(curve.steps)
        func angle(_ x: Double, _ y: Double, _ turn: Double) -> Double {
          let delta = (y - x).remainder(dividingBy: turn)
          let result = (x + t * delta).truncatingRemainder(dividingBy: turn)
          return result < 0 ? result + turn : result
        }
        nib = P(angle(a.nib.x, b.nib.x, 2 * .pi), a.nib.y + t * (b.nib.y - a.nib.y))
        signals.speed = a.signals.speed + t * (b.signals.speed - a.signals.speed)
        signals.tilt = a.signals.tilt + t * (b.signals.tilt - a.signals.tilt)
        signals.bearing = angle(a.signals.bearing, b.signals.bearing, 1)
        signals.twist = angle(a.signals.twist, b.signals.twist, 1)
        signals.direction = angle(a.signals.direction, b.signals.direction, 2 * .pi)
        append(curve.point(t), a.force + t * (b.force - a.force), width: width, height: height)
      }
    }
  }
}
