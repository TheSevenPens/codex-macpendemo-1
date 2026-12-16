import Foundation

package func length(_ v: P) -> Double { hypot(v.x, v.y) }
func dot2(_ a: P, _ b: P) -> Double { a.x * b.x + a.y * b.y }
func cross2(_ a: P, _ b: P) -> Double { a.x * b.y - a.y * b.x }
func mix2(_ a: P, _ b: P, _ u: Double) -> P { a + (b - a) * u }
func projection(_ p: P, _ a: P, _ b: P) -> Double {
  let v = b - a
  return clamp01(dot2(p - a, v) / max(1e-16, dot2(v, v)))
}

package struct Anchor: Codable, Equatable {
  package var p: P, t: Double, pressure: Double
  package var incoming: P?, outgoing: P?, corner = true
  package init(_ p: P, _ t: Double, _ pressure: Double = 1) {
    self.p = p
    self.t = t
    self.pressure = pressure
  }
}
struct Mark: Codable, Equatable {
  var p: P, t: Double, size: Double, angle: Double, flip: Double, aspect: Double, alpha: Double,
    flow: Double
}
package struct InkPath: Codable, Equatable {
  package var nodes: [Anchor], brush: PaintBrush, color: Pixel
  var marks = [Mark]()
  package var closed = false
  var startClip: P?, endClip: P?
  package var start: Double { nodes[0].t }
  package var end: Double { nodes.last!.t }
  package init(_ points: [Anchor], _ brush: PaintBrush, _ color: Pixel) {
    nodes = points
    self.brush = brush
    self.color = color
  }
  // Parameter values follow original pen travel, even after a split.
  package func segment(_ t: Double) -> Int {
    var l = 0
    var r = nodes.count - 1
    while r - l > 1 {
      let mid = (l + r) / 2
      if nodes[mid].t <= t { l = mid } else { r = mid }
    }
    return l
  }
  package func at(_ t: Double) -> Anchor {
    if t <= start { return nodes[0] }
    if t >= end { return nodes.last! }
    let i = segment(t)
    let a = nodes[i]
    let b = nodes[i + 1]
    let u = (t - a.t) / (b.t - a.t)
    var p = mix2(a.p, b.p, u)
    if a.outgoing != nil || b.incoming != nil {
      let x = a.outgoing ?? mix2(a.p, b.p, 1 / 3)
      let y = b.incoming ?? mix2(a.p, b.p, 2 / 3)
      let m = mix2(x, y, u)
      p = mix2(mix2(mix2(a.p, x, u), m, u), mix2(m, mix2(y, b.p, u), u), u)
    }
    return Anchor(p, t, a.pressure + (b.pressure - a.pressure) * u)
  }
  @discardableResult package mutating func insert(_ t: Double) -> Int {
    guard t > start + 1e-8, t < end - 1e-8 else { return t <= start + 1e-8 ? 0 : nodes.count - 1 }
    let i = segment(t)
    let a = nodes[i]
    let b = nodes[i + 1]
    if abs(a.t - t) < 1e-8 { return i }
    if abs(b.t - t) < 1e-8 { return i + 1 }
    var n = at(t)
    if a.outgoing != nil || b.incoming != nil {
      let u = (t - a.t) / (b.t - a.t)
      let x = a.outgoing ?? mix2(a.p, b.p, 1 / 3)
      let y = b.incoming ?? mix2(a.p, b.p, 2 / 3)
      let l = mix2(a.p, x, u)
      let m = mix2(x, y, u)
      let r = mix2(y, b.p, u)
      nodes[i].outgoing = l
      nodes[i + 1].incoming = r
      n.incoming = mix2(l, m, u)
      n.outgoing = mix2(m, r, u)
      n.corner = false
    }
    nodes.insert(n, at: i + 1)
    return i + 1
  }
  package func flattened(_ tolerance: Double = 0.08) -> [Anchor] {
    guard !nodes.isEmpty else { return [] }
    var out = [nodes[0]]
    func add(_ a: Anchor, _ b: Anchor, _ depth: Int) {
      let mid = at((a.t + b.t) / 2)
      if depth < 14
        && (length(mid.p - (a.p + b.p) / 2) > tolerance
          || length(at(a.t * 0.75 + b.t * 0.25).p - mix2(a.p, b.p, 0.25)) > tolerance
          || length(at(a.t * 0.25 + b.t * 0.75).p - mix2(a.p, b.p, 0.75)) > tolerance)
      {
        add(a, mid, depth + 1)
        add(mid, b, depth + 1)
      } else {
        out.append(b)
      }
    }
    for (a, b) in zip(nodes, nodes.dropFirst()) {
      if a.outgoing == nil && b.incoming == nil { out.append(b) } else { add(a, b, 0) }
    }
    return out
  }
  package func nearest(_ p: P) -> (distance: Double, t: Double) {
    let path = flattened()
    var best = (length(p - path[0].p), start)
    for (a, b) in zip(path, path.dropFirst()) {
      let u = projection(p, a.p, b.p)
      let d = length(p - mix2(a.p, b.p, u))
      if d < best.0 { best = (d, a.t + (b.t - a.t) * u) }
    }
    return best
  }
  static func fit(_ samples: [Anchor], _ tolerance: Double) -> [Anchor] {
    guard samples.count > 2 else { return samples }
    var keep = Set([0, samples.count - 1])
    var work = [(0, samples.count - 1)]
    while let (i, j) = work.popLast() {
      let a = samples[i]
      let b = samples[j]
      var maxError = 1.0
      var split = i
      for k in i + 1..<j {
        let n = samples[k]
        let u = (n.t - a.t) / max(1e-12, b.t - a.t)
        let error = max(
          length(n.p - mix2(a.p, b.p, u)) / max(0.001, tolerance),
          abs(n.pressure - (a.pressure + (b.pressure - a.pressure) * u)) / 0.05)
        if error > maxError {
          maxError = error
          split = k
        }
      }
      if split != i {
        keep.insert(split)
        work.append((i, split))
        work.append((split, j))
      }
    }
    return keep.sorted().map {
      var n = samples[$0]
      n.incoming = nil
      n.outgoing = nil
      return n
    }
  }
  func slice(_ lo: Double, _ hi: Double, _ left: P?, _ right: P?) -> InkPath {
    var piece = self
    piece.insert(lo)
    piece.insert(hi)
    piece.nodes = piece.nodes.filter { $0.t >= lo - 1e-8 && $0.t <= hi + 1e-8 }
    piece.nodes[0].incoming = nil
    piece.nodes[piece.nodes.count - 1].outgoing = nil
    piece.marks = marks.filter { $0.t >= lo && $0.t <= hi }
    piece.closed = false
    piece.startClip = left
    piece.endClip = right
    return piece
  }
  mutating func shiftParameter(_ delta: Double) {
    for i in nodes.indices { nodes[i].t += delta }
    for i in marks.indices { marks[i].t += delta }
  }
  mutating func appendPiece(_ other: InkPath) {
    var b = other
    b.shiftParameter(end - b.start)
    nodes[nodes.count - 1].outgoing = b.nodes[0].outgoing
    nodes.append(contentsOf: b.nodes.dropFirst())
    marks += b.marks
    endClip = b.endClip
  }
  func footprint(_ w: Int, _ h: Int) -> Set<Int> {
    var result = Set<Int>()
    for m in marks {
      let r = (m.size / 2 + 2) * max(1, m.aspect)
      let x = max(0, Int(floor(m.p.x - r)))
      let y = max(0, Int(floor(m.p.y - r)))
      let right = min(w, Int(ceil(m.p.x + r)))
      let bottom = min(h, Int(ceil(m.p.y + r)))
      if x >= right || y >= bottom { continue }
      for row in y / edge...(bottom - 1) / edge {
        for col in x / edge...(right - 1) / edge {
          result.insert(row * ((w + edge - 1) / edge) + col)
        }
      }
    }
    return result
  }
  func paint(_ w: Int, _ h: Int, into tiles: inout [Int: Tile], only: Set<Int>? = nil) {
    let s = PaintStroke(brush, color, false)
    if let only {
      s.redraw = only
      s.total = .infinity
    }
    for m in marks {
      s.nib = P(0, m.aspect)
      s.clipStart = startClip.map { (nodes[0].p, $0, m.t - start) }
      s.clipEnd = endClip.map { (nodes.last!.p, $0, end - m.t) }
      s.stamp(m.p, m.size, 0, m.angle, m.flip, m.alpha, m.flow, width: w, height: h)
    }
    for (id, mask) in s.masks {
      let next = s.resolved(id, tiles[id], mask, false)
      if next.contains(where: { $0.w > 0 }) { tiles[id] = next }
    }
  }
}
final class Capture {
  var paths = [InkPath]()
  func point(_ p: P, _ force: Double, _ t: Double, _ s: PaintStroke, _ w: Int, _ h: Int) {
    let center = s.guides.center ?? P(Double(w) / 2, Double(h) / 2)
    for (i, pose) in s.guides.transforms(p, 0, center).enumerated() {
      if i == paths.count { paths.append(InkPath([], s.brush, s.color)) }
      let n = Anchor(pose.0, t, force)
      if let last = paths[i].nodes.last, t <= last.t {
        paths[i].nodes[paths[i].nodes.count - 1] = n
      } else {
        paths[i].nodes.append(n)
      }
    }
  }
  func finish() -> [InkPath] {
    paths.filter { !$0.nodes.isEmpty && !$0.marks.isEmpty }.map {
      var path = $0
      path.nodes = InkPath.fit(path.nodes, 0.45)
      return path
    }
  }
}
