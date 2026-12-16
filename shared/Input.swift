import Foundation

public typealias P = SIMD2<Double>
public struct ViewMap {
  public var zoom: Double, angle: Double, mirror: Bool, pan: P
  public init(_ z: Double = 1, _ a: Double = 0, _ flip: Bool = false, _ p: P = .zero) {
    zoom = z
    angle = a
    mirror = flip
    pan = p
  }
  private func rotate(_ p: P, _ a: Double) -> P {
    P(cos(a) * p.x - sin(a) * p.y, sin(a) * p.x + cos(a) * p.y)
  }
  public var vertical = false
  package var scale: P { P(mirror ? -zoom : zoom, vertical ? -zoom : zoom) }
  public func screen(_ p: P) -> P { rotate(p * scale, angle) + pan }
  public func doc(_ p: P) -> P { rotate(p - pan, -angle) / scale }
}
public struct Sample {
  public var p: P, time: Double, pressure: Double?, tilt: P?, twist: Double?, buttons: Int,
    kind: String, id: Int
  public init(
    _ p: P, _ t: Double, _ force: Double?, _ tilt: P? = nil, _ twist: Double? = nil,
    _ buttons: Int = 1, _ kind: String = "pen", _ id: Int = 31
  ) {
    self.p = p
    time = t
    pressure = force
    self.tilt = tilt
    self.twist = twist
    self.buttons = buttons
    self.kind = kind
    self.id = id
  }
}
public enum Phase { case hover, down, move, up, cancel }
public final class Input {
  public init() {}
  public var view = ViewMap()
  public private(set) var stroke = [Sample](), revision = 0, cancels = 0
  public var onPoint: (Sample) -> Void = { _ in }, finish: (Bool) -> Void = { _ in }
  public func receive(_ phase: Phase, _ s: Sample) {
    if phase == .hover { return }
    if phase == .down && !stroke.isEmpty { receive(.cancel, s) }
    guard phase == .down || !stroke.isEmpty else { return }
    if phase == .cancel || phase == .up {
      if phase == .up { revision += 1 } else { cancels += 1 }
      finish(phase == .up)
      stroke.removeAll(keepingCapacity: true)
      return
    }
    var x = s
    x.p = view.doc(s.p)
    stroke.append(x)
    onPoint(x)
  }
}
public typealias JSON = [String: Any]
public func read(_ file: String) -> JSON {
  let base =
    Bundle.main.url(forResource: "spec", withExtension: nil)
    ?? URL(fileURLWithPath: "shell/spec", isDirectory: true)
  return try! JSONSerialization.jsonObject(
    with: Data(contentsOf: base.appendingPathComponent(file))) as! JSON
}
public let spec = read("benchmark.json")
public func recording(_ key: String, _ indices: [Int], _ size: P) -> [[Sample]] {
  let file = (spec["recordings"] as! [String: JSON])[key]!["file"] as! String
  let data = read("strokes/" + file)
  let cols = data["columns"] as! [String]
  let full = (data["device"] as! JSON)["fullScalePressure"] as! Double
  let coords = data["coordinates"] as! JSON
  let scale = P(coords["mmPerCountX"] as? Double ?? 1, coords["mmPerCountY"] as? Double ?? 1)
  var lo = P(repeating: Double.infinity)
  var hi = -lo
  var result = [[Sample]]()
  for index in indices {
    let rows = (data["strokes"] as! [JSON])[index]["readings"] as! [[Double]]
    var stroke = [Sample]()
    for row in rows {
      let d = Dictionary(uniqueKeysWithValues: zip(cols, row))
      let p = P(d["x"]!, d["y"]!) * scale
      lo = P(min(lo.x, p.x), min(lo.y, p.y))
      hi = P(max(hi.x, p.x), max(hi.y, p.y))
      var tilt: P?
      if let lean = d["lean"], let bearing = d["azimuth"] {
        let l = lean * .pi / 180
        let a = bearing * .pi / 180
        tilt = P(atan2(sin(l) * sin(a), cos(l)), atan2(-sin(l) * cos(a), cos(l))) * 180 / Double.pi
      }
      let time = (d["arrived"] ?? d["at"]!) / 1e6
      stroke.append(Sample(p, time, min(1, max(0, d["pressure"]! / full)), tilt, d["twist"]))
    }
    let t = stroke[0].time
    for i in stroke.indices { stroke[i].time -= t }
    result.append(stroke)
  }
  let z = size / (hi - lo)
  let factor = min(z.x, z.y) * (1 - 2 * ((spec["replay"] as! JSON)["inset"] as! Double))
  return result.map {
    $0.map {
      var s = $0
      s.p = (s.p - (hi + lo) / 2) * factor + size / 2
      return s
    }
  }
}

package func spreadBursts(_ samples: inout [(Phase, Sample)], previousTime: inout Double?) {
  var i = 0
  while i < samples.count {
    if samples[i].0 == .down { previousTime = nil }
    let t = samples[i].1.time
    var end = i + 1
    while end < samples.count && samples[end].0 == .move && samples[end].1.time == t { end += 1 }
    if let start = previousTime, t > start && end - i > 1 {
      for j in i..<end {
        samples[j].1.time = start + (t - start) * Double(j - i + 1) / Double(end - i)
      }
    }
    previousTime = t
    i = end
  }
}
