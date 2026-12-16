import Artwork
import Cocoa
import Core
import MacShell

@MainActor final class RegionUI {
  unowned let host: Studio
  var doc: PaintDocument { host.doc }
  var surface: Canvas { host.surface }
  var tool = "", hidden = false, clip: [Pixel]?, clipWidth = 0
  var values: [String: Double] = [
    "sel.aa": 1, "sel.radius": 1, "sel.tolerance": 16, "sel.connected": 1, "sel.gap": 4,
    "tr.lock": 1,
  ]
  func n(_ key: String) -> Int { Int(values["sel." + key] ?? 0) }
  var points = [P](), down = false, mode = 0, start = P.zero
  var kind: Int { n("shape") }
  var handle = 0, offset = P.zero, scale = P.zero, angle = 0.0
  var loss = (0, 0)
  let ants = CAShapeLayer(), base = CAShapeLayer(), guide = CAShapeLayer(), ghost = CALayer()
  weak var cached: PaintDocument?
  var lastZoom = 0.0
  var version = -1
  init(_ host: Studio) {
    self.host = host
    for item in [ghost, base, ants, guide] { host.surface.layer?.addSublayer(item) }
    for item in [base, ants, guide] {
      item.fillColor = nil
      item.strokeColor = NSColor.white.cgColor
    }
    base.strokeColor = NSColor.black.cgColor
    ants.lineDashPattern = [5, 5]
    guide.strokeColor = NSColor.systemBlue.cgColor
    guide.lineWidth = 2
    ghost.anchorPoint = .zero
    ghost.isHidden = true
  }
  func snapshot(_ s: inout Snapshot) {
    s.regionTool = tool
    if !tool.isEmpty {
      s.checked = s.checked.filter { !$0.hasPrefix("tool.") }
      s.checked.insert(tool)
    }
    if hidden { s.checked.insert("select.hide") }
    if doc.selection == nil {
      for id in [
        "edit.cut", "select.none", "select.hide", "select.grow", "select.shrink", "select.feather",
        "select.invert",
      ] { s.disabled[id] = "Make a selection first" }
    }
    if doc.previousSelection == nil { s.disabled["select.reselect"] = "No previous selection" }
    if clip == nil
      || (!tabMode && (clipWidth != doc.width || clip?.count != doc.width * doc.height))
    {
      s.disabled["edit.paste"] = "Copy pixels from a canvas of this size first"
    }
    s.values.merge(values) { _, new in new }
    if let f = doc.floating {
      s.values["tr.x"] = f.offset.x
      s.values["tr.y"] = f.offset.y
      s.values["tr.w"] = f.scale.x * 100
      s.values["tr.h"] = f.scale.y * 100
      s.values["tr.angle"] = f.angle
      s.values["tr.filter"] = Double(f.filter)
      s.regionNote = ["", "Nearest", "Bilinear", "Bicubic"][f.method]
      if loss.0 > 0 {
        s.regionNote +=
          " · Apply will clip " + String(loss.0) + " of " + String(loss.1) + " pixels."
      } else {
        s.regionNote += " · Drag corners to scale or the circle to rotate."
      }
    } else if tool == "tool.fill" {
      s.regionNote = "Tap to fill with the foreground color. Zero turns gap closing off."
    } else {
      s.regionNote =
        kind == 3
        ? "Tap corners. Tap the first again or double-click to close."
        : "Adjust by sets the amount for Grow, Shrink and Feather in Select."
    }
  }
  func reset() {
    down = false
    points = []
    tool = ""
    ghost.contents = nil
    ghost.isHidden = true
    surface.display.pending = true
  }
  func refresh() {
    surface.display.pending = true
    host.shell.refresh()
  }
  func run(_ id: String) -> Bool {
    if id.hasPrefix("view.") { return false }
    if let f = doc.floating {
      switch id {
      case "transform.apply":
        doc.renderTransform(apply: true)
        reset()
      case "transform.cancel":
        doc.cancelTransform()
        reset()
      case "transform.flipX", "transform.flipY":
        if id == "transform.flipX" { f.flipX.toggle() } else { f.flipY.toggle() }
        exact()
      default: host.shell.message("Apply or cancel the transform first")
      }
      return true
    }
    switch id {
    case "tool.select", "tool.fill":
      reset()
      tool = id
      host.dropper = false
    case "tool.move", "edit.transform":
      guard doc.startTransform() else {
        host.shell.message(
          doc.vectorTarget
            ? "Select whole strokes or rasterize first."
            : "Select an unlocked paint layer with pixels")
        return true
      }
      reset()
      tool = "tool.move"
      loss = (0, 0)
      host.dropper = false
    case "select.hide": hidden.toggle()
    case "edit.copy", "edit.cut":
      guard !doc.onMask, let copy = doc.copyPixels(),
        id == "edit.copy" || (doc.selection != nil && doc.paintBlock == nil)
      else {
        host.shell.message("Choose a paint layer first")
        return true
      }
      clip = copy
      clipWidth = doc.width
      if id == "edit.cut" { doc.clear() }
    case "edit.paste":
      if tabMode, let clip {
        if doc.pasteFloating(clip, width: clipWidth) {
          reset()
          tool = "tool.move"
          loss = doc.floating!.losses()
        } else {
          host.shell.message("The copied area is empty.")
        }
      } else if let clip, clipWidth == doc.width, clip.count == doc.width * doc.height {
        doc.importLayer(clip, named: "Pasted")
      }
    default:
      if id.hasPrefix("select.") {
        points = []
        down = false
        doc.selectionCommand(id, n("radius"))
      } else {
        if id.hasPrefix("tool.") { reset() }
        return false
      }
    }
    return true
  }
  func set(_ key: String, _ value: Double, _ phase: MacShell.Phase) -> Bool {
    if let f = doc.floating {
      switch key {
      case "tr.x": f.offset.x = value
      case "tr.y": f.offset.y = value
      case "tr.w", "tr.h":
        if key == "tr.w" || values["tr.lock"] == 1 { f.scale.x = value / 100 }
        if key == "tr.h" || values["tr.lock"] == 1 { f.scale.y = value / 100 }
      case "tr.angle": f.angle = value
      case "tr.filter": f.filter = Int(value)
      case "tr.lock":
        values[key] = value
        return true
      default: return !key.hasPrefix("view.")
      }
      if phase == .end { exact() } else { surface.display.pending = true }
      return true
    }
    if key == "brush.current" { reset() }
    guard key.hasPrefix("sel.") else { return false }
    if key == "sel.shape" {
      points = []
      surface.display.pending = true
    }
    values[key] = value
    return true
  }
  func exact() {
    loss = doc.floating?.losses() ?? (0, 0)
    doc.renderTransform(apply: false)
    ghost.isHidden = true
    if loss.0 > 0 {
      host.shell.message("Applying will clip " + String(loss.0) + " pixels outside the canvas")
    }
    surface.display.pending = true
  }
  func interrupt() {
    guard down else { return }
    down = false
    points = []
    if let f = doc.floating {
      f.scale = scale
      f.offset = offset
      f.angle = angle
      exact()
    }
  }
  func choose(_ mask: [UInt8]) {
    doc.chooseRegion(mask, mode: mode, feather: n("feather"))
    points = []
    hidden = false
  }
  func distance(_ v: P) -> Double { hypot(v.x, v.y) }
  func input(_ screen: P, _ contact: Bool, _ flags: NSEvent.ModifierFlags, _ twice: Bool) {
    let p = doc.view.doc(screen)
    let first = contact && !down
    guard first || down else { return }
    down = contact
    if first {
      start = p
      mode =
        flags.contains(.shift)
        ? (flags.contains(.option) ? 3 : 1) : flags.contains(.option) ? 2 : n("mode")
    }
    if let f = doc.floating {
      transform(f, p, first, flags.contains(.shift))
      return
    }
    if tool == "tool.fill" && doc.vectorTarget {
      host.shell.message("Fill on a pixel layer.")
      return
    }
    if tool == "tool.fill" || kind == 4 {
      guard first else { return }
      let fill = tool == "tool.fill"
      if fill, let block = doc.paintBlock {
        host.shell.layerWarning(block)
        return
      }
      if editingMode && (n("all") == 2 || fill && host.editUI.option("barrier") == 1) {
        if let region = doc.pathRegion(
          p, reference: n("all"), paths: fill && host.editUI.option("barrier") == 1,
          include: host.editUI.option("include") == 1, tolerance: n("tolerance"),
          gap: fill ? n("gap") : 0, expand: fill ? n("expand") : 0, aa: n("aa") == 1,
          connected: fill || n("connected") == 1)
        {
          if fill { doc.fill(region, color: host.model.color) } else { choose(region) }
          refresh()
        }
        return
      }
      if let region = doc.region(
        p, all: n("all") == 1, tolerance: n("tolerance"), connected: fill || n("connected") == 1,
        gap: fill ? n("gap") : 0, expand: fill ? n("expand") : 0, aa: n("aa") == 1)
      {
        if fill { doc.fill(region, color: host.model.color) } else { choose(region) }
        refresh()
      }
      return
    }
    if kind == 3 {
      guard first else { return }
      if points.count >= 3 && (twice || distance(doc.view.screen(points[0]) - screen) < 12) {
        choose(Regions.shape(points, kind, doc.width, doc.height, n("aa") == 1))
        refresh()
      } else {
        points.append(p)
      }
    } else {
      if first { points = [start] }
      if kind == 2 {
        points.append(p)
      } else {
        var delta = p - start
        if flags.contains(.control) {
          let extent = max(abs(delta.x), abs(delta.y))
          delta = P(delta.x < 0 ? -extent : extent, delta.y < 0 ? -extent : extent)
        }
        points = [flags.contains(.command) ? start - delta : start, start + delta]
      }
      if !contact {
        choose(Regions.shape(points, kind, doc.width, doc.height, n("aa") == 1))
        refresh()
      }
    }
    surface.display.pending = true
  }
  func knob(_ f: Floating) -> P {
    let top = f.map(P(f.center.x, f.low.y))
    let v = top - f.map(f.center)
    return top + v * (32 / max(0.001, distance(v) * doc.view.zoom))
  }
  func transform(_ f: Floating, _ p: P, _ first: Bool, _ constrained: Bool) {
    if first {
      offset = f.offset
      scale = f.scale
      angle = f.angle
      handle =
        distance(p - knob(f)) * doc.view.zoom < 13
        ? 2 : f.corners.contains { distance(p - $0) * doc.view.zoom < 13 } ? 1 : 0
      if ghost.contents == nil {
        ghost.contents = Artwork.image(f.lifted, f.sourceWidth, f.sourceHeight)
      }
      doc.previewUnderlay()
      surface.display.pending = true
      ghost.isHidden = false
    }
    let center = f.pivot + offset
    let a = start - center
    let b = p - center
    switch handle {
    case 1:
      let theta = -angle * Double.pi / 180
      func axis(_ v: P) -> P {
        P(v.x * cos(theta) - v.y * sin(theta), v.x * sin(theta) + v.y * cos(theta))
      }
      let u = axis(a)
      let v = axis(b)
      func limit(_ v: Double) -> Double { min(16, max(0.01, v)) }
      if constrained || values["tr.lock"] == 1 {
        let factor = distance(b) / max(0.001, distance(a))
        f.scale = P(limit(scale.x * factor), limit(scale.y * factor))
      } else {
        f.scale = P(
          limit(scale.x * (abs(u.x) < 0.001 ? 1 : v.x / u.x)),
          limit(scale.y * (abs(u.y) < 0.001 ? 1 : v.y / u.y)))
      }
    case 2:
      f.angle = (angle + (atan2(b.y, b.x) - atan2(a.y, a.x)) * 180 / Double.pi).truncatingRemainder(
        dividingBy: 360)
    default: f.offset = offset + (p - start).rounded(.toNearestOrAwayFromZero)
    }
    if !down {
      exact()
      refresh()
    } else {
      draw()
    }
  }
}

extension RegionUI {
  func boundary(_ mask: CoverageMask) -> CGPath {
    let w = doc.width
    let h = doc.height
    let data = mask.dense(w, h)
    let path = CGMutablePath()
    // Join consecutive boundary pixels so long straight edges dash continuously.
    func scan(_ columns: Int, _ rows: Int, _ vertical: Bool) {
      func point(_ x: Int, _ y: Int) -> CGPoint {
        vertical ? CGPoint(x: y, y: x) : CGPoint(x: x, y: y)
      }
      for y in 0...rows {
        var begin = -1
        for x in 0...columns {
          let index = vertical ? x * w + y : y * w + x
          let delta = vertical ? 1 : w
          let edge =
            x < columns && ((y > 0 && data[index - delta] > 127) != (y < rows && data[index] > 127))
          if edge && begin < 0 { begin = x }
          if !edge && begin >= 0 {
            path.move(to: point(begin, y))
            path.addLine(to: point(x, y))
            begin = -1
          }
        }
      }
    }
    scan(w, h, false)
    scan(h, w, true)
    return path
  }
  func matrix(_ map: (P) -> P) -> CGAffineTransform {
    let p = map(.zero)
    let u = map(P(1, 0)) - p
    let v = map(P(0, 1)) - p
    return CGAffineTransform(a: u.x, b: u.y, c: v.x, d: v.y, tx: p.x, ty: p.y)
  }
  func draw() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    let view = doc.view
    let visible = doc.selection != nil && !hidden && doc.floating == nil
    if visible && (cached !== doc || version != doc.selectionVersion) {
      cached = doc
      version = doc.selectionVersion
      base.path = boundary(doc.selection!)
      ants.path = base.path
    }
    let show = visible && base.path?.isEmpty == false
    if !show {
      if !ants.isHidden {
        ants.removeAllAnimations()
        ants.isHidden = true
        base.isHidden = true
      }
    } else {
      for item in [base, ants] {
        item.isHidden = false
        item.anchorPoint = .zero
        item.setAffineTransform(matrix(view.screen))
        item.lineWidth = 1.5 / view.zoom
      }
      ants.lineDashPattern = [NSNumber(value: 5 / view.zoom), NSNumber(value: 5 / view.zoom)]
      if ants.animation(forKey: "march") == nil || lastZoom != view.zoom {
        let motion = CABasicAnimation(keyPath: "lineDashPhase")
        motion.fromValue = 0
        motion.toValue = 10 / view.zoom
        motion.duration = 0.65
        motion.repeatCount = .infinity
        ants.add(motion, forKey: "march")
        lastZoom = view.zoom
      }
    }
    guide.frame = surface.bounds
    func pt(_ p: P) -> CGPoint {
      let q = view.screen(p)
      return CGPoint(x: q.x, y: q.y)
    }
    let path = CGMutablePath()
    if let f = doc.floating {
      if !ghost.isHidden {
        ghost.bounds = CGRect(x: 0, y: 0, width: f.sourceWidth, height: f.sourceHeight)
        ghost.setAffineTransform(matrix { view.screen(f.map($0)) })
      }
      let corners = f.corners.map(pt)
      path.addLines(between: corners)
      path.closeSubpath()
      for p in corners { path.addRect(CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)) }
      let k = pt(knob(f))
      path.move(to: pt(f.map(P(f.center.x, f.low.y))))
      path.addLine(to: k)
      path.addEllipse(in: CGRect(x: k.x - 7, y: k.y - 7, width: 14, height: 14))
    } else if points.count >= 2 && kind < 2 {
      let a = points[0]
      let b = points[1]
      let rect = CGRect(
        x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
      if kind == 0 {
        path.addRect(rect, transform: matrix(view.screen))
      } else {
        path.addEllipse(in: rect, transform: matrix(view.screen))
      }
    } else if !points.isEmpty {
      path.addLines(between: points.map(pt))
      let p = pt(points[0])
      path.addEllipse(in: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10))
    }
    guide.path = path.isEmpty ? nil : path
  }
}

extension Studio {
  func selectionChecks() {
    let d = PaintDocument(120, 96)
    model.add(d)
    let ui = regionUI
    shell.refresh()
    shell.depthAction("tool.select")
    shell.depthAction("sel.shape", "2")
    shell.depthAction("sel.aa", "0")
    let rect = [P(20, 20), P(80, 20), P(80, 80), P(20, 80)]
    for zoom in [0.5, 1, 1.25, 1.5, 2, 3] {
      d.view = ViewMap(zoom, 0.47, true, P(280, 100))
      for p in rect { ui.input(d.view.screen(p), true, [], false) }
      ui.input(d.view.screen(rect[0]), false, [], false)
      ui.draw()
      precondition(d.selection?.dense(120, 96) == Regions.shape(rect, 2, 120, 96, false))
      precondition(ui.ants.animation(forKey: "march") != nil)
    }
    shell.depthAction("select.hide")
    ui.draw()
    precondition(ui.ants.animation(forKey: "march") == nil)
    shell.depthAction("select.hide")
    shell.depthAction("tool.fill")
    ui.input(d.view.screen(P(50, 50)), true, [], false)
    ui.input(d.view.screen(P(50, 50)), false, [], false)
    let baseline = d.layers
    shell.depthAction("edit.copy")
    shell.depthAction("edit.paste")
    precondition(d.layers.count == 4)
    if tabMode {
      shell.depthAction("transform.cancel")
      shell.depthAction("select.reselect")
    }
    shell.depthAction("edit.undo")
    shell.depthAction("edit.transform")
    ui.draw()
    precondition(ui.ants.animation(forKey: "march") == nil)
    for x in [50.0, 120.0] { ui.input(d.view.screen(P(x, 50)), true, [], false) }
    ui.input(d.view.screen(P(120, 50)), false, [], false)
    precondition(ui.loss.0 == 1800 && ui.loss.1 == 3600 && d.layers == baseline)
    shell.depthAction("transform.cancel")
    precondition(d.layers == baseline && d.floating == nil)
    shell.depthAction("tool.move")
    shell.depthAction("tr.angle", "30")
    shell.depthAction("tr.w", "80")
    shell.depthAction("transform.apply")
    precondition(d.layers != baseline)
    shell.depthAction("edit.undo")
    precondition(d.layers == baseline)
    shell.depthAction("tool.brush")
    model.removeTestDocument()
    shell.refresh()
    print(
      "Selections passed lasso at six view zooms, ant lifecycle, fill, clipboard, clip warning, drag, cancel, apply and undo"
    )
  }
  func regionStress() {
    let d = PaintDocument()
    model.add(d)
    surface.fit()
    let ui = regionUI
    var start = CACurrentMediaTime()
    func mark(_ name: String) {
      let now = CACurrentMediaTime()
      print(name, String(format: "%.2f ms", (now - start) * 1000))
      start = now
    }
    let area = d.region(P(100, 100), all: false, tolerance: 0)!
    d.chooseRegion(area)
    mark("Wand 4000 x 3000")
    d.fill(
      d.region(P(1, 1), all: false, tolerance: 16, gap: 4, aa: true)!, color: Pixel(70, 30, 60, 255)
    )
    mark("Bucket 4000 x 3000")
    let sparse = PaintDocument()
    sparse.loadPixels([Pixel(0, 0, 0, 255)], width: 1, height: 1)
    let almostEmpty = sparse.region(P(500, 500), all: false, tolerance: 16, gap: 4, aa: true)!
    sparse.fill(almostEmpty, color: Pixel(128, 25, 80, 255))
    mark("Bucket with one barrier pixel, gap 4 and AA")
    precondition(almostEmpty[1_000_000] == 255)
    ui.draw()
    mark("Build outline")
    precondition(d.startTransform())
    mark("Lift")
    ui.tool = "tool.move"
    let center = d.view.screen(P(2000, 1500))
    ui.input(center, true, [], false)
    mark("Prepare drag")
    var times = [Double]()
    for i in 0..<120 {
      let t = CACurrentMediaTime()
      ui.input(center + P(Double(i), 0), true, [], false)
      CATransaction.flush()
      times.append((CACurrentMediaTime() - t) * 1000)
    }
    print("Fit drag submission p95", String(format: "%.3f ms", times.sorted()[113]))
    start = CACurrentMediaTime()
    ui.input(center + P(1, 0), false, [], false)
    mark("Exact move release")
    d.floating!.angle = 30
    d.renderTransform(apply: true)
    mark("Bilinear rotation apply")
    precondition(d.canUndo)
    d.undo()
    mark("Undo")
  }
}
