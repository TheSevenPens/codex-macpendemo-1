import Cocoa
import Core
import MacShell

@MainActor final class InkUI {
  unowned let host: Studio
  var doc: PaintDocument { host.doc }
  var surface: Canvas { host.surface }
  let line = CAShapeLayer(), anchors = CAShapeLayer()
  var shown = false, all = false, color = 0, erase = 1, scope = 0
  var stamp = [UUID](), cachedIndex = -1, lastZoom = 0.0
  init(_ host: Studio) {
    self.host = host
    for layer in [line, anchors] {
      host.surface.layer?.addSublayer(layer)
      layer.fillColor = nil
    }
    if !testing && !measuring {
      let u = UserDefaults.standard
      shown = u.bool(forKey: "ink.shown")
      all = u.bool(forKey: "ink.all")
      color = min(3, max(0, u.integer(forKey: "ink.color")))
    }
  }
  func persist() {
    stamp = []
    if !testing && !measuring {
      let u = UserDefaults.standard
      u.set(shown, forKey: "ink.shown")
      u.set(all, forKey: "ink.all")
      u.set(color, forKey: "ink.color")
    }
    surface.display.pending = true
  }
  func snapshot(_ s: inout Snapshot) {
    let d = doc
    d.eraseMode = erase
    d.eraseScope = scope
    s.values["ink.target"] = d.vectorTarget ? 1 : 0
    s.values["ink.erase"] = Double(erase)
    s.values["ink.scope"] = Double(scope)
    s.values["ink.paths"] = all ? 1 : 0
    s.values["ink.color"] = Double(color)
    if shown { s.checked.insert("view.showVectorPaths") }
    if d.layers[d.selected].reference { s.checked.insert("layer.reference") }
    if !d.vectorTarget || d.isLocked(d.selected) {
      s.disabled["layer.rasterize"] = "Choose an unlocked vector layer."
    }
    if d.vectorTarget {
      s.disabled["tool.fill"] = "Fill on a pixel layer below the lines."
      for key in ["edit.cut"] { s.disabled[key] = "Rasterize before editing individual pixels." }
      if d.selection != nil {
        s.disabled["edit.clear"] = "Rasterize before clearing a pixel selection."
      }
    }
  }
  func run(_ id: String) -> Bool {
    if doc.floating != nil { return false }
    switch id {
    case "layer.newVector":
      doc.addVector()
      if host.model.brush.wet { host.model.choose("Round") }
      host.regionUI.reset()
      host.dropper = false
    case "layer.rasterize": doc.rasterize()
    case "layer.reference": doc.markReference()
    case "view.showVectorPaths":
      shown.toggle()
      persist()
    default: return false
    }
    return true
  }
  func set(_ key: String, _ value: Double, _ phase: MacShell.Phase) -> Bool {
    switch key {
    case "ink.erase": erase = Int(value)
    case "ink.scope": scope = Int(value)
    case "ink.paths": all = value == 1
    case "ink.color": color = Int(value)
    default: return false
    }
    persist()
    return true
  }
  func draw() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    let d = doc
    let v = d.view
    let visible = shown && d.floating == nil
    line.isHidden = !visible
    anchors.isHidden = !visible || v.zoom < 2
    guard visible else { return }
    let tint = [NSColor.cyan, .systemPink, .systemOrange, .systemGreen][color].cgColor
    let ids = d.layers.indices.filter { i in
      (all || i == d.selected) && d.layers[i].visible && d.layers[i].ink != nil
        && d.ancestors(i).allSatisfy { d.layers[$0].visible }
    }
    let versions = ids.map { d.layers[$0].version }
    if versions != stamp || d.active || cachedIndex != d.selected || lastZoom != v.zoom {
      let path = CGMutablePath()
      let points = CGMutablePath()
      func cg(_ p: P) -> CGPoint { CGPoint(x: p.x, y: p.y) }
      for i in ids {
        for curve in (i == d.selected ? d.visibleInk : d.layers[i].ink) ?? [] {
          path.move(to: cg(curve.nodes[0].p))
          for (a, b) in zip(curve.nodes, curve.nodes.dropFirst()) {
            if a.outgoing == nil && b.incoming == nil {
              path.addLine(to: cg(b.p))
            } else {
              path.addCurve(
                to: cg(b.p), control1: cg(a.outgoing ?? a.p + (b.p - a.p) / 3),
                control2: cg(b.incoming ?? b.p + (a.p - b.p) / 3))
            }
          }
          if v.zoom >= 2 {
            for n in curve.nodes {
              let r = 2.5 / v.zoom
              points.addRect(CGRect(x: n.p.x - r, y: n.p.y - r, width: 2 * r, height: 2 * r))
            }
          }
        }
      }
      line.path = path
      anchors.path = points
      stamp = d.active ? [] : versions
      cachedIndex = d.selected
      lastZoom = v.zoom
    }
    for layer in [line, anchors] {
      layer.anchorPoint = .zero
      layer.setAffineTransform(host.regionUI.matrix(v.screen))
      layer.strokeColor = tint
      layer.lineWidth = 1 / v.zoom
    }
  }
  func checks() {
    let d = PaintDocument(200, 140)
    host.model.add(d)
    host.shell.refresh()
    host.shell.depthAction("layer.newVector")
    host.shell.checkBrushHeader(vector: true, paths: false)
    host.shell.depthAction("layer.reference")
    host.shell.depthAction("view.showVectorPaths")
    host.shell.checkBrushHeader(vector: true, paths: true)
    host.model.choose("Round")
    for zoom in [0.5, 1, 1.25, 1.5, 2, 3] {
      d.view = ViewMap(zoom, 0.43, true, P(200, 20))
      surface.send(.down, Sample(d.view.screen(P(20, 20)), 0, 1))
      surface.send(.move, Sample(d.view.screen(P(120, 100)), 0.5, 1))
      surface.send(.up, Sample(d.view.screen(P(120, 100)), 0.6, 0))
      surface.drain()
      draw()
      precondition(line.path?.isEmpty == false && anchors.isHidden == (zoom < 2))
    }
    precondition(d.visibleInk?.count == 6 && d.layers[d.selected].reference)
    host.shell.depthAction("ink.erase", "0")
    host.model.erasing = true
    surface.send(.down, Sample(d.view.screen(P(20, 20)), 0, 1))
    surface.send(.up, Sample(d.view.screen(P(20, 20)), 0.1, 0))
    surface.drain()
    draw()
    precondition(d.visibleInk?.isEmpty == true && line.path?.isEmpty == true)
    host.shell.depthAction("edit.undo")
    host.shell.depthAction("layer.rasterize")
    precondition(!d.vectorTarget)
    host.shell.checkBrushHeader(vector: false, paths: true)
    host.model.erasing = false
    host.model.removeTestDocument()
    host.shell.refresh()
    print("Vectors passed native layer, reference, six views, overlay, swipe, undo and rasterize")
  }
}
extension InkUI {
  func stress() {
    var b = host.model.round
    b.size = 6
    b.smoothing = 0
    b.pressureMode = 0
    var rubber = host.model.eraser
    rubber.size = 12
    let d = PaintDocument()
    host.present(d)
    d.addVector()
    func point(_ p: P, _ t: Double) -> Sample { Sample(d.view.screen(p), t, 1) }
    d.begin(b, color: Pixel(0, 0, 0, 255), erase: false)
    for i in 0..<4000 {
      d.append(point(P(Double(i), 1500 + 500 * sin(Double(i) / 90)), Double(i) / 240))
    }
    var start = CACurrentMediaTime()
    d.commit()
    print(
      "4000 samples lift ms", (CACurrentMediaTime() - start) * 1000, "anchors",
      d.visibleInk![0].nodes.count)
    d.clear()
    var lines = [InkPath]()
    for i in 0..<2000 {
      let tmp = PaintDocument()
      tmp.addVector()
      tmp.begin(b, color: Pixel(0, 0, 0, 255), erase: false)
      let start = P(8 + Double(i % 40) * 100, 20 + Double(i / 40) * 60)
      tmp.append(Sample(start, 0, 1))
      tmp.append(Sample(start + P(76, 0), 0.2, 1))
      tmp.commit()
      lines.append(tmp.visibleInk![0])
    }
    d.replaceInk(lines)
    shown = true
    surface.tick()
    func stats(_ label: String, _ samples: [Double]) {
      let sorted = samples.dropFirst().sorted()
      print(label, "median ms", sorted[sorted.count / 2], "p95 ms", sorted[sorted.count * 95 / 100])
    }
    var times = [Double]()
    for _ in 0..<120 {
      start = CACurrentMediaTime()
      d.view.pan.x += 1
      surface.display.pending = true
      surface.tick()
      times.append((CACurrentMediaTime() - start) * 1000)
    }
    stats("2000 lines pan", times)
    func swipe(_ label: String, _ from: P, _ delta: P) {
      var times = [Double]()
      for i in 0..<120 {
        let t = CACurrentMediaTime()
        if i == 0 { d.begin(rubber, color: .zero, erase: true) }
        d.append(point(from + delta * Double(i), Double(i) / 120))
        surface.display.pending = true
        surface.tick()
        times.append((CACurrentMediaTime() - t) * 1000)
      }
      stats(label, times)
      let t = CACurrentMediaTime()
      d.commit()
      print(
        "first ms", times[0], "lift ms", (CACurrentMediaTime() - t) * 1000, "redraws",
        d.lastSwipeRedraws)
    }
    d.eraseMode = 0
    swipe("2000 lines erase", P(35, 0), P(0, 25))
    d.clear()
    b.size = 180
    d.begin(b, color: Pixel(0, 0, 0, 255), erase: false)
    d.append(point(P(100, 1000), 0))
    d.append(point(P(3800, 1000), 1))
    d.commit()
    d.eraseMode = 1
    swipe("180 px intersection erase", P(1900, 1000), P(1, 0))
    precondition(d.lastSwipeRedraws == 1)
    if editingMode { host.editUI.stress(lines) }
  }
}
