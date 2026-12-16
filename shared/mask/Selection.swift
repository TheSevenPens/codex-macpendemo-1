import Foundation

// A selection is a sparse byte mask with zero outside the selected area.
// Shape rasterization and neighborhood filters operate in document space.
extension CoverageMask {
  package init(_ data: [UInt8], width: Int) {
    self.init()
    let height = data.count / width
    let columns = (width + edge - 1) / edge
    for y in stride(from: 0, to: height, by: edge) {
      for x in stride(from: 0, to: width, by: edge) {
        var tile = [UInt8](repeating: 0, count: area)
        let w = min(edge, width - x)
        for j in 0..<min(edge, height - y) {
          let start = (j + y) * width + x
          tile.replaceSubrange(j * edge..<j * edge + w, with: data[start..<start + w])
        }
        if tile.contains(where: { $0 != 0 }) { tiles[y / edge * columns + x / edge] = tile }
      }
    }
  }
  package func dense(_ width: Int, _ height: Int) -> [UInt8] {
    let columns = (width + edge - 1) / edge
    var out = [UInt8](repeating: 0, count: width * height)
    for (id, tile) in tiles {
      let x = id % columns * edge
      let y = id / columns * edge
      let w = min(edge, width - x)
      for j in 0..<min(edge, height - y) {
        let start = (y + j) * width + x
        out.replaceSubrange(start..<start + w, with: tile[j * edge..<j * edge + w])
      }
    }
    return out
  }
  package func value(_ x: Int, _ y: Int, _ width: Int) -> UInt8 {
    tiles[y / edge * ((width + edge - 1) / edge) + x / edge]?[y % edge * edge + x % edge] ?? 0
  }
}

package enum Regions {
  package static func shape(_ points: [P], _ kind: Int, _ w: Int, _ h: Int, _ aa: Bool) -> [UInt8] {
    var values = [UInt8](repeating: 0, count: w * h)
    guard points.count >= 2 else { return values }
    let n = aa ? 4 : 1
    let top = max(0, Int(floor(points.map { $0.y }.min()!)))
    let bottom = min(h, Int(ceil(points.map { $0.y }.max()!)))
    if top >= bottom { return values }
    let center = (points[0] + points[1]) / 2
    let r = (points[1] - points[0]) / 2
    for y in top..<bottom {
      for sy in 0..<n {
        let v = Double(y) + (Double(sy) + 0.5) / Double(n)
        func span(_ a: Double, _ b: Double) {
          let left = max(0, Int(ceil(a * Double(n) - 0.5)))
          let right = min(w * n, Int(ceil(b * Double(n) - 0.5)))
          if left >= right { return }
          for x in left / n...(right - 1) / n {
            values[y * w + x] += UInt8(min(right, (x + 1) * n) - max(left, x * n))
          }
        }
        if kind < 2 {
          guard abs(r.y) > 0, abs(v - center.y) <= abs(r.y) else { continue }
          let q = (v - center.y) / r.y
          let radius = abs(r.x) * (kind == 1 ? sqrt(max(0, 1 - q * q)) : 1)
          span(center.x - radius, center.x + radius)
        } else {
          var xs = [(Double, Int)]()
          var a = points.last!
          for b in points {
            if (a.y <= v) != (b.y <= v) {
              xs.append((a.x + (v - a.y) * (b.x - a.x) / (b.y - a.y), b.y > a.y ? 1 : -1))
            }
            a = b
          }
          xs.sort { $0.0 < $1.0 }
          var wind = 0
          var start = 0.0
          for (x, step) in xs {
            if wind == 0 { start = x }
            wind += step
            if wind == 0 { span(start, x) }
          }
        }
      }
      for i in y * w..<(y + 1) * w {
        values[i] = UInt8((Int(values[i]) * 255 + n * n / 2) / (n * n))
      }
    }
    return values
  }
  // Separable sliding min/max or box average, linear time for any radius.
  package static func filter(_ source: [UInt8], _ w: Int, _ radius: Int, _ mode: Int) -> [UInt8] {
    if radius <= 0 { return source }
    let h = source.count / w
    func pass(_ input: [UInt8], _ size: Int, _ lines: Int, _ stride: Int) -> [UInt8] {
      var result = input
      var queue = [Int](repeating: 0, count: size)
      for line in 0..<lines {
        let start = stride == 1 ? line * w : line
        var head = 0
        var tail = 0
        var sum = 0
        for i in 0..<(size + radius) {
          if i < size {
            let x = input[start + i * stride]
            if mode == 0 {
              sum += Int(x)
            } else {
              while head < tail {
                let prev = input[start + queue[tail - 1] * stride]
                if mode > 0 ? prev > x : prev < x { break }
                tail -= 1
              }
              queue[tail] = i
              tail += 1
            }
          }
          if i < radius { continue }
          let j = i - 2 * radius
          let at = start + (i - radius) * stride
          if mode == 0 {
            if j > 0 { sum -= Int(input[start + (j - 1) * stride]) }
            // The canvas border is not a paint boundary. Count only valid taps.
            let taps = min(size, i + 1) - max(0, j)
            result[at] = UInt8((sum + taps / 2) / taps)
          } else {
            while head < tail && queue[head] < j { head += 1 }
            result[at] = input[start + queue[head] * stride]
          }
        }
      }
      return result
    }
    return pass(pass(source, w, h, 1), h, w, w)
  }
  package static func flood(
    _ pixels: [Pixel], _ width: Int, _ seed: Int, _ tolerance: Int, connected: Bool = true,
    gap: Int = 0, expand: Int = 0, aa: Bool = false, walls: [UInt8]? = nil
  ) -> [UInt8] {
    let size = pixels.count
    var allowed = [UInt8](repeating: 0, count: size)
    guard pixels.indices.contains(seed) else { return allowed }
    let v = pixels[seed]
    var barrier = false
    for i in pixels.indices {
      if walls?[i] == 255 {
        barrier = true
        continue
      }
      let p = pixels[i]
      if max(
        abs(Int(p.x) - Int(v.x)), abs(Int(p.y) - Int(v.y)), abs(Int(p.z) - Int(v.z)),
        abs(Int(p.w) - Int(v.w))) <= tolerance
      {
        allowed[i] = 255
      } else {
        barrier = true
      }
    }
    if !barrier || !connected { return allowed }
    let radius = (gap + 1) / 2
    let open = filter(allowed, width, radius, -1)
    var result = [UInt8](repeating: 0, count: size)
    var stack = [seed]
    if open[seed] == 0 {
      let x = seed % width
      let y = seed / width
      var best = Int.max
      for j in max(0, y - radius)...min(size / width - 1, y + radius) {
        for i in max(0, x - radius)...min(width - 1, x + radius) where open[j * width + i] > 0 {
          let cost = (j - y) * (j - y) + (i - x) * (i - x)
          if cost < best {
            stack = [j * width + i]
            best = cost
          }
        }
      }
    }
    func ready(_ i: Int) -> Bool { open[i] > 0 && result[i] == 0 }
    while let p = stack.popLast() {
      if !ready(p) { continue }
      var i = p
      while i % width > 0 && ready(i - 1) { i -= 1 }
      var up = false
      var down = false
      let end = p / width * width + width
      while i < end && ready(i) {
        result[i] = 255
        let top = i >= width && ready(i - width)
        let bottom = i + width < size && ready(i + width)
        if top && !up { stack.append(i - width) }
        if bottom && !down { stack.append(i + width) }
        up = top
        down = bottom
        i += 1
      }
    }
    if radius > 0 {
      result = filter(result, width, radius, 1)
      for i in result.indices where allowed[i] == 0 { result[i] = 0 }
    }
    if walls != nil { return result }
    result = filter(result, width, expand, 1)
    return aa ? filter(result, width, 1, 0) : result
  }
}

extension PaintDocument {
  package func chooseRegion(_ values: [UInt8], mode: Int = 0, feather: Int = 0) {
    guard values.count == width * height, !active else { return }
    var data = Regions.filter(values, width, feather, 0)
    if let selection, mode != 0 {
      let old = selection.dense(width, height)
      for i in data.indices {
        switch mode {
        case 1: data[i] = max(data[i], old[i])
        case 2: data[i] = min(255 - data[i], old[i])
        default: data[i] = min(data[i], old[i])
        }
      }
    }
    selection = CoverageMask(data, width: width)
  }
  package func selectionCommand(_ cmd: String, _ amount: Int = 1) {
    switch cmd {
    case "select.none":
      if selection != nil { previousSelection = selection }
      selection = nil
    case "select.reselect": if let previousSelection { selection = previousSelection }
    case "select.all": chooseRegion([UInt8](repeating: 255, count: width * height))
    case "select.invert":
      chooseRegion(
        (selection?.dense(width, height) ?? Array(repeating: 0, count: width * height)).map {
          255 - $0
        })
    case "select.grow", "select.shrink", "select.feather":
      guard let selection else { return }
      chooseRegion(
        Regions.filter(
          selection.dense(width, height), width, amount,
          cmd == "select.grow" ? 1 : cmd == "select.shrink" ? -1 : 0))
    default: break
    }
  }
  func plane(_ layer: Layer) -> [Pixel] {
    var pixels = [Pixel](repeating: .zero, count: width * height)
    for (id, tile) in layer.tiles {
      let x = id % columns * edge
      let y = id / columns * edge
      let w = min(width - x, edge)
      for j in 0..<min(edge, height - y) {
        let at = (j + y) * width + x
        pixels.replaceSubrange(at..<at + w, with: tile[(j * edge)..<(j * edge + w)])
      }
    }
    return pixels
  }
  package func region(
    _ p: P, all: Bool, tolerance: Int, connected: Bool = true, gap: Int = 0, expand: Int = 0,
    aa: Bool = false
  ) -> [UInt8]? {
    guard p.x >= 0 && p.y >= 0 && p.x < Double(width) && p.y < Double(height) else { return nil }
    let base = all ? flattened(transparent: !showPaper) : plane(layers[selected])
    return Regions.flood(
      base, width, Int(p.y) * width + Int(p.x), tolerance, connected: connected, gap: gap,
      expand: expand, aa: aa)
  }
  package func copyPixels() -> [Pixel]? {
    guard layers[selected].paintable else { return nil }
    var data = plane(layers[selected])
    if let s = selection?.dense(width, height) {
      for i in data.indices where s[i] < 255 { data[i] = scalePixel(data[i], s[i]) }
    }
    return data
  }
}
func scalePixel(_ p: Pixel, _ opacity: UInt8) -> Pixel {
  if opacity == 0 { return .zero }
  if opacity == 255 { return p }
  var result = p
  for k in 0..<4 { result[k] = CoverageMask.multiply(p[k], opacity) }
  return result
}

extension PaintDocument {
  package func fill(_ values: [UInt8], color: Pixel) {
    guard !vectorTarget, values.count == width * height else { return }
    paintRegion(CoverageMask(values, width: width), color: color, clear: false)
  }
  func paintRegion(_ region: CoverageMask, color: Pixel, clear: Bool) {
    guard !active, paintBlock == nil, floating == nil else { return }
    let layer = layers[selected]
    var changes = [Change]()
    var mask = layer.mask
    var dirty = 0
    for (id, var weights) in region.tiles {
      if !clear, let selection {
        guard let limit = selection.tiles[id] else { continue }
        for i in weights.indices { weights[i] = CoverageMask.multiply(weights[i], limit[i]) }
      }
      if onMask, let m = mask {
        let pixels = m.painting(id, weights, 1, clear ? 1 : clamp01(lum(straight(color))))
        let next = pixels.allSatisfy { $0 == 255 } ? nil : pixels
        if next != m.tiles[id] {
          mask?.tiles[id] = next
          dirty += 1
        }
        continue
      }
      let old = layer.tiles[id]
      if old == nil && (clear || layer.alphaLock) { continue }
      var tile = old ?? Tile(repeating: .zero, count: area)
      for i in weights.indices where weights[i] > 0 {
        if clear {
          tile[i] = scalePixel(tile[i], 255 - weights[i])
        } else if weights[i] == 255 && color.w == 255 && !layer.alphaLock {
          tile[i] = color
        } else {
          tile[i] = composite(
            tile[i], color, Double(weights[i]) / 255, erase: false, preserve: layer.alphaLock)
        }
      }
      let next = tile.allSatisfy { $0 == .zero } ? nil : tile
      if next != old { changes.append(Change(index: id, before: old, after: next)) }
    }
    if dirty > 0 { editStack(256 + dirty * area * 2) { $0.layers[$0.selected].mask = mask } }
    if !changes.isEmpty { record(.paint(selected, changes)) }
  }
}
