import Cocoa
import Core
import MacShell

extension Studio {
  func loadMotion() {
    for tip in PaintBrush.Tip.allCases {
      model.choose(tip.rawValue)
      var fx = model.brush.motion ?? Motion()
      if !model.brush.wet { fx.drivers[0] = Driver(1) }
      if tip == .pencil { fx.texture = model.brush.grain }
      model.brush.motion = fx
    }
    model.choose("Round")
  }
  func motionSnapshot(_ s: inout Snapshot) {
    guard let m = model.brush.motion else { return }
    s.drivers = m.drivers
    let driver = m.drivers[output]
    let g = doc.guides
    let fields: [String: Double] = [
      "output": Double(output), "source": Double(driver.source),
      "low": driver.low * 100, "high": driver.high * 100, "bend": driver.bend * 100,
      "strength": m.strength * 100, "carry": m.length * 100, "pigment": m.pigment * 100,
      "allLayers": m.visible ? 1 : 0, "shape": Double(m.shape), "follow": Double(m.angleMode),
      "baseAngle": m.angle, "spacing": model.brush.spacingFraction * 100, "scatter": m.scatter,
      "texture": 100 * m.texture, "textureScale": m.textureScale, "string": g.string,
      "catchUp": g.catchUp ? 1 : 0,
      "symmetry": Double(g.symmetry), "spokes": Double(g.copies),
    ]
    s.values.merge(fields) { _, n in n }
  }
  func motionSetting(_ path: String, _ n: Double) -> Bool {
    guard var fx = model.brush.motion else { return false }
    var driver = fx.drivers[output]
    switch path {
    case "output":
      output = Int(n)
      return true
    case "source": driver.source = Int(n)
    case "low": driver.low = min(n / 100, driver.high - 0.01)
    case "high": driver.high = max(n / 100, driver.low + 0.01)
    case "bend": driver.bend = n / 100
    case "strength": fx.strength = n / 100
    case "carry": fx.length = n / 100
    case "pigment": fx.pigment = n / 100
    case "allLayers": fx.visible = n > 0
    case "shape": fx.shape = Int(n)
    case "follow": fx.angleMode = Int(n)
    case "baseAngle": fx.angle = n
    case "spacing":
      fx.spacing = n / 100
      fx.explicitSpacing = true
    case "scatter": fx.scatter = n
    case "texture": fx.texture = n / 100
    case "textureScale": fx.textureScale = n
    case "string": doc.guides.string = n
    case "catchUp": doc.guides.catchUp = n > 0
    case "symmetry": doc.guides.symmetry = Int(n)
    case "spokes": doc.guides.copies = Int(n)
    default: return false
    }
    fx.drivers[output] = driver
    model.brush.motion = fx
    surface.drawGuides()
    return true
  }
}

extension Canvas {
  var origin: P { doc.guides.center ?? P(Double(doc.width) / 2, Double(doc.height) / 2) }
  func drawGuides() {
    guard brushes, host != nil else { return }
    let g = doc.guides
    if g.symmetry == 0 {
      axes.path = nil
      return
    }
    let path = CGMutablePath()
    func pt(_ p: P) -> CGPoint {
      let q = doc.view.screen(p)
      return CGPoint(x: q.x, y: q.y)
    }
    let center = pt(origin)
    for i in 0..<(g.symmetry == 4 ? g.copies : g.symmetry == 3 ? 2 : 1) {
      let angle =
        g.symmetry == 4
        ? Double(i) * 2 * Double.pi / Double(g.copies)
        : g.symmetry == 2 || i == 1 ? 0 : Double.pi / 2
      let v = P(cos(angle), sin(angle)) * 3000 / doc.view.zoom
      path.move(to: g.symmetry == 4 ? center : pt(origin - v))
      path.addLine(to: pt(origin + v))
    }
    path.addEllipse(in: CGRect(x: center.x - 8, y: center.y - 8, width: 16, height: 16))
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    axes.frame = bounds
    axes.path = path
    CATransaction.commit()
  }
}

extension Studio {
  func brushChecks() {
    let d = PaintDocument(128, 96)
    model.add(d)
    d.loadPixels(
      (0..<128 * 96).map { $0 % 128 < 64 ? Pixel(220, 24, 70, 255) : Pixel(25, 72, 170, 255) },
      width: 128, height: 96)
    d.view = ViewMap()
    shell.refresh()
    for name in ["Smudge", "Blender", "Airbrush"] {
      shell.depthAction("brush.current", name)
      shell.depthAction("size", "24")
      let rev = d.revision
      shell.depthAction("brush.settings")
      _ = preview()
      shell.depthAction("brush.settings")
      precondition(d.revision == rev)
      surface.send(.down, Sample(P(22, 48), 0, 1))
      for i in 1...85 { surface.send(.move, Sample(P(22 + Double(i), 48), Double(i) / 90, 1)) }
      surface.drain()
      _ = pixels(128, 96, 1)
      surface.send(.up, Sample(P(107, 48), 1, 0))
      surface.drain()
      precondition(d.revision == rev + 1)
      let after = pixels(128, 96, 1)
      d.invalidateAll()
      precondition(after == pixels(128, 96, 1))
    }
    shell.depthAction("brush.current", "Round")
    shell.depthAction("output", "3")
    shell.depthAction("source", "4")
    shell.depthAction("shape", "1")
    shell.depthAction("symmetry", "4")
    shell.depthAction("spokes", "12")
    precondition(
      model.brush.motion?.drivers[3].source == 4 && doc.guides.copies == 12
        && surface.axes.path != nil)
    model.removeTestDocument()
    shell.refresh()
    print(
      "Brushes passed preview isolation, wet strokes, fresh render, dynamics and radial overlay")
  }
}
