import Foundation

struct PaintBrush {
  var size = 16.0, opacity = 1.0, low = 0.0, high = 1.0, bend = 0.0, minimum = 0.0
  func diameter(_ pressure: Double) -> Double {
    guard pressure > low else { return 0 }
    let t = pressure >= high ? 1 : pow((pressure - low) / (high - low), pow(4, -bend))
    return max(minimum, size * t)
  }
}

// Premultiplied 8-bit RGBA. Blank tiles are absent.
typealias Pixel = SIMD4<UInt8>
private typealias Tile = [Pixel]
private let edge = 64
private let area = edge * edge
private func composite(_ base: Pixel, _ color: Pixel, _ opacity: Double, erase: Bool) -> Pixel {
  let alpha = opacity * Double(color.w) / 255
  let result = SIMD4<Double>(base) * (1 - alpha) + (erase ? .zero : SIMD4<Double>(color) * opacity)
  return Pixel(clamping: SIMD4<Int>(result.rounded(.toNearestOrAwayFromZero)))
}

private final class PaintStroke {
  let brush: PaintBrush, color: Pixel, erase: Bool
  var masks = [Int: [UInt8]]()
  var last: (P, Double)?
  var remaining = 0.0
  init(_ brush: PaintBrush, _ color: Pixel, _ erase: Bool) {
    self.brush = brush
    self.color = erase ? Pixel(repeating: 255) : color
    self.erase = erase
  }
  func append(_ point: P, _ force: Double, width: Int, height: Int) {
    func dab(_ p: P, _ pressure: Double) {
      let d = brush.diameter(pressure)
      remaining = max(0.5, d * 0.15)
      guard d > 0 else { return }
      let r = d / 2 + 0.5
      let left = max(0, Int(floor(p.x - r)))
      let right = min(width, Int(ceil(p.x + r)))
      let top = max(0, Int(floor(p.y - r)))
      let bottom = min(height, Int(ceil(p.y + r)))
      guard left < right, top < bottom else { return }
      for y in top..<bottom {
        for x in left..<right {
          let a = r - hypot(Double(x) + 0.5 - p.x, Double(y) + 0.5 - p.y)
          guard a > 0 else { continue }
          let id = y / edge * ((width + edge - 1) / edge) + x / edge
          let i = y % edge * edge + x % edge
          let value = UInt8((min(1, a) * 255).rounded())
          if (masks[id]?[i] ?? 0) < value {
            masks[id, default: Array(repeating: 0, count: area)][i] = value
          }
        }
      }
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
      dab(start + v * t, f + (force - f) * t)
      distance += remaining
    }
    remaining = distance - length
  }
}

final class PaintDocument {
  struct Layer {
    let name: String
    var opacity = 1.0, visible = true
    fileprivate var tiles = [Int: Tile]()
  }
  private struct Change {
    let index: Int, before: Tile?, after: Tile?
  }
  private enum Edit {
    case paint(Int, [Change])
    case insert(Int, Layer)
    case delete(Int, Layer)
    case opacity(Int, Double, Double)
    case visibility(Int, Bool)
    var bytes: Int {
      switch self {
      case .paint(_, let changes):
        return changes.reduce(0) { $0 + (($1.before?.count ?? 0) + ($1.after?.count ?? 0)) * 4 }
      case .delete(_, let layer): return layer.tiles.count * area * 4 + 128
      default: return 128
      }
    }
  }
  private var nextNumber = 4
  func addLayer() {
    guard stroke == nil else { return }
    record(.insert(selected + 1, Layer(name: "Layer \(nextNumber)")))
    nextNumber += 1
  }
  func deleteLayer() {
    guard stroke == nil, layers.count > 1 else { return }
    record(.delete(selected, layers[selected]))
  }
  func setOpacity(_ value: Double) {
    let clipped = max(0, min(1, value))
    guard stroke == nil, layers[selected].opacity != clipped else { return }
    record(.opacity(selected, layers[selected].opacity, clipped))
  }
  func toggleVisibility() {
    guard stroke == nil else { return }
    record(.visibility(selected, layers[selected].visible))
  }
  let width: Int, height: Int, budget: Int
  var view = ViewMap()
  private(set) var layers = (1...3).map { Layer(name: "Layer \($0)") }, selected = 1
  private var stroke: PaintStroke?
  private var past = [Edit](), future = [Edit]()
  private(set) var historyBytes = 0
  init(_ width: Int = 4000, _ height: Int = 3000, budget: Int = 512 * 1024 * 1024) {
    self.width = width
    self.height = height
    self.budget = budget
  }
  func select(_ i: Int) {
    if stroke == nil && layers.indices.contains(i) { selected = i }
  }
  func begin(_ brush: PaintBrush, color: Pixel, erase: Bool) {
    stroke = PaintStroke(brush, color, erase)
  }
  func append(_ sample: Sample) {
    guard sample.kind != "touch" else { return }
    stroke?.append(
      view.doc(sample.p), sample.kind == "mouse" ? 1 : sample.pressure ?? 0, width: width,
      height: height)
  }
  func pixel(_ x: Int, _ y: Int) -> Pixel {
    precondition((0..<width).contains(x) && (0..<height).contains(y))
    let id = y / edge * ((width + edge - 1) / edge) + x / edge
    let i = y % edge * edge + x % edge
    var result = Pixel(repeating: 255)
    for (n, layer) in layers.enumerated() where layer.visible {
      var color = layer.tiles[id]?[i] ?? .zero
      if n == selected, let s = stroke, let mask = s.masks[id] {
        color = composite(color, s.color, s.brush.opacity * Double(mask[i]) / 255, erase: s.erase)
      }
      result = composite(result, color, layer.opacity, erase: false)
    }
    return result
  }
  func cancel() { stroke = nil }
  func commit() {
    guard let s = stroke else { return }
    stroke = nil
    var changes = [Change]()
    for (id, mask) in s.masks {
      let old = layers[selected].tiles[id]
      if s.erase && old == nil { continue }
      var tile = old ?? Tile(repeating: .zero, count: area)
      for i in mask.indices where mask[i] > 0 {
        tile[i] = composite(
          tile[i], s.color, s.brush.opacity * Double(mask[i]) / 255, erase: s.erase)
      }
      let next = tile.allSatisfy { $0 == .zero } ? nil : tile
      if next != old { changes.append(Change(index: id, before: old, after: next)) }
    }
    guard !changes.isEmpty else { return }
    record(.paint(selected, changes))
  }
  private func record(_ edit: Edit) {
    apply(edit, true)
    historyBytes -= future.reduce(0) { $0 + $1.bytes }
    future.removeAll()
    past.append(edit)
    historyBytes += edit.bytes
    while historyBytes > budget && !past.isEmpty { historyBytes -= past.removeFirst().bytes }
  }
  private func apply(_ edit: Edit, _ forward: Bool) {
    switch edit {
    case .paint(let i, let changes):
      for c in changes { layers[i].tiles[c.index] = forward ? c.after : c.before }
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
  func undo() {
    guard stroke == nil, let e = past.popLast() else { return }
    apply(e, false)
    future.append(e)
  }
  func redo() {
    guard stroke == nil, let e = future.popLast() else { return }
    apply(e, true)
    past.append(e)
  }
}

final class Painter {
  private(set) var documents = [PaintDocument()]
  private(set) var front = 0
  var current: PaintDocument { documents[front] }
  var round = PaintBrush(), eraser = PaintBrush(), erasing = false
  var color = Pixel(0, 0, 0, 255)
  func add(_ doc: PaintDocument) {
    documents.append(doc)
    focus(documents.count - 1)
  }
  func focus(_ i: Int) {
    guard documents.indices.contains(i), i != front else { return }
    current.cancel()
    front = i
  }
  func begin(_ s: Sample) {
    guard s.kind != "touch" else { return }
    let erase = erasing || s.isEraser
    current.begin(erase ? eraser : round, color: color, erase: erase)
    current.append(s)
  }
}
