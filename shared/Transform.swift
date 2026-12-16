import Foundation

package final class Floating {
  package let low: P, high: P
  let width: Int, height: Int
  package let sourceWidth: Int, sourceHeight: Int
  package let original: [Pixel], lifted: [Pixel], coverage: [UInt8]?
  package var rest: [Pixel]
  package var inkIDs: Set<Int>?, scaleWidths = true, objectTransform = false
  package var offset = P.zero, scale = P(repeating: 1), angle = 0.0
  package var flipX = false, flipY = false, filter = 0
  package var center: P { (low + high) / 2 }
  package let pivot: P
  var radians: Double { angle * Double.pi / 180 }
  var sign: P { P(flipX ? -1 : 1, flipY ? -1 : 1) }
  package var method: Int {
    if filter > 0 { return filter }
    return angle.truncatingRemainder(dividingBy: 90) == 0 && scale == P(repeating: 1)
      && offset == offset.rounded(.towardZero) ? 1 : 2
  }
  init?(_ d: PaintDocument) {
    sourceWidth = d.width
    sourceHeight = d.height
    width = d.width
    height = d.height
    original = d.plane(d.layers[d.selected])
    coverage = d.selection?.dense(width, height)
    var left = width
    var right = 0
    var top = height
    var bottom = 0
    var image = original
    var under = original
    for i in image.indices {
      let weight = coverage?[i] ?? 255
      if (coverage?[i] ?? image[i].w) > 0 {
        let x = i % width
        let y = i / width
        left = min(left, x)
        right = max(right, x + 1)
        top = min(top, y)
        bottom = max(bottom, y + 1)
      }
      under[i] = scalePixel(image[i], 255 - weight)
      image[i] = scalePixel(image[i], weight)
    }
    if left >= right || top >= bottom { return nil }
    low = P(Double(left), Double(top))
    high = P(Double(right), Double(bottom))
    // Keep the same nearest corner on half-pixel ties after quarter turns.
    // Always rounding up would walk an odd-sized box across the canvas.
    let midpoint = (low + high) / 2
    if let prior = d.rotationPivot, prior == prior.rounded(.towardZero),
      abs(prior.x - midpoint.x) <= 0.5, abs(prior.y - midpoint.y) <= 0.5
    {
      pivot = prior
    } else {
      pivot = midpoint.rounded(.toNearestOrAwayFromZero)
    }
    lifted = image
    rest = under
  }
  // A pasted layer can have a larger source than its destination. Keep
  // every source pixel available until the floating copy is committed.
  init?(paste pixels: [Pixel], stride: Int, destination d: PaintDocument) {
    width = d.width
    height = d.height
    sourceWidth = stride
    sourceHeight = pixels.count / stride
    var left = stride
    var top = sourceHeight
    var right = 0
    var bottom = 0
    for i in pixels.indices where pixels[i].w > 0 {
      let x = i % stride
      let y = i / stride
      left = min(left, x)
      top = min(top, y)
      right = max(right, x + 1)
      bottom = max(bottom, y + 1)
    }
    guard left < right, top < bottom else { return nil }
    low = P(Double(left), Double(top))
    high = P(Double(right), Double(bottom))
    pivot = ((low + high) / 2).rounded(.toNearestOrAwayFromZero)
    lifted = pixels
    coverage = nil
    rest = Array(repeating: .zero, count: width * height)
    let frame = PaintDocument(width, height)
    frame.loadPixels(pixels, width: stride, height: sourceHeight)
    original = frame.planeAt(frame.selected)
  }
  func rotate(_ p: P, _ a: Double) -> P {
    P(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a))
  }
  package func map(_ p: P) -> P {
    let reflected = center + (p - center) * sign
    return pivot + offset + rotate((reflected - pivot) * scale, radians)
  }
  package func inverse(_ p: P) -> P {
    let local = pivot + rotate(p - offset - pivot, -radians) / scale
    return center + (local - center) * sign
  }
  package var corners: [P] { [low, P(high.x, low.y), high, P(low.x, high.y)].map(map) }
  package func losses() -> (Int, Int) {
    if corners.allSatisfy({
      $0.x >= -1e-8 && $0.y >= -1e-8 && $0.x <= Double(width) + 1e-8
        && $0.y <= Double(height) + 1e-8
    }) {
      return (0, 0)
    }
    var total = 0
    var lost = 0
    for i in lifted.indices where lifted[i].w > 0 {
      total += 1
      let q = map(P(Double(i % sourceWidth) + 0.5, Double(i / sourceWidth) + 0.5))
      if q.x < 0 || q.x >= Double(width) || q.y < 0 || q.y >= Double(height) { lost += 1 }
    }
    return (lost, total)
  }
  func sample(_ p: P, _ method: Int) -> (Pixel, UInt8) {
    let x = p.x - 0.5
    let y = p.y - 0.5
    if method == 1 {
      let i = Int(floor(p.x))
      let j = Int(floor(p.y))
      guard i >= 0 && j >= 0 && i < sourceWidth && j < sourceHeight else { return (.zero, 0) }
      let k = j * sourceWidth + i
      return (lifted[k], coverage?[k] ?? 255)
    }
    let left = Int(floor(x))
    let top = Int(floor(y))
    let r = method == 2 ? 1 : 2
    func kernel(_ x: Double) -> Double {
      let v = abs(x)
      if r == 1 { return max(0, 1 - v) }
      if v < 1 { return ((1.5 * v - 2.5) * v) * v + 1 }
      return v < 2 ? ((-0.5 * v + 2.5) * v - 4) * v + 2 : 0
    }
    var a = SIMD4<Double>.zero
    var m = 0.0
    for j in top + 1 - r...top + r where j >= 0 && j < sourceHeight {
      let vy = kernel(y - Double(j))
      for i in left + 1 - r...left + r where i >= 0 && i < sourceWidth {
        let k = j * sourceWidth + i
        let f = vy * kernel(x - Double(i))
        a += SIMD4<Double>(lifted[k]) * f
        m += Double(coverage?[k] ?? 255) * f
      }
    }
    var color = Pixel(clamping: SIMD4<Int>(a.rounded(.toNearestOrAwayFromZero)))
    color.x = min(color.x, color.w)
    color.y = min(color.y, color.w)
    color.z = min(color.z, color.w)
    return (color, UInt8(clamping: Int(m.rounded())))
  }
  func render() -> ([Pixel], CoverageMask?) {
    if offset == .zero && scale == P(repeating: 1) && !flipX && !flipY
      && angle.truncatingRemainder(dividingBy: 360) == 0
    {
      return (original, coverage.map { CoverageMask($0, width: width) })
    }
    var out = rest
    var mask = [UInt8](repeating: 0, count: coverage == nil ? 0 : width * height)
    let c = corners
    let mode = method
    let lx = max(0, Int(floor(c.map { $0.x }.min()!)) - 2)
    let rx = min(width, Int(ceil(c.map { $0.x }.max()!)) + 2)
    let ty = max(0, Int(floor(c.map { $0.y }.min()!)) - 2)
    let by = min(height, Int(ceil(c.map { $0.y }.max()!)) + 2)
    let step = inverse(P(1, 0)) - inverse(.zero)
    if lx < rx && ty < by {
      for y in ty..<by {
        let start = inverse(P(Double(lx) + 0.5, Double(y) + 0.5))
        for x in lx..<rx {
          let i = y * width + x
          let (ink, amount) = sample(start + step * Double(x - lx), mode)
          out[i] = Blend.normal.over(out[i], ink, 1)
          if coverage != nil { mask[i] = amount }
        }
      }
    }
    return (out, coverage == nil ? nil : CoverageMask(mask, width: width))
  }
}

extension PaintDocument {
  @discardableResult package func pasteFloating(_ pixels: [Pixel], width stride: Int) -> Bool {
    guard !active, floating == nil, stride > 0, pixels.count % stride == 0,
      let source = Floating(paste: pixels, stride: stride, destination: self)
    else { return false }
    importLayer(source.original, named: "Pasted")
    selectionCommand("select.none")
    floating = source
    return true
  }
  @discardableResult package func startTransform() -> Bool {
    if vectorTarget { return startInkTransform() }
    guard !active, floating == nil, !onMask, paintBlock == nil, layers[selected].paintable else {
      return false
    }
    floating = Floating(self)
    return floating != nil
  }
  package func cancelTransform() {
    if let previewTiles { invalid.formUnion(previewTiles.keys) }
    previewTiles = nil
    floating = nil
    invalidateAll()
  }
  package func previewUnderlay() {
    guard let floating else { return }
    let temp = PaintDocument(width, height)
    temp.loadPixels(floating.rest, width: width, height: height)
    if let previewTiles { invalid.formUnion(previewTiles.keys) }
    advanced = true
    previewTiles = temp.layers[temp.selected].tiles
    invalid.formUnion(layers[selected].tiles.keys)
  }
  package func renderTransform(apply: Bool) {
    guard let floating else { return }
    if let ids = floating.inkIDs, let lines = visibleInk {
      let next = lines.indices.map { ids.contains($0) ? lines[$0].mapped(floating) : lines[$0] }
      if !apply {
        previewInk(next)
        return
      }
      let region = floating.objectTransform || selection == nil ? selection : floating.render().1
      let before = layers[selected]
      var after = before
      after.ink = next
      after.tiles = repaint(next)
      after.version = UUID()
      cancelTransform()
      if after != before || region != selection {
        record(
          .transform(
            selected, before, after, selection, region, floating.pivot,
            floating.pivot + floating.offset))
      }
      return
    }
    let (pixels, region) = floating.render()
    let temp = PaintDocument(width, height)
    temp.loadPixels(pixels, width: width, height: height)
    let before = layers[selected]
    var after = before
    after.version = UUID()
    after.tiles = temp.layers[temp.selected].tiles
    if let previewTiles { invalid.formUnion(previewTiles.keys) }
    invalid.formUnion(before.tiles.keys)
    invalid.formUnion(after.tiles.keys)
    if apply {
      self.floating = nil
      previewTiles = nil
      if before.tiles != after.tiles || selection != region {
        record(
          .transform(
            selected, before, after, selection, region, floating.pivot,
            floating.pivot + floating.offset))
      }
    } else {
      advanced = true
      previewTiles = after.tiles
    }
  }
}
