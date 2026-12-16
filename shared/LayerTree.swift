import Foundation

// The stack is in drawing order, with each group immediately after its children.
// A subtree is therefore a contiguous range, including for nested groups.
extension PaintDocument {
  package func ancestors(_ index: Int) -> [Int] {
    var p = layers[index].parent
    var result = [Int]()
    while let id = p, let i = layers.firstIndex(where: { $0.id == id }) {
      result.append(i)
      p = layers[i].parent
    }
    return result
  }
  func branch(_ i: Int) -> ClosedRange<Int> {
    var start = i
    if layers[i].group {
      while start > 0 && ancestors(start - 1).contains(i) { start -= 1 }
    }
    return start...i
  }
  var below: Int? {
    layers.indices.last { $0 < selected && layers[$0].parent == layers[selected].parent }
  }
  package func isLocked(_ i: Int) -> Bool {
    layers[i].locked || ancestors(i).contains { layers[$0].locked }
  }
  func hidden(_ i: Int) -> Bool {
    !layers[i].visible || ancestors(i).contains { !layers[$0].visible }
  }
  package var paintBlock: String? {
    if isLocked(selected) { return "Unlock the layer or its group first." }
    if hidden(selected) { return "Show the layer and its group first." }
    if onMask && layers[selected].mask != nil { return nil }
    return layers[selected].paintable ? nil : "Select a paint layer or a mask."
  }
  package var canClip: Bool {
    if layers[selected].clipped { return true }
    let parent = layers[selected].parent
    guard
      let b = layers.indices.last(where: {
        $0 < selected && layers[$0].parent == parent && !layers[$0].clipped
      })
    else { return false }
    return layers[b].canBase
  }
  package var canRemove: Bool { branch(selected).count < layers.count }
  func editStack(_ cost: Int = 256, _ change: (inout Stack) -> Void) {
    guard !active else { return }
    let old = Stack(layers: layers, selected: selected, target: onMask)
    var new = old
    change(&new)
    record(.tree(old, new, cost))
  }
  func insertNode(_ node: Layer) {
    var node = node
    node.parent = layers[selected].parent
    if !advanced && node.paintable {
      record(.insert(selected + 1, node))
      return
    }
    editStack(256 + node.payload) {
      $0.selected += 1
      $0.layers.insert(node, at: $0.selected)
      $0.target = false
    }
  }
  func removeBranch() {
    guard canRemove else { return }
    let r = branch(selected)
    editStack(layers[r].reduce(256) { $0 + $1.payload }) {
      $0.layers.removeSubrange(r)
      $0.selected = min(r.lowerBound, $0.layers.count - 1)
      $0.target = false
    }
  }
  func copyBranch() {
    let r = branch(selected)
    var nodes = Array(layers[r])
    let ids = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, UUID()) })
    for i in nodes.indices {
      nodes[i].id = ids[nodes[i].id]!
      if let p = nodes[i].parent, let replacement = ids[p] { nodes[i].parent = replacement }
    }
    nodes[nodes.count - 1].name += " copy"
    editStack {
      $0.layers.insert(contentsOf: nodes, at: $0.selected + 1)
      $0.selected += nodes.count
    }
  }
  package func wrapGroup() {
    var group = Layer(name: "Group")
    group.group = true
    group.parent = layers[selected].parent
    editStack {
      $0.layers[$0.selected].parent = group.id
      $0.selected += 1
      $0.layers.insert(group, at: $0.selected)
      $0.target = false
    }
  }
  package func moveOut() {
    guard let group = ancestors(selected).first else { return }
    relocate(group + 1, layers[group].parent)
  }
  func moveBranch(to target: Int) {
    guard !branch(selected).contains(target) else { return }
    if layers[target].group {
      // A folder drop always places the branch inside, at the top.
      if layers[selected].parent == layers[target].id && selected == target - 1 { return }
      relocate(target, layers[target].id)
    } else {
      relocate(target > selected ? target + 1 : target, layers[target].parent)
    }
  }
  func relocate(_ slot: Int, _ parent: UUID?) {
    let r = branch(selected)
    var nodes = Array(layers[r])
    nodes[nodes.count - 1].parent = parent
    let destination = slot > selected ? slot - r.count : slot
    editStack {
      $0.layers.removeSubrange(r)
      $0.layers.insert(contentsOf: nodes, at: destination)
      $0.selected = destination + nodes.count - 1
    }
  }
  package func setBlend(_ mode: Blend) {
    previewBlend = nil
    guard layers[selected].canBase, layers[selected].blend != mode else { return }
    editStack { $0.layers[$0.selected].blend = mode }
  }
  package func toggleIsolation() {
    guard layers[selected].group else { return }
    editStack { $0.layers[$0.selected].isolated.toggle() }
  }
  package func toggleClip() {
    guard canClip else { return }
    editStack { $0.layers[$0.selected].clipped.toggle() }
  }
  package func addAdjustment(_ kind: Adjustment.Kind) {
    var node = Layer(name: kind.rawValue)
    node.adjustment = Adjustment(kind)
    insertNode(node)
  }
  package func changeAdjustment(_ a: Adjustment) {
    previewAdjustment = nil
    guard let original = layers[selected].adjustment, original.kind == a.kind, original != a else {
      return
    }
    editStack { $0.layers[$0.selected].adjustment = a }
  }
  package func addMask() {
    guard layers[selected].mask == nil else {
      onMask = true
      return
    }
    editStack {
      $0.layers[$0.selected].mask = CoverageMask()
      $0.target = true
    }
  }
  package func toggleMask() {
    guard layers[selected].mask != nil else { return }
    editStack { $0.layers[$0.selected].mask?.enabled.toggle() }
  }
  package func removeMask() {
    guard let m = layers[selected].mask else { return }
    editStack(256 + m.tiles.count * area) {
      $0.layers[$0.selected].mask = nil
      $0.target = false
    }
  }
  func resetMask() {
    guard !isLocked(selected), let m = layers[selected].mask, !m.tiles.isEmpty else { return }
    editStack(256 + m.tiles.count * area) { $0.layers[$0.selected].mask?.tiles.removeAll() }
  }
  func commitMask(_ s: PaintStroke) {
    guard var mask = layers[selected].mask else { return }
    var touched = 0
    for (id, dab) in s.masks {
      let t = paintedMask(mask, id, s, dab)
      let next = t.allSatisfy { $0 == 255 } ? nil : t
      if next != mask.tiles[id] {
        mask.tiles[id] = next
        touched += 1
      }
    }
    if touched == 0 { return }
    let pending = invalid
    editStack(256 + 2 * touched * area) { $0.layers[$0.selected].mask = mask }
    invalid = pending
  }
  package func applyMask() {
    let layer = layers[selected]
    guard layer.paintable, !isLocked(selected), let m = layer.mask else { return }
    var result = layer
    for (id, var tile) in layer.tiles {
      guard let mask = m.tiles[id] else { continue }
      for i in tile.indices {
        for k in 0..<4 { tile[i][k] = CoverageMask.multiply(tile[i][k], mask[i]) }
      }
      result.tiles[id] = tile.allSatisfy { $0 == .zero } ? nil : tile
    }
    result.ink = nil
    result.version = UUID()
    result.mask = nil
    editStack(256 + layer.payload + result.payload) {
      $0.layers[$0.selected] = result
      $0.target = false
    }
  }
  package func maskThumb(_ index: Int) -> [Pixel] {
    let mask = layers[index].mask
    return (0..<1200).map { i in
      let x = (i % 40 * 2 + 1) * width / 80
      let y = (i / 40 * 2 + 1) * height / 60
      let gray = mask?.tiles[y / edge * columns + x / edge]?[y % edge * edge + x % edge] ?? 255
      return Pixel(gray, gray, gray, 255)
    }
  }
  package var mergeBlock: String? {
    if layers[selected].group { return "A group cannot merge down." }
    guard let b = below else { return "No layer below in this group." }
    if !layers[b].paintable { return "Merge onto a paint layer." }
    if hidden(selected) || hidden(b) { return "Show both layers and their groups first." }
    if isLocked(selected) || isLocked(b) { return "Unlock both layers and their groups first." }
    return nil
  }
  @discardableResult package func mergeDown() -> String? {
    if let reason = mergeBlock { return reason }
    guard !active, let b = below else { return nil }
    let upper = layers[selected]
    var result = layers[b]
    let wasVector = result.ink != nil
    if let top = upper.ink, let bottom = result.ink, upper.blend == .normal, upper.opacity == 1,
      !upper.clipped, upper.mask == nil
    {
      result.ink = bottom + top
      result.tiles = repaint(bottom + top)
      result.version = UUID()
      editStack(upper.payload + result.payload) {
        $0.layers[b] = result
        $0.layers.remove(at: $0.selected)
        $0.selected = b
        $0.target = false
      }
      return nil
    }
    result.ink = nil
    let ids = Set(result.tiles.keys).union(upper.tiles.keys)
    var changed = false
    var before = [Int: Tile]()
    for id in ids {
      before[id] = composedTile(id, background: paper, live: false)
      let tile = composedTile(id, background: .zero, pair: [b, selected], live: false)
      result.tiles[id] = tile.allSatisfy { $0 == .zero } ? nil : tile
    }
    result.mask = nil
    result.version = UUID()
    result.opacity = 1
    editStack(256 + upper.payload + layers[b].payload + result.payload) {
      $0.layers[b] = result
      $0.layers.remove(at: $0.selected)
      $0.selected = b
      $0.target = false
    }
    for id in ids where before[id] != composedTile(id, background: paper, live: false) {
      changed = true
      break
    }
    if wasVector { return "Merged and rasterized the lower vector layer." }
    return changed ? "Merged. Blending now uses only the lower layer." : nil
  }
}
