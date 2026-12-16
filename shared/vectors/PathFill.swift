import Foundation

extension PaintDocument {
  package func pathRegion(
    _ p: P, reference: Int, paths: Bool, include: Bool, tolerance: Int, gap: Int, expand: Int,
    aa: Bool, connected: Bool = true
  ) -> [UInt8]? {
    guard p.x >= 0, p.y >= 0, p.x < Double(width), p.y < Double(height) else { return nil }
    let seed = Int(p.y) * width + Int(p.x)
    var stack = layers
    var lines = [InkPath]()
    for i in stack.indices {
      let use = reference == 1 || (reference == 2 ? layers[i].reference : i == selected)
      if !use && !layers[i].group { stack[i].visible = false }
      if paths, use, !hidden(i), let ink = layers[i].ink {
        lines += ink
        stack[i].visible = false
      }
    }
    let referencePage = PaintDocument(width, height)
    referencePage.initialize(stack, paper: paper, visible: showPaper, selected: selected)
    let pixels = referencePage.flattened(transparent: !showPaper)
    if lines.isEmpty {
      return Regions.flood(
        pixels, width, seed, tolerance, connected: connected, gap: gap, expand: expand, aa: aa)
    }
    var walls = [UInt8](repeating: 0, count: width * height)
    for line in lines {
      let nodes = line.flattened(0.04)
      for (a, b) in zip(nodes, nodes.dropFirst()) {
        let v = b.p - a.p
        var low = 0.0
        var high = 1.0
        for axis in 0..<2 {
          if v[axis] == 0 { continue }
          let t = -a.p[axis] / v[axis]
          let u = (Double(axis == 0 ? width : height) - a.p[axis]) / v[axis]
          low = max(low, min(t, u))
          high = min(high, max(t, u))
        }
        if low > high { continue }
        let n = max(1, Int(ceil(max(abs(v.x), abs(v.y)) * (high - low) * 2)))
        for j in 0...n {
          let q = a.p + v * (low + (high - low) * Double(j) / Double(n))
          if q.x >= 0 && q.y >= 0 && q.x < Double(width) && q.y < Double(height) {
            walls[Int(q.y) * width + Int(q.x)] = 255
          }
        }
      }
    }
    if walls[seed] > 0 { return nil }
    var result = Regions.flood(
      pixels, width, seed, tolerance, gap: gap, expand: expand, aa: aa, walls: walls)
    let original = result
    for k in walls.indices where walls[k] > 0 {
      let edge =
        (k >= width && original[k - width] > 0)
        || (k + width < original.count && original[k + width] > 0)
        || (k % width > 0 && original[k - 1] > 0) || (k % width < width - 1 && original[k + 1] > 0)
      result[k] = include && edge ? 255 : 0
    }
    return result
  }
}
