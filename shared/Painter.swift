import Foundation

package struct PaintBrush: Codable, Equatable {
  package enum Tip: String, Codable, CaseIterable {
    case round = "Round"
    case pencil = "Pencil"
    case airbrush = "Airbrush"
    case eraser = "Eraser"
    case smudge = "Smudge"
    case blender = "Blender"
  }
  package var tip = Tip.round
  package var motion: Motion?
  package var wet: Bool { tip == .smudge || tip == .blender }
  package var hardness = 1.0, grain = 0.45, flow = 0.05, rate = 60.0, spray = false, antialias = 2

  package var size = 16.0, opacity = 1.0, low = 0.0, high = 1.0, bend = 0.0, minimum = 0.0
  package var smoothing = 0, pressureMode = 0
  package var amount = 50.0, pressureAmount = 30.0, taper = 0.0, endTaper = false
  package func diameter(_ pressure: Double) -> Double {
    guard pressure > low else { return 0 }
    let t = pressure >= high ? 1 : pow((pressure - low) / (high - low), pow(4, -bend))
    return max(minimum, size * t)
  }
}

// Premultiplied 8-bit RGBA. Blank tiles are absent.
package typealias Pixel = SIMD4<UInt8>
typealias Tile = [Pixel]
let edge = 64
let area = edge * edge
func composite(
  _ base: Pixel, _ color: Pixel, _ opacity: Double, erase: Bool, preserve: Bool = false
) -> Pixel {
  if preserve {
    if erase || base.w == 0 { return base }
    let amount = opacity * Double(color.w) / 255
    let result =
      SIMD4<Double>(base) * (1 - amount) + SIMD4<Double>(color) * (opacity * Double(base.w) / 255)
    var p = Pixel(clamping: SIMD4<Int>(result.rounded(.toNearestOrAwayFromZero)))
    p.w = base.w
    return p
  }
  let alpha = opacity * Double(color.w) / 255
  let result = SIMD4<Double>(base) * (1 - alpha) + (erase ? .zero : SIMD4<Double>(color) * opacity)
  return Pixel(clamping: SIMD4<Int>(result.rounded(.toNearestOrAwayFromZero)))
}

final class PaintStroke {
  let brush: PaintBrush, color: Pixel, erase: Bool
  // Empty, unlocked tiles have only 256 possible results for a given stroke.
  lazy var swatches: [Pixel] = (0...255).map {
    composite(.zero, color, brush.opacity * Double($0) / 255, erase: erase)
  }
  // Cache only the unflattened layer result. Paper, lower layers and layer
  // opacity must never enter a history tile. A new dab invalidates its tile.
  var capture: Capture?
  var clipStart: (P, P, Double)?, clipEnd: (P, P, Double)?
  var selection: CoverageMask?
  var wet: WetStroke?
  var guides = Guides(), signals = Signals(), seed: UInt32 = 1
  var stringPoint: P?
  private var rendered = [Int: Tile]()
  func resolved(_ id: Int, _ old: Tile?, _ mask: [UInt8], _ locked: Bool) -> Tile {
    if let moved = wet?.live[id] { return moved }
    if let ready = rendered[id] { return ready }
    var tile = old ?? Tile(repeating: .zero, count: area)
    if old == nil && !locked {
      let colors = swatches
      for i in mask.indices { tile[i] = colors[Int(mask[i])] }
    } else {
      for i in mask.indices where mask[i] > 0 {
        if mask[i] == 255 && brush.opacity == 1 && !locked && color.w == 255 {
          tile[i] = erase ? .zero : color
          continue
        }
        tile[i] = composite(
          tile[i], color, brush.opacity * Double(mask[i]) / 255, erase: erase,
          preserve: locked)
      }
    }
    rendered[id] = tile
    return tile
  }
  var masks = [Int: [UInt8]]()
  var last: (P, Double)?
  var previousPoint: P?, head: StrokeKnot?, pending: StrokeKnot?
  var curveZoom = 1.0
  var hasDiameter = false
  var remaining = 0.0, travel = 0.0
  var changed = Set<Int>()
  var lastTime: Double?, filtered: P?, filteredForce = 0.0, tip: P?
  var points = [(P, Double, P, Bool, Signals)]()
  var nib = P(0, 1), clockTime: Double?, clockRemainder = 0.0
  func tick(_ time: Double, width: Int, height: Int) -> Bool {
    let idle = pending != nil && time - (lastTime ?? time) >= 0.035
    if idle { flushCurve(width: width, height: height) }
    guard brush.tip == .airbrush, brush.spray, let last else { return idle }
    defer { clockTime = time }
    guard let start = clockTime else { return idle }
    let elapsed = max(0, time - start) * brush.rate + clockRemainder
    let n = min(10, Int(elapsed))
    clockRemainder = elapsed.rounded(.towardZero) == elapsed ? 0 : elapsed - floor(elapsed)
    for _ in 0..<n { append(last.0, last.1, width: width, height: height, spray: true) }
    return idle || n > 0
  }
  var total: Double?
  var lastCoverage = [Int: Double]()
  var redraw: Set<Int>?
  var fullRedraw = false
  func receive(_ sample: Sample, view: ViewMap, width: Int, height: Int) {
    let f = sample.kind == "mouse" ? 1 : sample.pressure ?? 0
    guard f > 0, sample.p.x.isFinite, sample.p.y.isFinite else { return }
    let raw = view.doc(sample.p)
    var p = raw
    if guides.string > 0 {
      let start = stringPoint ?? p
      let v = p - start
      let dist = hypot(v.x, v.y)
      let slack = guides.string / view.zoom
      p = dist <= slack ? start : p - v * (slack / dist)
      stringPoint = p
    }
    if brush.tip == .pencil {
      if let orientation = view.documentSample(sample).orientation {
        nib = P(orientation.x * .pi / 180, 1 + 2 * cos(orientation.y * .pi / 180))
      } else {
        nib = P(0, 1)
      }
    }
    let dt = max(0, sample.time - (lastTime ?? sample.time))
    if brush.motion != nil { signals.update(sample, view, dt) }
    func gain(_ ms: Double, _ amount: Double) -> Double {
      if lastTime == nil || amount == 0 { return 1 }
      return 1 - exp(-dt / (ms * 0.001 * pow(amount / 100, 1.6)))
    }
    let previous = filtered ?? p
    var q = p
    if brush.smoothing == 1 { q = previous + (p - previous) * gain(160, brush.amount) }
    filteredForce +=
      (f - filteredForce) * (brush.pressureMode == 1 ? gain(120, brush.pressureAmount) : 1)
    lastTime = sample.time
    tip = guides.string > 0 && guides.catchUp ? raw : p
    if brush.smoothing == 2 {
      let v = p - previous
      let length = hypot(v.x, v.y)
      let slack = brush.amount * 0.5 / view.zoom
      if length <= slack {
        filtered = previous
        return
      }
      q = p - v * (slack / length)
    }
    filtered = q
    feedCurve(q, filteredForce, zoom: view.zoom, width: width, height: height)
    if dt >= 0.1 { flushCurve(width: width, height: height) }
  }
  func finish(width: Int, height: Int) {
    if let tip, tip != (pending?.p ?? last?.0) {
      feedCurve(tip, filteredForce, zoom: curveZoom, width: width, height: height)
    }
    flushCurve(width: width, height: height)
    guard brush.endTaper, brush.taper > 0, travel > 0 else { return }
    total = travel
    let path = points
    // Clear only tiles touched by the original or replacement tail. Replaying
    // earlier dabs into those tiles preserves crossings with the stroke body.
    let limit = travel - brush.taper
    var tail = Set(lastCoverage.compactMap { $0.value >= limit ? $0.key : nil })
    if fullRedraw || wet != nil { tail = Set(masks.keys) }
    capture?.paths.removeAll()
    seed = 1
    wet?.live.removeAll()
    wet?.pickups.removeAll()
    redraw = tail
    changed.formUnion(tail)
    for id in tail { masks[id] = nil }
    last = nil
    travel = 0
    for (p, f, axis, spray, signal) in path {
      signals = signal
      nib = axis
      append(p, f, width: width, height: height, spray: spray)
    }
  }
  init(_ brush: PaintBrush, _ color: Pixel, _ erase: Bool) {
    self.brush = brush
    self.color = erase ? Pixel(repeating: 255) : color
    self.erase = erase
  }
  func append(_ point: P, _ force: Double, width: Int, height: Int, spray: Bool = false) {
    if brush.endTaper && brush.taper > 0 && total == nil {
      points.append((point, force, nib, spray, signals))
    }
    if let capture {
      let arc = travel + (last.map { length(point - $0.0) } ?? 0)
      capture.point(point, force, arc, self, width, height)
    }
    func dab(_ p: P, _ pressure: Double, _ distance: Double = 0) {
      let fx = brush.motion
      seed = 1_664_525 &* seed &+ 1_013_904_223
      let random = Double(seed) / Double(UInt32.max)
      func factor(_ index: Int) -> Double {
        guard let fx else { return 1 }
        return signals.output(fx.drivers[index], pressure, random)
      }
      var d = brush.diameter(pressure)
      if fx != nil {
        let driven = brush.size * factor(0)
        d = driven > 0 ? max(brush.minimum, driven) : 0
      }
      if brush.taper > 0 && d > 0 {
        let arc = travel + distance
        let t = max(0, min(1, min(arc, (total ?? .infinity) - arc) / brush.taper))
        d = max(brush.minimum, max(min(1, d), d * t * t * (3 - 2 * t)))
      }
      if d > 0 { hasDiameter = true }
      remaining = brush.dabInterval(d)
      let alpha = factor(1)
      let flow = factor(2)
      var angle = nib.x
      var pos = p
      if let fx {
        angle += fx.angle * .pi / 180
        if fx.angleMode == 1 { angle += signals.direction }
        if fx.angleMode == 2 { angle += signals.bearing * 2 * Double.pi }
        if fx.drivers[3].source != 0 { angle += factor(3) * 2 * Double.pi }
        pos +=
          P(-sin(signals.direction), cos(signals.direction))
          * ((random * 2 - 1) * fx.scatter * factor(4))
      }
      let origin = guides.center ?? P(Double(width) / 2, Double(height) / 2)
      let copies = guides.transforms(pos, angle, origin)
      for (copy, pose) in copies.enumerated() {
        if let wet, let fx {
          wet.dab(
            self, copy, pose.0, d / 2, fx.strength * factor(5) * alpha * brush.opacity, pose.1,
            pose.2, fx)
        } else {
          capture?.paths[copy].marks.append(
            Mark(
              p: pose.0, t: travel + distance, size: d, angle: pose.1, flip: pose.2, aspect: nib.y,
              alpha: alpha, flow: flow))
          stamp(pose.0, d, distance, pose.1, pose.2, alpha, flow, width: width, height: height)
        }
      }
    }
    if spray {
      let old = remaining
      dab(point, force)
      remaining = old
      return
    }
    defer { last = (point, force) }
    guard let (start, f) = last else {
      dab(point, force)
      return
    }
    let v = point - start
    let length = hypot(v.x, v.y)
    guard length > 0 else {
      if f < force { dab(point, force) }
      return
    }
    var distance = remaining
    while distance <= length {
      let t = distance / length
      dab(start + v * t, f + (force - f) * t, distance)
      distance += remaining
    }
    remaining = distance - length
    travel += length
  }
  func stamp(
    _ p: P, _ d: Double, _ distance: Double, _ angle: Double, _ flip: Double, _ alpha: Double,
    _ flow: Double, width: Int, height: Int
  ) {
    let fx = brush.motion
    let shape = fx?.shape ?? 0
    let image = shape > 0 ? Tips.images[shape - 1] : nil
    guard d > 0 else { return }
    let pencil = brush.tip == .pencil
    let air = brush.tip == .airbrush
    let soften = air ? 1 : pencil ? 0 : 1 - brush.hardness
    let aa = pencil || air ? 1.0 : [0.0, 0.5, 1, 2][brush.antialias]
    let radius = d / 2
    let r = radius + aa / 2
    let solidRound =
      brush.tip == .round && image == nil && soften == 0 && alpha == 1 && flow == 1
      && (fx?.texture ?? 0) == 0 && clipStart == nil && clipEnd == nil && radius >= 4
    let c = cos(angle)
    let s = sin(angle)
    // Project the two ellipse axes, including the antialias fringe.
    let rx = pencil ? r * hypot(nib.y * c, s) : r
    let ry = pencil ? r * hypot(nib.y * s, c) : r
    let center = aa == 0 && d <= 1 ? p.rounded(.down) + P(repeating: 0.5) : p
    let left = max(0, Int(floor(p.x - rx)))
    let right = min(width, Int(ceil(p.x + rx)))
    let top = max(0, Int(floor(p.y - ry)))
    let bottom = min(height, Int(ceil(p.y + ry)))
    guard left < right, top < bottom else { return }
    for ty in top / edge...(bottom - 1) / edge {
      for tx in left / edge...(right - 1) / edge {
        let id = ty * ((width + edge - 1) / edge) + tx
        if let redraw {
          if !redraw.contains(id) {
            guard travel + distance >= (total ?? 0) - brush.taper else { continue }
          }
        } else if brush.endTaper && brush.taper > 0 {
          lastCoverage[id] = travel + distance
        }
        let region = selection?.tiles[id]
        if selection != nil && region == nil { continue }
        rendered[id] = nil
        changed.insert(id)
        masks[id, default: Array(repeating: 0, count: area)].withUnsafeMutableBufferPointer {
          mask in
          // Fill the opaque span in one operation and only sample the antialiased fringe.
          if solidRound && region == nil {
            let x0 = max(left, tx * edge)
            let x1 = min(right, (tx + 1) * edge)
            let inner = radius - aa / 2
            for y in max(top, ty * edge)..<min(bottom, (ty + 1) * edge) {
              let dy = Double(y) + 0.5 - center.y
              if abs(dy) > r { continue }
              let dx = sqrt(max(0, r * r - dy * dy))
              let rowBase = (y % edge) * edge - tx * edge
              // A one-pixel margin on either side protects exact boundary ties.
              let lo = max(x0, Int(floor(center.x - dx - 0.5)))
              let hi = min(x1, Int(ceil(center.x + dx + 0.5)))
              guard lo < hi else { continue }
              let core = sqrt(max(0, inner * inner - dy * dy))
              let a = min(hi, max(lo, Int(ceil(center.x - core))))
              let b = max(a, min(hi, Int(floor(center.x + core))))
              if b > a {
                mask.baseAddress!.advanced(by: rowBase + a).update(repeating: 255, count: b - a)
              }
              var x = lo
              while x < hi {
                if x == a && a < b {
                  x = b
                  continue
                }
                let ux = Double(x) + 0.5 - center.x
                let squared = ux * ux + dy * dy
                if squared <= r * r {
                  let coverage = aa == 0 ? 1 : min(1, max(0, (radius - sqrt(squared)) / aa + 0.5))
                  mask[rowBase + x] = max(mask[rowBase + x], UInt8((coverage * 255).rounded()))
                }
                x += 1
              }
            }
            return
          }
          for y in max(top, ty * edge)..<min(bottom, (ty + 1) * edge) {
            for x in max(left, tx * edge)..<min(right, (tx + 1) * edge) {
              let dx = Double(x) + 0.5 - center.x
              let dy = Double(y) + 0.5 - center.y
              let u = pencil || image != nil ? (dx * c + dy * s) / nib.y : dx
              if let clipStart, clipStart.2 <= d * nib.y + 2,
                dot2(P(Double(x) + 0.5, Double(y) + 0.5) - clipStart.0, clipStart.1) < 0
              {
                continue
              }
              if let clipEnd, clipEnd.2 <= d * nib.y + 2,
                dot2(P(Double(x) + 0.5, Double(y) + 0.5) - clipEnd.0, clipEnd.1) < 0
              {
                continue
              }
              let v = pencil || image != nil ? flip * (dy * c - dx * s) : dy
              let squared = u * u + v * v
              guard squared <= (radius + aa / 2) * (radius + aa / 2) else { continue }
              let dist = sqrt(squared)
              var a = aa == 0 ? 1 : min(1, (radius - dist) / aa + 0.5)
              if soften > 0 { a *= min(1, max(0, (radius - dist) / (soften * radius))) }
              if let fx {
                a *=
                  alpha * Tips.coverage(image, u / radius, v / radius)
                  * Tips.texture(x, y, fx.texture, fx.textureScale)
                if !air { a *= flow }
              }
              if pencil && fx == nil {
                var hash = UInt32(truncatingIfNeeded: x &* 0x9e37_79b1 ^ y &* 0x85eb_ca77)
                hash = (hash ^ (hash >> 16)) &* 0x7feb_352d
                a *= 1 - brush.grain * Double(hash >> 24) / 255
              }
              guard a > 0 else { continue }

              let i = y % edge * edge + x % edge
              if air {
                a =
                  Double(mask[i]) / 255
                  + (Double(region?[i] ?? 255) / 255 - Double(mask[i]) / 255) * a * brush.flow
                  * flow
              }
              let value = UInt8((min(1, a) * 255).rounded())
              if let region {
                mask[i] = max(
                  mask[i], air ? min(region[i], value) : CoverageMask.multiply(region[i], value))
              } else {
                mask[i] = max(mask[i], value)
              }
            }
          }
        }
      }
    }
  }
}

package final class PaintDocument {
  package struct Layer: Equatable {
    package var ink: [InkPath]?, reference = false
    package var preservedSource: (file: String, x: Int, y: Int)?
    package var extensions = [String: String](), attachments = [String: Data]()
    package var name: String
    package var id = UUID(), locked = false, alphaLock = false
    package var version = UUID()
    package var parent: UUID?
    package var group = false, isolated = true, clipped = false
    package var blend = Blend.normal
    package var mask: CoverageMask?
    package var adjustment: Adjustment?
    package var paintable: Bool { !group && adjustment == nil }
    var canBase: Bool { paintable || (group && isolated) }
    var payload: Int {
      (ink?.reduce(0) { $0 + $1.marks.count * 80 + $1.nodes.count * 80 } ?? 0) + area
        * (tiles.count * 4 + (mask?.tiles.count ?? 0))
    }
    package static func == (a: Self, b: Self) -> Bool {
      a.ink == b.ink && a.reference == b.reference && a.name == b.name && a.locked == b.locked
        && a.alphaLock == b.alphaLock
        && a.opacity == b.opacity && a.visible == b.visible && a.tiles == b.tiles
        && a.parent == b.parent
        && a.group == b.group && a.isolated == b.isolated && a.clipped == b.clipped
        && a.blend == b.blend && a.mask == b.mask && a.adjustment == b.adjustment
    }
    package var opacity = 1.0, visible = true
    var tiles = [Int: Tile]()
  }
  struct Change {
    let index: Int, before: Tile?, after: Tile?
  }
  struct Stack {
    var layers: [Layer]
    var selected: Int
    var target: Bool
  }
  enum Edit {
    case tree(Stack, Stack, Int)
    case transform(Int, Layer, Layer, CoverageMask?, CoverageMask?, P, P)
    case paint(Int, [Change])
    case insert(Int, Layer)
    case delete(Int, Layer)
    case opacity(Int, Double, Double)
    case visibility(Int, Bool)
    case move(Int, Int)
    case rename(Int, String, String)
    case lock(Int, Bool, Bool)
    case paper(Pixel, Bool, Pixel, Bool)
    var bytes: Int {
      switch self {
      case .transform(_, let a, let b, let m, let n, _, _):
        return a.payload + b.payload + area * ((m?.tiles.count ?? 0) + (n?.tiles.count ?? 0))
      case .tree(_, _, let bytes): return bytes
      case .paint(_, let changes):
        return changes.reduce(0) { $0 + (($1.before?.count ?? 0) + ($1.after?.count ?? 0)) * 4 }
      case .insert(_, let layer), .delete(_, let layer): return layer.tiles.count * area * 4 + 128
      default: return 128
      }
    }
  }
  private var nextNumber = 4
  package func addLayer() {
    guard stroke == nil else { return }
    insertNode(Layer(name: "Layer \(nextNumber)"))
    nextNumber += 1
  }
  package func deleteLayer() {
    guard stroke == nil, layers.count > 1 else { return }
    if advanced { removeBranch() } else { record(.delete(selected, layers[selected])) }
  }
  package func setOpacity(_ value: Double) {
    let clipped = max(0, min(1, value))
    guard stroke == nil, layers[selected].opacity != clipped else { return }
    record(.opacity(selected, layers[selected].opacity, clipped))
  }
  package func toggleVisibility() {
    guard stroke == nil else { return }
    record(.visibility(selected, layers[selected].visible))
  }
  package let width: Int, height: Int, budget: Int
  package var view = ViewMap()
  package private(set) var layers = (1...3).map { Layer(name: "Layer \($0)") }, selected = 1
  var rotationPivot: P?
  package var selection: CoverageMask? {
    didSet {
      rotationPivot = nil
      selectionVersion &+= 1
    }
  }
  package var selectionVersion = 0
  package var previousSelection: CoverageMask?
  package var floating: Floating?
  var previewTiles: [Int: Tile]?
  package var guides = Guides()
  package var eraseMode = 1, eraseScope = 0
  var swipe: Swipe?
  package var lastSwipeRedraws = 0
  var stroke: PaintStroke?
  var advanced = false
  package var onMask = false
  var maskStroke = false
  var prefix = [Int: Backdrop]()
  package var previewBlend: Blend? {
    didSet {
      advanced = true
      invalidateAll()
    }
  }
  package var previewAdjustment: Adjustment? { didSet { invalidateAll() } }
  package var operations = 0
  package var cacheBytes: Int { prefix.values.reduce(0) { $0 + area * 4 + ($1.base?.count ?? 0) } }

  package var name = "Untitled"
  package let sessionID = UUID()
  private var positions = [UUID()], redoPositions = [UUID]()
  package var position: UUID { positions.last! }
  package lazy var savedPosition: UUID = positions[0]
  private var past = [Edit](), future = [Edit]()
  package private(set) var historyBytes = 0
  package init(_ width: Int = 4000, _ height: Int = 3000, budget: Int = 512 * 1024 * 1024) {
    self.width = width
    self.height = height
    self.budget = budget
  }
  package func select(_ i: Int) {
    if stroke == nil && layers.indices.contains(i) {
      if selected != i { onMask = false }
      selected = i
    }
  }
  package func begin(_ brush: PaintBrush, color: Pixel, erase: Bool) {
    guard floating == nil, paintBlock == nil else { return }
    maskStroke = onMask && layers[selected].mask != nil
    prefix.removeAll()
    if vectorTarget && !erase && brush.wet { return }
    stroke = PaintStroke(brush, color, erase)
    if vectorTarget {
      advanced = true
      if erase { swipe = Swipe(self, brush) } else { stroke?.capture = Capture() }
    }
    stroke?.guides = guides
    stroke?.selection = vectorTarget ? nil : selection
    if brush.wet && !erase && !maskStroke {
      advanced = true
      stroke?.wet = WetStroke(self)
    }
  }
  package func tick(_ time: Double) -> Bool {
    stroke?.tick(time, width: width, height: height) ?? false
  }
  package func append(_ sample: Sample) {
    guard sample.kind != "touch" else { return }
    if let swipe {
      swipe.sample(view.doc(sample.p), self)
      return
    }
    stroke?.receive(sample, view: view, width: width, height: height)
  }
  package func pixel(_ x: Int, _ y: Int) -> Pixel {
    precondition((0..<width).contains(x) && (0..<height).contains(y))
    let id = y / edge * ((width + edge - 1) / edge) + x / edge
    let i = y % edge * edge + x % edge
    if advanced {
      return composedTile(id, background: showPaper ? paper : .zero, checker: !showPaper)[i]
    }
    var result = showPaper ? paper : Pixel(repeating: ((x / 12 + y / 12) % 2 == 0 ? 212 : 242))
    result.w = 255
    for (n, layer) in layers.enumerated() where layer.visible {
      var color = layer.tiles[id]?[i] ?? .zero
      if n == selected, let s = stroke, let mask = s.masks[id] {
        color = composite(
          color, s.color, s.brush.opacity * Double(mask[i]) / 255, erase: s.erase,
          preserve: layers[selected].alphaLock)
      }
      result = composite(
        result, color, n == selected ? previewOpacity ?? layer.opacity : layer.opacity, erase: false
      )
    }
    return result
  }
  var invalid = Set<Int>()
  package var canUndo: Bool { !past.isEmpty }
  package var canRedo: Bool { !future.isEmpty }
  package var dirty: Bool { position != savedPosition || stroke != nil }
  private var dropped = false
  package var active: Bool { stroke != nil }
  package private(set) var paper = Pixel(repeating: 255), showPaper = true
  package func setPaper(_ color: Pixel, visible: Bool) {
    guard stroke == nil && (color != paper || visible != showPaper) else { return }
    record(.paper(paper, showPaper, color, visible))
  }
  package var historyCount: Int { past.count }
  package var smoothed: (P, Double)? {
    guard let s = stroke, let p = s.filtered else { return nil }
    return (p, s.filteredForce)
  }
  package var previewOpacity: Double?
  package func invalidateAll() {
    prefix.removeAll()
    if layers.contains(where: { $0.adjustment != nil }) { invalid.formUnion(0..<tileCount) }
    for layer in layers { invalid.formUnion(layer.tiles.keys) }
  }
  package func flush(_ upload: (Int, Int, Int, Int, [Pixel]) -> Void) {
    if let s = stroke {
      invalid.formUnion(s.changed)
      s.changed.removeAll(keepingCapacity: true)
    }
    let columns = (width + edge - 1) / edge
    var buffer = Tile(repeating: .zero, count: area)
    var paperSwatches: [Pixel]?
    var emptyResult: Tile?
    for id in invalid {
      let x = id % columns * edge
      let y = id / columns * edge
      let w = min(edge, width - x)
      let h = min(edge, height - y)
      if advanced {
        // Adjustment layers may change the paper everywhere. Empty regions
        // share a uniform result and do not need repeated color conversions.
        if showPaper && stroke == nil && previewTiles?[id] == nil
          && !layers.contains(where: { $0.tiles[id] != nil || $0.mask?.tiles[id] != nil })
        {
          if emptyResult == nil { emptyResult = composedTile(id, background: paper) }
          upload(x, y, w, h, emptyResult!)
        } else {
          upload(
            x, y, w, h, composedTile(id, background: showPaper ? paper : .zero, checker: !showPaper)
          )
        }
        continue
      }
      // Resolve dictionary entries once per tile. Untouched layers cost no pixel loop.
      if showPaper {
        buffer.withUnsafeMutableBufferPointer { $0.update(repeating: paper) }
      } else {
        for j in 0..<h {
          for i in 0..<w {
            let v: UInt8 = ((x + i) / 12 + (y + j) / 12) % 2 == 0 ? 212 : 242
            buffer[j * edge + i] = Pixel(v, v, v, 255)
          }
        }
      }
      for (n, layer) in layers.enumerated() where layer.visible {
        var tile = layer.tiles[id]
        let live = n == selected ? stroke : nil
        let mask = live?.masks[id]
        guard tile != nil || mask != nil else { continue }
        let opacity = n == selected ? previewOpacity ?? layer.opacity : layer.opacity
        if let live, let mask {
          let blank = tile == nil && !layer.alphaLock
          tile = live.resolved(id, tile, mask, layer.alphaLock)
          if blank {
            if showPaper && !layers.prefix(n).contains(where: { $0.visible && $0.tiles[id] != nil })
            {
              if paperSwatches == nil {
                paperSwatches = live.swatches.map { composite(paper, $0, opacity, erase: false) }
              }
              let colors = paperSwatches!
              for i in 0..<area { buffer[i] = colors[Int(mask[i])] }
              continue
            }
          }
        }
        guard let tile else { continue }
        for i in 0..<area {
          let c = tile[i]
          if c.w > 0 { buffer[i] = composite(buffer[i], c, opacity, erase: false) }
        }
      }
      upload(x, y, w, h, buffer)
    }
    invalid.removeAll(keepingCapacity: true)
  }
  package func cancel() {
    if swipe != nil {
      swipe = nil
      cancelTransform()
    }
    if let s = stroke { invalid.formUnion(s.masks.keys) }
    stroke = nil
    prefix.removeAll()
  }
  package private(set) var revision = 0, redrawnTiles = 0, strokeTiles = 0
  package private(set) var endpoint: P?
  package private(set) var zeroTwistSize = false
  package func commit(fullRedraw: Bool = false) {
    zeroTwistSize = false
    guard let s = stroke else { return }
    if let swipe {
      self.swipe = nil
      stroke = nil
      lastSwipeRedraws = swipe.redraws
      if let result = swipe.result { replaceInk(result, reuse: true) }
      return
    }
    s.fullRedraw = fullRedraw
    strokeTiles = s.masks.count
    s.finish(width: width, height: height)
    if s.last != nil && !s.hasDiameter && s.brush.motion?.drivers.first?.source == 4 {
      // Don't leave an invisible, selectable path on a vector layer.
      zeroTwistSize = true
      cancel()
      return
    }
    endpoint = s.last?.0
    redrawnTiles = s.redraw?.count ?? 0
    // The displayed live mask and its committed layer have the same pixels.
    // Only queued changes, catch-up and taper need another presentation.
    invalid.formUnion(s.changed)
    stroke = nil
    prefix.removeAll()
    if s.capture != nil {
      finishInk(s)
      return
    }
    if maskStroke {
      commitMask(s)
      return
    }
    var changes = [Change]()
    for (id, mask) in s.masks {
      let old = layers[selected].tiles[id]
      if s.erase && old == nil { continue }
      let tile = s.resolved(id, old, mask, layers[selected].alphaLock)
      let next = tile.allSatisfy { $0 == .zero } ? nil : tile
      if next != old { changes.append(Change(index: id, before: old, after: next)) }
    }
    guard !changes.isEmpty else { return }
    let pending = invalid
    record(.paint(selected, changes))
    invalid = pending
  }
  func record(_ edit: Edit) {
    _ = savedPosition
    positions.append(UUID())
    redoPositions.removeAll()
    revision += 1
    apply(edit, true)
    historyBytes -= future.reduce(0) { $0 + $1.bytes }
    future.removeAll()
    past.append(edit)
    historyBytes += edit.bytes
    while historyBytes > budget && !past.isEmpty {
      dropped = true
      discardOldest()
    }
  }
  private func apply(_ edit: Edit, _ forward: Bool) {
    rotationPivot = nil
    if case .transform(let i, let a, let b, let from, let to, let prior, let next) = edit {
      invalidateAll()
      layers[i] = forward ? b : a
      selected = i
      selection = forward ? to : from
      rotationPivot = forward ? next : prior
      onMask = false
      invalidateAll()
      return
    }
    if case .tree(let a, let b, _) = edit {
      invalidateAll()
      let state = forward ? b : a
      layers = state.layers
      selected = state.selected
      onMask = state.target
      advanced = true
      invalidateAll()
      return
    }
    if advanced { if case .paint = edit {} else { invalidateAll() } }
    let previous = selected
    defer {
      if previous != selected { onMask = false }
      if advanced { if case .paint = edit {} else { invalidateAll() } }
    }
    switch edit {
    case .paint(let i, let changes):
      invalid.formUnion(changes.map { $0.index })
      selected = i
    case .opacity(let i, _, _), .visibility(let i, _):
      invalid.formUnion(layers[i].tiles.keys)
      selected = i
    case .insert(_, let layer), .delete(_, let layer): invalid.formUnion(layer.tiles.keys)
    case .move(let a, let b): invalid.formUnion(layers[forward ? a : b].tiles.keys)
    case .rename(let i, _, _), .lock(let i, _, _): selected = i
    case .transform, .tree, .paper: break
    }
    switch edit {
    case .transform, .tree: break
    case .paint(let i, let changes):
      for c in changes { layers[i].tiles[c.index] = forward ? c.after : c.before }
      layers[i].version = UUID()
    case .rename(let i, let a, let b): layers[i].name = forward ? b : a
    case .lock(let i, let alpha, let before):
      if alpha {
        layers[i].alphaLock = forward ? !before : before
      } else {
        layers[i].locked = forward ? !before : before
      }
    case .move(let a, let b):
      let from = forward ? a : b
      let to = forward ? b : a
      let layer = layers.remove(at: from)
      layers.insert(layer, at: to)
      selected = to
    case .paper(let a, let b, let c, let d):
      paper = forward ? c : a
      showPaper = forward ? d : b
    case .insert(let i, let layer):
      if forward {
        layers.insert(layer, at: i)
        selected = i
      } else {
        layers.remove(at: i)
        selected = i - 1
      }
    case .delete(let i, let layer):
      if forward {
        layers.remove(at: i)
        selected = min(i, layers.count - 1)
      } else {
        layers.insert(layer, at: i)
        selected = i
      }
    case .opacity(let i, let before, let after): layers[i].opacity = forward ? after : before
    case .visibility(let i, let visible): layers[i].visible = forward ? !visible : visible
    }
  }
  package func undo() {
    guard stroke == nil, let e = past.popLast() else { return }
    redoPositions.append(positions.removeLast())
    apply(e, false)
    future.append(e)
  }
  package func redo() {
    guard stroke == nil, let e = future.popLast() else { return }
    positions.append(redoPositions.removeLast())
    apply(e, true)
    past.append(e)
  }
}

package final class Painter {
  package init() {}
  package private(set) var documents = [PaintDocument()]
  package private(set) var front = 0
  private let placeholder = PaintDocument(1, 1)
  package var current: PaintDocument { documents.isEmpty ? placeholder : documents[front] }
  package var round = PaintBrush(), eraser = PaintBrush(tip: .eraser), erasing = false
  package var pencil = PaintBrush(tip: .pencil, size: 8, smoothing: 1, pressureMode: 1, amount: 15)
  package var airbrush = PaintBrush(
    tip: .airbrush, size: 80, smoothing: 1, pressureMode: 1, amount: 10)
  package var smudge = PaintBrush(tip: .smudge, motion: Motion(), size: 48)
  package var blender = PaintBrush(tip: .blender, motion: Motion(), size: 48)
  package var selectedTip = PaintBrush.Tip.round, eraseWithBrush = false
  package func choose(_ name: String) {
    guard let tip = PaintBrush.Tip(rawValue: name) else { return }
    erasing = tip == .eraser
    if !erasing { selectedTip = tip }
  }
  package var brush: PaintBrush {
    get {
      if erasing { return eraser }
      switch selectedTip {
      case .smudge: return smudge
      case .blender: return blender
      case .airbrush: return airbrush
      case .pencil: return pencil
      default: return round
      }
    }
    set {
      if erasing {
        eraser = newValue
        return
      }
      switch selectedTip {
      case .smudge: smudge = newValue
      case .blender: blender = newValue
      case .airbrush: airbrush = newValue
      case .pencil: pencil = newValue
      default: round = newValue
      }
    }
  }
  package var color = Pixel(0, 0, 0, 255)
  package func add(_ doc: PaintDocument) {
    documents.append(doc)
    focus(documents.count - 1)
  }
  package func removeTestDocument() {
    precondition(documents.count > 1 && front == documents.count - 1)
    focus(0)
    documents.removeLast()
  }
  package func focus(_ i: Int) {
    guard documents.indices.contains(i), i != front else { return }
    current.cancel()
    current.prefix.removeAll()
    front = i
  }
  package func begin(_ s: Sample) {
    guard s.kind != "touch" else { return }
    let erase = erasing || s.isEraser
    current.begin(erase ? eraser : brush, color: color, erase: erase || eraseWithBrush)
    current.append(s)
  }
}

extension PaintDocument {
  // Incoming rows are premultiplied RGBA, cropped against document bounds.
  package func loadPixels(_ pixels: [Pixel], width w: Int, height h: Int) {
    precondition(w > 0 && h > 0 && pixels.count == w * h && !active && revision == 0)
    let columns = (width + edge - 1) / edge
    for y in stride(from: 0, to: min(height, h), by: edge) {
      for x in stride(from: 0, to: min(width, w), by: edge) {
        var tile = Tile(repeating: .zero, count: area)
        for j in 0..<min(edge, min(height, h) - y) {
          let start = (y + j) * w + x
          let n = min(edge, min(width, w) - x)
          tile.replaceSubrange(j * edge..<j * edge + n, with: pixels[start..<start + n])
        }
        if tile.allSatisfy({ $0 == .zero }) { continue }
        let id = y / edge * columns + x / edge
        layers[selected].tiles[id] = tile
        invalid.insert(id)
      }
    }
  }
}
extension PaintDocument {
  package func duplicate() {
    guard !active else { return }
    if advanced {
      copyBranch()
      return
    }
    var copy = layers[selected]
    copy.id = UUID()
    copy.name += " copy"
    record(.insert(selected + 1, copy))
  }
  package func rename(_ title: String) {
    let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !active, !name.isEmpty, name != layers[selected].name else { return }
    record(.rename(selected, layers[selected].name, name))
  }
  package func move(to: Int) {
    guard !active, layers.indices.contains(to), to != selected else { return }
    if advanced { moveBranch(to: to) } else { record(.move(selected, to)) }
  }
  package func lock(alpha: Bool) {
    guard layers[selected].preservedSource == nil, !active else { return }
    let layer = layers[selected]
    record(.lock(selected, alpha, alpha ? layer.alphaLock : layer.locked))
  }
  package func clear() {
    if vectorTarget {
      if selection == nil { replaceInk([]) }
      return
    }
    if let selection {
      paintRegion(selection, color: Pixel(repeating: 255), clear: true)
      return
    }
    if onMask {
      resetMask()
      return
    }
    let layer = layers[selected]
    guard !active, !isLocked(selected), !layer.tiles.isEmpty else { return }
    record(
      .paint(selected, layer.tiles.map { Change(index: $0.key, before: $0.value, after: nil) }))
  }
  package func importLayer(_ pixels: [Pixel], named name: String) {
    guard !active else { return }
    let temp = PaintDocument(width, height)
    temp.loadPixels(pixels, width: width, height: height)
    var layer = temp.layers[temp.selected]
    layer.name = name
    insertNode(layer)
  }
  package func thumbnail(_ index: Int) -> [Pixel] {
    var pixels = [Pixel](repeating: .zero, count: 1200)
    let columns = (width + edge - 1) / edge
    for i in pixels.indices {
      let x = (i % 40 * 2 + 1) * width / 80
      let y = (i / 40 * 2 + 1) * height / 60
      pixels[i] =
        layers[index].tiles[y / edge * columns + x / edge]?[y % edge * edge + x % edge] ?? .zero
    }
    return pixels
  }
  package func flattened(transparent: Bool) -> [Pixel] {
    if advanced { return composedImage(transparent) }
    var pixels = [Pixel](repeating: transparent ? .zero : paper, count: width * height)
    let columns = (width + edge - 1) / edge
    for layer in layers where layer.visible {
      for (id, tile) in layer.tiles {
        let x = id % columns * edge
        let y = id / columns * edge
        for j in 0..<min(edge, height - y) {
          for i in 0..<min(edge, width - x) {
            let c = tile[j * edge + i]
            if c.w == 0 { continue }
            let at = (j + y) * width + x + i
            pixels[at] = composite(pixels[at], c, layer.opacity, erase: false)
          }
        }
      }
    }
    return pixels
  }
}

extension PaintBrush {
  package static func roundTip(_ size: Double) -> PaintBrush { PaintBrush(size: size) }
}

extension PaintDocument {
  func discardOldest() {
    if !past.isEmpty {
      historyBytes -= past.removeFirst().bytes
      positions.removeFirst()
      dropped = true
    } else if !future.isEmpty {
      historyBytes -= future.removeFirst().bytes
      redoPositions.removeFirst()
    }
  }
  package var memory: Int { layers.reduce(historyBytes) { $0 + $1.payload } + width * height * 4 }
  package func initialize(_ nodes: [Layer], paper: Pixel, visible: Bool, selected: Int = 0) {
    precondition(nodes.indices.contains(selected) && revision == 0)
    layers = nodes
    self.selected = selected
    self.paper = paper
    showPaper = visible
    advanced = true
    invalidateAll()
  }
  package func snapshotCopy() -> PaintDocument {
    let copy = PaintDocument(width, height)
    copy.name = name
    copy.initialize(layers, paper: paper, visible: showPaper, selected: selected)
    return copy
  }
  package func planeAt(_ index: Int) -> [Pixel] { plane(layers[index]) }
  package static func node(_ title: String, pixels: [Pixel]? = nil, width: Int = 1) -> Layer {
    var l = Layer(name: title)
    if let pixels {
      let d = PaintDocument(width, pixels.count / width)
      d.loadPixels(pixels, width: width, height: d.height)
      l.tiles = d.layers[d.selected].tiles
    }
    return l
  }
  package func maskBytes(_ index: Int) -> [UInt8]? {
    guard let mask = layers[index].mask else { return nil }
    var result = [UInt8](repeating: 255, count: width * height)
    for (k, tile) in mask.tiles {
      let x = k % columns * edge
      let y = k / columns * edge
      let w = min(edge, width - x)
      for j in 0..<min(edge, height - y) {
        let i = (y + j) * width + x
        result.replaceSubrange(i..<i + w, with: tile[j * edge..<j * edge + w])
      }
    }
    return result
  }
}
extension CoverageMask {
  package init(layerBytes: [UInt8], width: Int, enabled: Bool) {
    self.init(layerBytes.map { 255 - $0 }, width: width)
    self.enabled = enabled
    tiles = tiles.mapValues { $0.map { 255 - $0 } }
  }
}
extension Painter {
  package static let limit = 1024 * 1024 * 1024
  package var used: Int { documents.reduce(0) { $0 + $1.memory } }
  package var available: Int { max(0, Self.limit - used) }
  package var canChange: Bool { !current.active && current.floating == nil }
  package func trimHistory(_ limit: Int = 512 * 1024 * 1024) {
    let order = documents.filter { $0 !== current } + [current]
    var excess = max(used - Self.limit, documents.reduce(0) { $0 + $1.historyBytes } - limit)
    for d in order {
      while excess > 0 && (d.canUndo || d.canRedo) {
        let before = d.historyBytes
        d.discardOldest()
        excess -= before - d.historyBytes
      }
    }
  }
  @discardableResult package func openTab(_ d: PaintDocument) -> Bool {
    guard canChange, d.memory <= available else { return false }
    current.prefix.removeAll()
    front = documents.isEmpty ? 0 : front + 1
    documents.insert(d, at: front)
    return true
  }
  @discardableResult package func closeTab(_ index: Int) -> Bool {
    guard canChange, documents.indices.contains(index) else { return false }
    documents.remove(at: index)
    if index < front { front -= 1 }
    front = max(0, min(front, documents.count - 1))
    return true
  }
}
extension PaintDocument.Layer { package var payloadBytes: Int { payload } }
