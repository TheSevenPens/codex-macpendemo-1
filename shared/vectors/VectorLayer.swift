import Foundation

extension PaintDocument {
  package var vectorTarget: Bool { !onMask && layers[selected].ink != nil }
  package var visibleInk: [InkPath]? { swipe?.result ?? layers[selected].ink }
  package func addVector() {
    guard !active else { return }
    advanced = true
    var l = Layer(name: "Vector \(layers.count+1)")
    l.ink = []
    insertNode(l)
  }
  package func markReference() { editStack { $0.layers[$0.selected].reference.toggle() } }
  package func rasterize() {
    guard vectorTarget, !isLocked(selected) else { return }
    editStack(layers[selected].payload) {
      $0.layers[$0.selected].ink = nil
      $0.layers[$0.selected].version = UUID()
    }
  }
  func repaint(_ paths: [InkPath]) -> [Int: Tile] {
    var tiles = [Int: Tile]()
    for p in paths { p.paint(width, height, into: &tiles) }
    return tiles
  }
  func previewInk(_ paths: [InkPath]) {
    if let previewTiles { invalid.formUnion(previewTiles.keys) }
    invalid.formUnion(layers[selected].tiles.keys)
    let next = repaint(paths)
    invalid.formUnion(next.keys)
    previewTiles = next
  }
  package func replaceInk(_ paths: [InkPath], reuse: Bool = false) {
    guard vectorTarget, !active, paintBlock == nil else { return }
    let old = layers[selected]
    var result = old
    result.ink = paths
    result.version = UUID()
    result.tiles = (reuse ? previewTiles : nil) ?? repaint(paths)
    previewTiles = nil
    editStack(old.payload + result.payload) { $0.layers[$0.selected] = result }
  }
  func finishInk(_ s: PaintStroke) {
    guard let paths = s.capture?.finish(), !paths.isEmpty else { return }
    var l = layers[selected]
    // Composite the final masks directly for ordinary strokes. Symmetric
    // copies are distinct editable lines and can overlap independently.
    if paths.count == 1 {
      for (id, mask) in s.masks {
        let tile = s.resolved(id, l.tiles[id], mask, false)
        if tile.contains(where: { $0.w > 0 }) { l.tiles[id] = tile }
      }
    } else {
      for p in paths { p.paint(width, height, into: &l.tiles) }
    }
    l.ink! += paths
    l.version = UUID()
    let pending = invalid
    editStack(
      256 + paths.reduce(0) { $0 + $1.marks.count * 80 + $1.nodes.count * 80 } + s.masks.count
        * area * 8
    ) { $0.layers[$0.selected] = l }
    invalid = pending.union(s.masks.keys)
  }
}

extension PaintDocument {
  package static func vectorNode(_ title: String, _ paths: [InkPath], _ w: Int, _ h: Int) -> Layer?
  {
    func valid(_ p: P) -> Bool { abs(p.x) < 1e7 && abs(p.y) < 1e7 }
    for line in paths {
      let b = line.brush
      guard !line.nodes.isEmpty, !b.wet, b.tip != .eraser, (0...3).contains(b.antialias),
        (0...3).contains(b.motion?.shape ?? 0), (0...1).contains(b.opacity),
        (0...10000).contains(b.size), b.motion?.drivers.count ?? 6 == 6,
        line.nodes.allSatisfy({
          valid($0.p) && valid($0.incoming ?? .zero) && valid($0.outgoing ?? .zero)
            && abs($0.t) < 1e10 && (0...1).contains($0.pressure)
        }),
        zip(line.nodes, line.nodes.dropFirst()).allSatisfy({ $0.t < $1.t }),
        line.marks.allSatisfy({
          valid($0.p) && (0.01...10).contains($0.aspect) && (0...10000).contains($0.size)
            && (0...1).contains($0.alpha) && (0...1).contains($0.flow)
        })
      else { return nil }
    }
    var node = Layer(name: title)
    node.ink = paths
    for line in paths { line.paint(w, h, into: &node.tiles) }
    return node
  }
}

extension InkPath {
  func mapped(_ f: Floating) -> InkPath {
    var next = self
    for i in nodes.indices {
      next.nodes[i].p = f.map(nodes[i].p)
      next.nodes[i].incoming = nodes[i].incoming.map(f.map)
      next.nodes[i].outgoing = nodes[i].outgoing.map(f.map)
    }
    let factor = f.scaleWidths ? sqrt(f.scale.x * f.scale.y) : 1
    next.brush.size = min(300, max(1, brush.size * factor))
    for i in marks.indices {
      let m = marks[i]
      let v = f.map(P(cos(m.angle), sin(m.angle))) - f.map(.zero)
      next.marks[i].p = f.map(m.p)
      next.marks[i].angle = atan2(v.y, v.x)
      next.marks[i].size = min(10000, m.size * factor)
      if f.flipX != f.flipY { next.marks[i].flip *= -1 }
    }
    func normal(_ p: P) -> P { f.rotate(p * f.sign / f.scale, f.radians) }
    if abs(abs(f.scale.x) - factor) > 1e-8 || abs(abs(f.scale.y) - factor) > 1e-8 {
      next.respace(from: next, all: true)
    }
    next.startClip = startClip.map(normal)
    next.endClip = endClip.map(normal)
    return next
  }
}
extension PaintDocument {
  package func startInkTransform(_ chosen: Set<Int>? = nil) -> Bool {
    guard vectorTarget, !active, paintBlock == nil, floating == nil, let lines = visibleInk else {
      return false
    }
    var ids = chosen ?? Set(lines.indices)
    if chosen == nil, let selection {
      for i in lines.indices {
        var inside = false
        var outside = false
        for (key, tile) in repaint([lines[i]]) {
          let mask = selection.tiles[key]
          for j in tile.indices where tile[j].w > 0 {
            let weight = mask?[j] ?? 0
            inside = inside || weight > 0
            outside = outside || weight < 255
            if inside && outside { return false }
          }
        }
        if !inside { ids.remove(i) }
      }
    }
    guard !ids.isEmpty, ids.isSubset(of: Set(lines.indices)) else { return false }
    let tmp = PaintDocument(width, height)
    var layer = layers[selected]
    layer.tiles = repaint(lines.indices.compactMap { ids.contains($0) ? lines[$0] : nil })
    tmp.initialize([layer], paper: paper, visible: showPaper)
    if chosen == nil { tmp.selection = selection }
    guard let f = Floating(tmp) else { return false }
    f.inkIDs = ids
    f.objectTransform = chosen != nil
    layer.tiles = repaint(lines.indices.compactMap { !ids.contains($0) ? lines[$0] : nil })
    f.rest = plane(layer)
    floating = f
    return true
  }
}
