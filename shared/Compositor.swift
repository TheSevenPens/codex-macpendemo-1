import Foundation

// Each entry holds the color below a stroke and the alpha of its clipping base.
// Both are local to a single sibling list, never shared between documents.
struct Backdrop {
  var pixels: Tile
  var base: [UInt8]?
}

extension PaintDocument {
  var columns: Int { (width + edge - 1) / edge }
  var tileCount: Int { columns * ((height + edge - 1) / edge) }
  func paintedMask(_ mask: CoverageMask, _ id: Int, _ s: PaintStroke, _ coverage: [UInt8])
    -> [UInt8]
  {
    mask.painting(id, coverage, s.brush.opacity, s.erase ? 0 : clamp01(lum(straight(s.color))))
  }
  func composedTile(
    _ id: Int, background: Pixel, checker: Bool = false, pair: [Int]? = nil, live: Bool = true
  ) -> Tile {
    let clear = Tile(repeating: .zero, count: area)
    var output = Backdrop(
      pixels: background == .zero ? clear : Tile(repeating: background, count: area))
    let white = [UInt8](repeating: 255, count: area)
    func draw(
      _ indices: [Int], _ backdrop: inout Backdrop, _ inherited: Double, _ inheritedMask: [UInt8]?
    ) {
      let canCache = live && stroke != nil && indices.contains(selected)
      var skipping = false
      if canCache, let cached = prefix[id] {
        backdrop = cached
        skipping = true
      }
      for n in indices {
        if n == selected && canCache {
          skipping = false
          prefix[id] = backdrop
        }
        if skipping { continue }
        let layer = layers[n]
        let clip = layer.clipped && n != pair?.first
        if !clip { backdrop.base = nil }
        guard layer.visible, !clip || backdrop.base != nil else { continue }
        operations += 1
        let focus = n == selected && pair == nil
        let strength = inherited * (focus ? previewOpacity ?? layer.opacity : layer.opacity)
        let s = focus && live ? stroke : nil
        var mask = layer.mask?.enabled == true ? layer.mask?.tiles[id] : nil
        if let s, maskStroke, let m = layer.mask, m.enabled, let dab = s.masks[id] {
          mask = paintedMask(m, id, s, dab)
        }
        let base = clip ? backdrop.base : nil
        func factor(_ i: Int) -> Double {
          var v = strength
          if let mask { v *= Double(mask[i]) / 255 }
          if let base { v *= Double(base[i]) / 255 }
          if let inheritedMask { v *= Double(inheritedMask[i]) / 255 }
          return v
        }
        if let adj = focus ? previewAdjustment ?? layer.adjustment : layer.adjustment {
          if strength > 0 {
            for i in 0..<area where backdrop.pixels[i].w > 0 {
              backdrop.pixels[i] = adj.apply(backdrop.pixels[i], factor(i))
            }
          }
          continue
        }
        var source = layer.tiles[id]
        if focus && live, let previewTiles { source = previewTiles[id] }
        if layer.group {
          let children = layers.indices.filter { layers[$0].parent == layer.id }
          if !layer.isolated {
            var combined: [UInt8]?
            for scale in [inheritedMask, mask, base] {
              guard let scale else { continue }
              if let previous = combined {
                combined = zip(previous, scale).map(CoverageMask.multiply)
              } else {
                combined = scale
              }
            }
            let outer = backdrop.base
            backdrop.base = nil
            draw(children, &backdrop, strength, combined)
            backdrop.base = outer
            continue
          }
          var child = Backdrop(pixels: clear)
          draw(children, &child, 1, nil)
          source = child.pixels
        } else if let s, !maskStroke, let dab = s.masks[id] {
          source = s.resolved(id, source, dab, layer.alphaLock)
        }
        guard let source else { continue }
        let mode: Blend =
          n == pair?.first ? .normal : focus ? previewBlend ?? layer.blend : layer.blend
        if !clip {
          var alpha = white
          for i in 0..<area {
            alpha[i] = CoverageMask.multiply(source[i].w, mask?[i] ?? 255)
          }
          backdrop.base = alpha
        }
        if strength == 0 { continue }
        for i in 0..<area where source[i].w > 0 {
          backdrop.pixels[i] = mode.over(backdrop.pixels[i], source[i], factor(i))
        }
      }
    }
    draw(pair ?? layers.indices.filter { layers[$0].parent == nil }, &output, 1, nil)
    if checker {
      let x = id % columns * edge
      let y = id / columns * edge
      for i in 0..<area where output.pixels[i].w < 255 {
        let v: UInt8 = ((x + i % edge) / 12 + (y + i / edge) / 12) % 2 == 0 ? 212 : 242
        output.pixels[i] = Blend.normal.over(Pixel(v, v, v, 255), output.pixels[i], 1)
      }
    }
    return output.pixels
  }
  func composedImage(_ transparent: Bool) -> [Pixel] {
    let bg: Pixel = transparent ? .zero : paper
    var result = [Pixel](repeating: bg, count: width * height)
    for id in 0..<tileCount {
      let tile = composedTile(id, background: bg, live: false)
      let x = id % columns * edge
      let y = id / columns * edge
      let count = min(edge, width - x)
      for j in 0..<min(edge, height - y) {
        let start = (j + y) * width + x
        result.replaceSubrange(start..<start + count, with: tile[(j * edge)..<(j * edge + count)])
      }
    }
    return result
  }
  package func sampleLayer(_ x: Int, _ y: Int) -> Pixel? {
    let layer = layers[selected]
    let id = y / edge * columns + x / edge
    let i = y % edge * edge + x % edge
    if onMask {
      let gray = layer.mask?.tiles[id]?[i] ?? 255
      return Pixel(gray, gray, gray, 255)
    }
    guard let p = layer.tiles[id]?[i], p.w > 0 else { return nil }
    return pixel8(straight(p), 1)
  }
}
