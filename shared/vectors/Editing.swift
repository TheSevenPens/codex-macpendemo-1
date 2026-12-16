import Foundation

extension InkPath {
  package static func shape(_ kind: Int, _ points: [P], _ brush: PaintBrush, _ color: Pixel)
    -> InkPath?
  {
    guard let a = points.first, let b = points.last, points.count >= 2, !brush.wet else {
      return nil
    }
    var path = points
    let c = (a + b) / 2
    let r = (b - a) / 2
    if kind == 2 { path = [a, P(b.x, a.y), b, P(a.x, b.y), a] }
    if kind == 3 { path = [P(1, 0), P(0, 1), P(-1, 0), P(0, -1), P(1, 0)].map { c + $0 * r } }
    var nodes = [Anchor]()
    for p in path {
      let previous = nodes.last
      let distance = previous.map { length(p - $0.p) } ?? 0
      if previous != nil && distance < 1e-7 { continue }
      nodes.append(Anchor(p, (previous?.t ?? 0) + distance))
    }
    guard nodes.count > 1 else { return nil }
    if kind == 3 {
      guard nodes.count == 5, abs(r.x) > 0.001, abs(r.y) > 0.001 else { return nil }
      let k = 4 * (sqrt(2.0) - 1) / 3
      let tangents = [P(0, r.y), P(-r.x, 0), P(0, -r.y), P(r.x, 0), P(0, r.y)]
      for i in nodes.indices {
        nodes[i].corner = false
        if i > 0 { nodes[i].incoming = nodes[i].p - tangents[i] * k }
        if i < 4 { nodes[i].outgoing = nodes[i].p + tangents[i] * k }
      }
    }
    var line = InkPath(nodes, brush, color)
    line.closed = nodes.first!.p == nodes.last!.p
    line.rebuild()
    return line
  }
  // Resolve a new brush using the same spacing, pressure curve, scatter
  // sequence and taper as freehand input. Remap travel to the curve domain.
  mutating func rebuild() {
    let points = flattened(0.04)
    let s = PaintStroke(brush, color, false)
    s.capture = Capture()
    var distance = [0.0]
    for (i, n) in points.enumerated() {
      if i > 0 { distance.append(distance.last! + length(n.p - points[i - 1].p)) }
      s.append(n.p, n.pressure, width: 0, height: 0)
    }
    s.finish(width: 0, height: 0)
    marks = s.capture?.paths.first?.marks ?? []
    var cursor = 0
    for i in marks.indices {
      let t = marks[i].t
      while cursor + 1 < distance.count && distance[cursor + 1] < t { cursor += 1 }
      let j = min(cursor + 1, points.count - 1)
      let u = clamp01((t - distance[cursor]) / max(1e-12, distance[j] - distance[cursor]))
      marks[i].t = points[cursor].t + (points[j].t - points[cursor].t) * u
    }
  }
  package mutating func restyle(
    _ tip: PaintBrush.Tip, _ size: Double, _ opacity: Double, _ ink: Pixel
  ) {
    let old = brush
    brush.tip = tip
    brush.size = size
    brush.opacity = opacity
    color = ink
    if tip != old.tip {
      rebuild()
    } else if size != old.size {
      for i in marks.indices {
        marks[i].size = min(10000, marks[i].size * size / max(0.01, old.size))
      }
    }
  }
  package mutating func translate(_ v: P) {
    for i in nodes.indices {
      nodes[i].p += v
      nodes[i].incoming = nodes[i].incoming.map { $0 + v }
      nodes[i].outgoing = nodes[i].outgoing.map { $0 + v }
    }
    for i in marks.indices { marks[i].p += v }
  }
  package mutating func simplify(_ tolerance: Double) {
    guard nodes.count > 2, tolerance > 0 else { return }
    let old = self
    let samples = flattened(min(0.05, tolerance / 8))
    let last = samples.count - 1
    // Use the original stroke to estimate the tangent at every potential split.
    // Sharing this direction across both handles avoids a kink at retained anchors.
    func unit(_ v: P) -> P { v / max(1e-12, length(v)) }
    var tangents = [P]()
    var breaks = [0]
    for i in samples.indices {
      let node = samples[i]
      let a = samples[i == 0 ? (closed ? last - 1 : 0) : i - 1].p
      let b = samples[i == last ? (closed ? 1 : last) : i + 1].p
      let enter = unit(node.p - a)
      let leave = unit(b - node.p)
      // Captured freehand samples also have the corner flag. Preserve sharp
      // direction changes, not every straight segment in the original fit.
      let sharp = node.corner && dot2(enter, leave) < 0.42
      if sharp && i > 0 && i < last { breaks.append(i) }
      tangents.append(sharp ? .zero : unit(enter + leave))
    }
    if closed && breaks.count < 3 {
      breaks = Set(breaks + [last / 3, 2 * last / 3]).sorted()
    }
    breaks.append(last)
    var work = Array(zip(breaks, breaks.dropFirst()).reversed())
    var reduced = [Anchor]()
    while let (i, j) = work.popLast() {
      var a = samples[i]
      var b = samples[j]
      let handle = length(b.p - a.p) / 3
      a.outgoing = tangents[i] == .zero ? nil : a.p + tangents[i] * handle
      b.incoming = tangents[j] == .zero ? nil : b.p - tangents[j] * handle
      let curve = InkPath([a, b], brush, color)
      var worst = 1.0
      var split = i
      if j > i + 1 {
        for k in (i + 1)...j {
          for u in [0.5, 1.0] {
            let x = samples[k - 1]
            let y = samples[k]
            let n = curve.at(x.t + (y.t - x.t) * u)
            let delta = length(n.p - mix2(x.p, y.p, u))
            let force = x.pressure + (y.pressure - x.pressure) * u
            let error = max(delta / (tolerance * 0.9), abs(n.pressure - force) / 0.05)
            if error > worst {
              worst = error
              split = min(j - 1, k)
            }
          }
        }
      }
      if split != i {
        work.append((split, j))
        work.append((i, split))
        continue
      }
      if reduced.isEmpty {
        a.incoming = nil
        reduced.append(a)
      }
      reduced[reduced.count - 1].outgoing = a.outgoing
      reduced[reduced.count - 1].corner = tangents[i] == .zero
      b.outgoing = nil
      b.corner = tangents[j] == .zero
      reduced.append(b)
      if reduced.count >= nodes.count { return }
    }
    nodes = reduced
    remap(old)
  }
  mutating func remap(_ old: InkPath) {
    for i in marks.indices {
      let t = marks[i].t
      let from = old.at(t)
      let to = at(t)
      marks[i].p += to.p - from.p
      if from.pressure != to.pressure {
        marks[i].size = min(10000, marks[i].size * to.pressure / max(0.001, from.pressure))
      }
    }
  }
  package mutating func edit(_ i: Int, _ action: Int, _ target: P, _ handle: Int = 0) {
    guard nodes.indices.contains(i) else { return }
    let old = self
    let other = nodes.count - 1
    let partners = closed && (i == 0 || i == other) ? [0, other] : [i]
    switch action {
    case 1:
      guard nodes.count > (closed ? 4 : 2) else { return }
      if closed && partners.count == 2 {
        nodes.removeLast()
        nodes.removeFirst()
        var last = nodes[0]
        last.t = old.end
        nodes.append(last)
      } else {
        nodes.remove(at: i)
      }
      marks.removeAll { $0.t < nodes[0].t || $0.t > nodes.last!.t }
    case 2:
      for j in partners {
        nodes[j].corner.toggle()
        if nodes[j].corner {
          nodes[j].incoming = nil
          nodes[j].outgoing = nil
        } else {
          let a = nodes[j == 0 ? (closed ? other - 1 : 0) : j - 1].p
          let b = nodes[j == other ? (closed ? 1 : other) : j + 1].p
          if j > 0 { nodes[j].incoming = nodes[j].p - (b - a) / 6 }
          if j < other { nodes[j].outgoing = nodes[j].p + (b - a) / 6 }
        }
      }
    case 3: for j in partners { nodes[j].pressure = min(1, max(0.01, target.y)) }
    default:
      if handle != 0 {
        let p = nodes[i].p
        let v = target - p
        if handle < 0 { nodes[i].incoming = target } else { nodes[i].outgoing = target }
        if !nodes[i].corner {
          let j = partners.count == 2 ? other - i : i
          let previous = handle < 0 ? nodes[j].outgoing : nodes[j].incoming
          if let previous {
            let opposite = p - v * (length(previous - p) / max(0.001, length(v)))
            if handle < 0 { nodes[j].outgoing = opposite } else { nodes[j].incoming = opposite }
          }
        }
      } else {
        for j in partners {
          let delta = target - nodes[j].p
          nodes[j].p = target
          nodes[j].incoming = nodes[j].incoming.map { $0 + delta }
          nodes[j].outgoing = nodes[j].outgoing.map { $0 + delta }
        }
      }
    }
    remap(old)
  }
  mutating func reverse() {
    let sum = start + end
    nodes.reverse()
    marks.reverse()
    for i in nodes.indices {
      let n = nodes[i]
      nodes[i].t = sum - n.t
      nodes[i].incoming = n.outgoing
      nodes[i].outgoing = n.incoming
    }
    for i in marks.indices { marks[i].t = sum - marks[i].t }
    swap(&startClip, &endClip)
  }
  mutating func bridge(_ to: Anchor) {
    let a = nodes.last!
    let distance = length(to.p - a.p)
    endClip = nil
    if distance < 1e-8 { return }
    var tail = to
    tail.t = end + distance
    tail.incoming = nil
    nodes[nodes.count - 1].outgoing = nil
    var connector = InkPath([nodes.last!, tail], brush, color)
    connector.rebuild()
    appendPiece(connector)
  }
  package static func connect(_ paths: [InkPath], _ first: SIMD2<Int>, _ second: SIMD2<Int>)
    -> [InkPath]?
  {
    guard first != second, paths.indices.contains(first.x), paths.indices.contains(second.x) else {
      return nil
    }
    var a = paths[first.x]
    var b = paths[second.x]
    var result = paths
    guard !a.closed, !b.closed else { return nil }
    if first.x == second.x {
      guard a.nodes.count >= 2 else { return nil }
      a.bridge(a.nodes[0])
      a.closed = true
      a.startClip = nil
    } else {
      if first.y == 0 { a.reverse() }
      if second.y != 0 { b.reverse() }
      a.bridge(b.nodes[0])
      a.appendPiece(b)
    }
    result[first.x] = a
    if first.x != second.x { result.remove(at: second.x) }
    return result
  }
}
extension PaintDocument {
  package func shape(_ kind: Int, _ points: [P], _ brush: PaintBrush, _ color: Pixel) {
    guard !active, paintBlock == nil, let line = InkPath.shape(kind, points, brush, color) else {
      return
    }
    if vectorTarget {
      replaceInk((visibleInk ?? []) + [line])
      return
    }
    begin(brush, color: color, erase: false)
    for n in line.flattened(0.04) { stroke?.append(n.p, n.pressure, width: width, height: height) }
    commit()
  }
  package func previewEdit(_ paths: [InkPath]) { if vectorTarget { previewInk(paths) } }
  package func stopEdit() { if previewTiles != nil && floating == nil { cancelTransform() } }
}
