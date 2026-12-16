import Foundation

// A separate pickup buffer belongs to each symmetric copy of the current stroke.
// Read fresh paint before depositing anything, including across tile boundaries.
final class WetStroke {
  unowned let document: PaintDocument
  let layer: PaintDocument.Layer
  // Sampling omits paper. Its transparent backdrop must never populate
  // the display compositor's opaque-paper cache.
  private var samplingPrefix = [Int: Backdrop]()
  func sample(_ id: Int) -> Tile {
    swap(&document.prefix, &samplingPrefix)
    defer { swap(&document.prefix, &samplingPrefix) }
    return document.composedTile(id, background: .zero)
  }
  var live = [Int: Tile]()
  var loaded = [Int: [Bool]]()
  var pickups = [Int: Tile]()
  init(_ d: PaintDocument) {
    document = d
    layer = d.layers[d.selected]
  }
  func dab(
    _ stroke: PaintStroke, _ copy: Int, _ point: P, _ radius: Double, _ strength: Double,
    _ angle: Double, _ flip: Double, _ fx: Motion
  ) {
    guard strength > 0 && radius > 0 else { return }
    let w = document.width
    let h = document.height
    let cx = Int(floor(point.x))
    let cy = Int(floor(point.y))
    let half = Int(ceil(max(stroke.brush.size / 2, radius))) + 1
    let stride = 2 * half + 1
    let r = Int(ceil(radius)) + 1
    let x0 = max(0, cx - r)
    let x1 = min(w, cx + r + 1)
    let y0 = max(0, cy - r)
    let y1 = min(h, cy + r + 1)
    guard x0 < x1 && y0 < y1 else { return }
    let c = cos(angle)
    let s = sin(angle)
    let image = fx.shape == 0 ? nil : Tips.images[fx.shape - 1]
    var pickup = pickups.removeValue(forKey: copy)
    let first = pickup?.count != stride * stride
    var carried = first ? Tile(repeating: .zero, count: stride * stride) : pickup!
    pickup = nil
    var valid = loaded.removeValue(forKey: copy) ?? []
    if first { valid = Array(repeating: false, count: stride * stride) }
    func lerp(_ from: Pixel, _ to: Pixel, _ amount: Double) -> Pixel {
      if amount >= 1 { return to }
      if from == to { return from }
      let t = UInt16(amount * 256 + 0.5)
      let a = SIMD4<UInt16>(truncatingIfNeeded: from) &* (256 - t)
      let b = SIMD4<UInt16>(truncatingIfNeeded: to) &* t
      return Pixel(truncatingIfNeeded: (a &+ b &+ 128) &>> 8)
    }
    for ty in y0 / edge...(y1 - 1) / edge {
      for tx in x0 / edge...(x1 - 1) / edge {
        let id = ty * document.columns + tx
        let selection = stroke.selection?.tiles[id]
        if stroke.selection != nil && selection == nil { continue }
        let visible = fx.visible ? sample(id) : nil
        var tile =
          live.removeValue(forKey: id) ?? layer.tiles[id] ?? Tile(repeating: .zero, count: area)
        for y in max(ty * edge, y0)..<min(ty * edge + edge, y1) {
          for x in max(tx * edge, x0)..<min(tx * edge + edge, x1) {
            let dx = Double(x) + 0.5 - point.x
            let dy = Double(y) + 0.5 - point.y
            let dist = dx * dx + dy * dy
            if dist > (radius + 0.5) * (radius + 0.5) { continue }
            let a = clamp01(radius + 0.5 - sqrt(dist))
            let cov =
              a
              * Tips.coverage(image, (dx * c + dy * s) / radius, flip * (dy * c - dx * s) / radius)
              * Tips.texture(x, y, fx.texture, fx.textureScale)
            let i = (y % edge) * edge + x % edge
            let k = (y - cy + half) * stride + x - cx + half
            let old = tile[i]
            let fresh = visible?[i] ?? old
            var ink = valid[k] ? carried[k] : fresh
            valid[k] = true
            if stroke.brush.tip == .blender { ink = lerp(ink, stroke.color, fx.pigment) }
            var p = lerp(old, ink, strength * cov * (Double(selection?[i] ?? 255) / 255))
            if layer.alphaLock {
              p = p.w == 0 ? old : pixel8(straight(p) * (Double(old.w) / 255), Double(old.w) / 255)
            }
            tile[i] = p
            carried[k] = lerp(fresh, ink, fx.length)
          }
        }
        live[id] = tile
        stroke.changed.insert(id)
        if stroke.masks[id] == nil { stroke.masks[id] = Array(repeating: 255, count: area) }
      }
    }
    loaded[copy] = valid
    pickups[copy] = carried
  }
}
