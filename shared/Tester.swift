import Foundation

public enum Brush: String, CaseIterable {
  case width = "Width"
  case opacity = "Opacity"
  case direction = "Tilt direction"
  case amount = "Tilt amount"
  case rotation = "Rotation"
  public var elliptical: Bool { self != .width && self != .opacity }
}

extension Sample {
  public var isEraser: Bool { kind == "eraser" || buttons & 32 != 0 }
  public var touching: Bool {
    kind == "mouse"
      ? buttons & 1 != 0 : kind != "touch" && (buttons & 33 != 0 || (pressure ?? 0) > 0)
  }
  // Tilt angles are projected into the XZ and YZ planes, in degrees.
  public var orientation: P? {
    guard let tilt else { return nil }
    let x = tan(tilt.x * .pi / 180)
    let y = tan(tilt.y * .pi / 180)
    let bearing = atan2(y, x) * 180 / .pi
    return P(bearing < 0 ? bearing + 360 : bearing, atan2(1, hypot(x, y)) * 180 / .pi)
  }
}

public struct Stamp {
  public var p: P, radii: P, angle: Double, alpha: Double
  public init(_ s: Sample, _ brush: Brush) {
    p = s.p
    angle = 0
    alpha = 1
    let f = min(1, max(0, s.pressure ?? 0))
    if s.kind == "mouse" {
      radii = P(repeating: 5)
      return
    }
    switch brush {
    case .width: radii = P(repeating: 0.85 + 14 * f)
    case .opacity:
      radii = P(repeating: 13)
      alpha = f
    case .rotation:
      radii = P(21, 5)
      angle = (s.twist ?? 0) * .pi / 180
    case .direction, .amount:
      let o = s.orientation ?? P(0, 90)
      angle = o.x * .pi / 180
      radii = P(brush == .direction ? 21 : 6 + 29 * (1 - o.y / 90), 5)
    }
  }
}
public enum InkOp {
  case begin(Bool)
  case dab(Stamp)
  case commit, cancel, clear
}
public final class Tester {
  public init() {}
  public var brush = Brush.width
  public var emit: (InkOp) -> Void = { _ in }
  public private(set) var last: Sample?, owner: Int?, preview = false, hasTwist = false,
    revision = 0
  public private(set) var pressures = [Double?](), received = 0
  private var ignored: Int?, previous: Stamp?, strokeBrush = Brush.width
  private var remaining = 0.0, arrivals = [Double](), first = 0
  public func rate(_ now: Double) -> Int {
    while first < arrivals.count && arrivals[first] <= now - 1 { first += 1 }
    if first > 1024 {
      arrivals.removeFirst(first)
      first = 0
    }
    return arrivals.count - first
  }
  public func status(_ t: Double) -> String {
    guard let s = last else { return "No input yet" }
    if s.kind == "touch" { return "Touch ignored" }
    if rate(t) == 0 { return "No new samples" }
    return s.kind == "mouse" ? "Mouse: no pressure" : "Pen detected"
  }
  public func leave() { preview = false }
  public func cancel() {
    if owner != nil { emit(.cancel) }
    owner = nil
    previous = nil
    preview = false
    ignored = nil
  }
  public func clear() {
    let held = owner ?? ignored
    cancel()
    ignored = held
    emit(.clear)
  }
  public func receive(_ s: Sample, at t: Double) {
    if let owner, owner != s.id { return }
    if s.kind == "touch" {
      if owner == nil {
        last = s
        preview = false
      }
      return
    }
    if ignored == s.id {
      if !s.touching { ignored = nil }
      return
    }
    if let old = last, old.kind != s.kind || old.id != s.id { hasTwist = false }
    last = s
    preview = true
    received += 1
    arrivals.append(t)
    _ = rate(t)
    if let v = s.twist, v != 0 { hasTwist = true }
    if s.kind != "mouse" {
      pressures.append(s.pressure)
      if pressures.count > 240 { pressures.removeFirst() }
    }
    guard s.touching else {
      if owner != nil {
        emit(.commit)
        revision += 1
        owner = nil
        previous = nil
      }
      return
    }
    if owner == nil {
      owner = s.id
      strokeBrush = brush
      emit(.begin(s.isEraser))
    }
    let b = Stamp(s, strokeBrush)
    defer { previous = b }
    guard let a = previous else {
      emit(.dab(b))
      remaining = spacing(b)
      return
    }
    let v = b.p - a.p
    let length = hypot(v.x, v.y)
    guard length > 0 else { return }
    // Carry distance through sample boundaries, including batched input.
    let turn = atan2(sin(b.angle - a.angle), cos(b.angle - a.angle))
    while remaining <= length {
      let u = remaining / length
      var d = b
      d.p = a.p + v * u
      d.angle = a.angle + turn * u
      d.radii = a.radii + (b.radii - a.radii) * u
      d.alpha = a.alpha + (b.alpha - a.alpha) * u
      emit(.dab(d))
      remaining += spacing(d)
    }
    remaining -= length
  }
  private func spacing(_ d: Stamp) -> Double { max(0.35, min(d.radii.x, d.radii.y) * 0.3) }
}
