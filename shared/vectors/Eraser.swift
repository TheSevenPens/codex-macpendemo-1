import Foundation

private struct Span: Equatable {
  var lo: Double, hi: Double
  var entry: P?, exit: P?
}
private struct Edge {
  let a: Anchor, b: Anchor
  var v: P { b.p - a.p }
  func near(_ c: P, _ d: P, _ radius: Double) -> Bool {
    max(a.p.x, b.p.x) + radius >= min(c.x, d.x) && min(a.p.x, b.p.x) - radius <= max(c.x, d.x)
      && max(a.p.y, b.p.y) + radius >= min(c.y, d.y) && min(a.p.y, b.p.y) - radius <= max(c.y, d.y)
  }
  func time(_ u: Double) -> Double { a.t + (b.t - a.t) * clamp01(u) }
  // Intersect a line segment with the two round ends and the strip of
  // the eraser capsule. A fast swipe must not skip an intervening line.
  func hit(_ p: P, _ q: P, _ r: Double) -> Span? {
    guard near(p, q, r) else { return nil }
    let vv = dot2(v, v)
    let axis = q - p
    let size = length(axis)
    if vv < 1e-16 {
      let nearest = mix2(p, q, projection(a.p, p, q))
      return length(a.p - nearest) <= r ? Span(lo: a.t, hi: b.t) : nil
    }
    var lo = 2.0
    var hi = -1.0
    func include(_ x: Double, _ y: Double) {
      if x <= y && y >= 0 && x <= 1 {
        lo = min(lo, x)
        hi = max(hi, y)
      }
    }
    for center in [p, q] {
      let d = center - a.p
      let t = dot2(d, v) / vv
      let delta = r * r - dot2(d - v * t, d - v * t)
      if delta >= 0 {
        let e = sqrt(delta / vv)
        include(t - e, t + e)
      }
    }
    if size > 1e-9 {
      var left = 0.0
      var right = 1.0
      func slab(_ x: Double, _ dx: Double, _ low: Double, _ high: Double) {
        if abs(dx) < 1e-12 {
          if x < low || x > high { right = -1 }
          return
        }
        let a = (low - x) / dx
        let b = (high - x) / dx
        left = max(left, min(a, b))
        right = min(right, max(a, b))
      }
      let u = axis / size
      slab(dot2(a.p - p, u), dot2(v, u), 0, size)
      slab(cross2(a.p - p, u), cross2(v, u), -r, r)
      include(left, right)
    }
    return hi >= lo ? Span(lo: time(lo), hi: time(hi), entry: v, exit: v) : nil
  }
}
private func edges(_ line: InkPath) -> [Edge] {
  let path = line.flattened(0.025)
  if path.count == 1 { return [Edge(a: path[0], b: path[0])] }
  return zip(path, path.dropFirst()).map { Edge(a: $0, b: $1) }
}
private func merged(_ spans: [Span]) -> [Span] {
  var out = [Span]()
  for s in spans.sorted(by: { $0.lo < $1.lo }) {
    if let last = out.last, last.hi + 1e-7 >= s.lo {
      if s.hi > last.hi {
        out[out.count - 1].hi = s.hi
        out[out.count - 1].exit = s.exit
      }
    } else {
      out.append(s)
    }
  }
  return out
}
final class Swipe {
  let originals: [InkPath], mode: Int, radius: Double
  private let paths: [[Edge]], barriers: [[Edge]]
  private var stops = [Int: [(Double, P)]](), cuts = [Int: [Span]](), pieces = [Int: [InkPath]]()
  private var footprints = [Set<Int>]()
  private var previous: P?
  var result: [InkPath]?
  var redraws = 0
  init(_ d: PaintDocument, _ brush: PaintBrush) {
    originals = d.layers[d.selected].ink!
    mode = d.eraseMode
    radius = max(0.5, brush.size / 2)
    paths = originals.map(edges)
    var extra = [[Edge]]()
    for i in d.layers.indices
    where i != d.selected && !d.hidden(i)
      && (d.eraseScope == 2 || (d.eraseScope == 1 && d.layers[i].reference))
    {
      if let ink = d.layers[i].ink { extra += ink.map(edges) }
    }
    barriers = paths + extra
    footprints = originals.map { $0.footprint(d.width, d.height) }
  }
  private func crossings(_ index: Int) -> [(Double, P)] {
    if let hits = stops[index] { return hits }
    var hits = [(Double, P)]()
    let line = originals[index]
    for (k, e) in paths[index].enumerated() {
      for (j, other) in barriers.enumerated() {
        for (h, f) in other.enumerated() {
          if j == index && (abs(k - h) <= 1 || (line.closed && abs(k - h) == other.count - 1)) {
            continue
          }
          guard e.near(f.a.p, f.b.p, 0.5) else { continue }
          let det = cross2(e.v, f.v)
          if abs(det) < 1e-10 { continue }
          let diff = f.a.p - e.a.p
          let u = cross2(diff, f.v) / det
          let v = cross2(diff, e.v) / det
          guard u >= -1e-9 && u <= 1 + 1e-9 else { continue }
          if v < 0 || v > 1 {
            if j == index || (v < 0 ? h != 0 : h != other.count - 1)
              || abs(v - clamp01(v)) * length(f.v) > 0.5
            {
              continue
            }
          }
          let t = e.time(u)
          guard t > line.start + 1e-7 && t < line.end - 1e-7 else { continue }
          let normal = P(-f.v.y, f.v.x)
          hits.append((t, dot2(normal, e.v) > 0 ? normal : -normal))
        }
      }
    }
    hits.sort { $0.0 < $1.0 }
    var unique = [(Double, P)]()
    for hit in hits where abs((unique.last?.0 ?? -1) - hit.0) > 1e-6 { unique.append(hit) }
    stops[index] = unique
    return unique
  }
  private func remove(_ index: Int, _ hits: [Span]) -> [Span] {
    let path = originals[index]
    guard mode != 0 && path.end > path.start else { return [Span(lo: path.start, hi: path.end)] }
    if mode == 2 { return hits }
    let cross = crossings(index)
    var out = [Span]()
    for hit in hits {
      let low = cross.last { $0.0 < hit.lo - 1e-8 }
      let high = cross.first { $0.0 > hit.hi + 1e-8 }
      out.append(
        Span(lo: low?.0 ?? path.start, hi: high?.0 ?? path.end, entry: low?.1, exit: high?.1))
      if path.closed && !cross.isEmpty {
        if low == nil { out.append(Span(lo: cross.last!.0, hi: path.end, entry: cross.last!.1)) }
        if high == nil { out.append(Span(lo: path.start, hi: cross[0].0, exit: cross[0].1)) }
      }
    }
    return out
  }
  private func survivors(_ index: Int, _ gaps: [Span]) -> [InkPath] {
    let path = originals[index]
    var out = [InkPath]()
    var last = path.start
    var normal = path.startClip
    for gap in gaps {
      if gap.lo - last > 1e-7 {
        out.append(path.slice(last, gap.lo, normal, gap.entry.map { -$0 }))
      }
      last = gap.hi
      normal = gap.exit
    }
    if path.end - last > 1e-7 { out.append(path.slice(last, path.end, normal, path.endClip)) }
    if path.closed && out.count > 1 && gaps[0].lo > path.start && last < path.end {
      var wrap = out.removeLast()
      wrap.appendPiece(out.removeFirst())
      out.append(wrap)
    }
    return out
  }
  func sample(_ p: P, _ d: PaintDocument) {
    let q = previous ?? p
    previous = p
    var changed = Set<Int>()
    for i in paths.indices {
      if pieces[i]?.isEmpty == true { continue }
      let hits = paths[i].compactMap { $0.hit(q, p, radius) }
      guard !hits.isEmpty else { continue }
      let spans = merged((cuts[i] ?? []) + remove(i, hits))
      if spans == cuts[i] { continue }
      cuts[i] = spans
      pieces[i] = survivors(i, spans)
      changed.insert(i)
    }
    guard !changed.isEmpty else { return }
    redraws += 1
    let next = originals.indices.flatMap { pieces[$0] ?? [originals[$0]] }
    result = next
    var dirty = Set<Int>()
    for i in changed { dirty.formUnion(footprints[i]) }
    var tiles = d.previewTiles ?? d.layers[d.selected].tiles
    for id in dirty { tiles[id] = nil }
    for i in originals.indices where !footprints[i].isDisjoint(with: dirty) {
      for path in pieces[i] ?? [originals[i]] {
        path.paint(d.width, d.height, into: &tiles, only: dirty)
      }
    }
    d.previewTiles = tiles
    d.invalid.formUnion(dirty)
  }
}
