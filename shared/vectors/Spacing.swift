import Foundation

extension PaintBrush {
  // A round outline's scallop grows with the square of the distance between
  // centers. Limit that error for the standard ink tip. Spaced stamps, spray,
  // scatter and accumulating brushes keep their own intervals.
  var continuousInk: Bool {
    tip == .round && (motion?.spacing ?? 0.15) == 0.15 && motion?.explicitSpacing != true
      && (motion?.scatter ?? 0) == 0 && (motion?.texture ?? 0) == 0
      && (motion?.shape ?? 0) <= 1 && !spray
  }
  package var spacingFraction: Double {
    continuousInk ? (motion?.shape == 1 ? 0.03 : 0.06) : (motion?.spacing ?? 0.15)
  }
  func dabInterval(_ diameter: Double) -> Double {
    let fraction = motion?.spacing ?? 0.15
    guard continuousInk else { return max(0.5, diameter * fraction) }
    return max(0.35, min(diameter * spacingFraction, sqrt(diameter * 0.20)))
  }
}

extension InkPath {
  // The saved parameter is still the address of the captured dynamics.
  // Only the edited runs get a new distance grid. Cuts and anchor insertion
  // keep every original mark, including random and pressure-dependent values.
  mutating func respace(from old: InkPath, all: Bool = false) {
    guard !old.marks.isEmpty else { return }
    if nodes.count == 1 {
      let delta = nodes[0].p - old.nodes[0].p
      for i in marks.indices { marks[i].p += delta }
      return
    }
    let last = nodes.count - 1
    func changed(_ i: Int) -> Bool {
      if all { return true }
      let a = nodes[i]
      let b = nodes[i + 1]
      let k = old.segment(a.t)
      guard k + 1 < old.nodes.count else { return true }
      let x = old.nodes[k]
      let y = old.nodes[k + 1]
      return a.t != x.t || b.t != y.t || a.p != x.p || b.p != y.p || a.outgoing != x.outgoing
        || b.incoming != y.incoming || a.pressure != x.pressure || b.pressure != y.pressure
    }
    var output = [Mark]()
    output.reserveCapacity(marks.count)
    var index = 0
    var first = 0
    while first < last {
      if !changed(first) {
        first += 1
        continue
      }
      var stop = first + 1
      while stop < last && changed(stop) { stop += 1 }
      let lo = nodes[first].t
      let hi = nodes[stop].t
      while index < marks.count && marks[index].t < lo {
        output.append(marks[index])
        index += 1
      }
      while index < marks.count && (marks[index].t < hi || stop == last) { index += 1 }
      let initialCount = output.count
      let curve = InkPath(Array(nodes[first...stop]), brush, color)
      let points = curve.flattened(0.02)
      var distance = 0.0
      var next = 0.0
      var cursor = 0
      while cursor + 1 < old.marks.count && old.marks[cursor + 1].t <= lo { cursor += 1 }
      for (a, b) in zip(points, points.dropFirst()) {
        let span = length(b.p - a.p)
        guard span > 0 else { continue }
        while next < distance + span {
          let u = clamp01((next - distance) / span)
          let t = a.t + (b.t - a.t) * u
          while cursor + 1 < old.marks.count && old.marks[cursor + 1].t <= t { cursor += 1 }
          let left = old.marks[cursor]
          let right = old.marks[min(cursor + 1, old.marks.count - 1)]
          let weight = clamp01((t - left.t) / max(1e-12, right.t - left.t))
          func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * weight }
          var mark = left
          mark.t = t
          mark.p = mix2(a.p, b.p, u)
          mark.alpha = mix(left.alpha, right.alpha)
          mark.flow = mix(left.flow, right.flow)
          mark.aspect = mix(left.aspect, right.aspect)
          let turn = right.angle - left.angle
          mark.angle = left.angle + atan2(sin(turn), cos(turn)) * weight
          let previous = old.at(t).pressure
          let pressure = a.pressure + (b.pressure - a.pressure) * u
          let adjustment = abs(pressure - previous) < 1e-9 ? 1 : pressure / max(0.001, previous)
          mark.size = min(10000, max(0, mix(left.size, right.size) * adjustment))
          if brush.motion?.angleMode == 1 {
            let delta = max(1e-8, (b.t - a.t) * 0.001)
            let v = old.at(t + delta).p - old.at(t - delta).p
            mark.angle += atan2(b.p.y - a.p.y, b.p.x - a.p.x) - atan2(v.y, v.x)
          }
          if let fx = brush.motion, fx.scatter > 0 {
            let source = weight < 0.5 ? left : right
            mark.p += source.p - old.at(source.t).p
          }
          output.append(mark)
          next += brush.dabInterval(mark.size)
        }
        distance += span
      }
      if output.count == initialCount && first == 0 && stop == last {
        // A fully collapsed stroke is still an editable dot.
        var dot = old.marks[0]
        dot.p = nodes[0].p
        dot.t = lo
        output.append(dot)
      }
      first = stop
    }
    output.append(contentsOf: marks.dropFirst(index))
    marks = output
  }
}
