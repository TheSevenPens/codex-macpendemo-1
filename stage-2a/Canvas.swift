import Cocoa
import Core
import MacShell

final class Canvas: NSView {
  weak var host: Studio!
  let display = Display()
  var link: CADisplayLink?
  var scale = 1.0, oldSize = P.zero, pan = false, drag: P?, owner: Int?
  var picking = false
  var movingAxis = false
  let axes = CAShapeLayer()
  var previousTime: Double?
  var tools = [Int: Bool](), samples = [(Core.Phase, Sample)]()
  var center: P { P(bounds.midX, bounds.midY) }
  var doc: PaintDocument { host.model.current }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    clipsToBounds = true
    layer?.masksToBounds = true
    layer?.addSublayer(display.layer)
    if brushes {
      axes.strokeColor = NSColor.systemTeal.cgColor
      axes.fillColor = nil
      axes.lineDashPattern = [6, 4]
      axes.lineWidth = 1.5
      layer?.addSublayer(axes)
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  override func viewDidMoveToWindow() {
    link?.invalidate()
    guard let window else { return }
    link = displayLink(target: self, selector: #selector(tick))
    link?.add(to: .main, forMode: .common)
    NotificationCenter.default.addObserver(
      self, selector: #selector(cancel), name: NSWindow.didResignKeyNotification, object: window)
    resize()
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    resize()
  }
  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    resize()
  }
  func resize() {
    guard let window, bounds.width > 0, bounds.height > 0, host != nil else { return }
    let new = window.backingScaleFactor
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    display.layer.frame = bounds
    display.layer.contentsScale = new
    display.layer.drawableSize = convertToBacking(bounds).size
    CATransaction.commit()
    if oldSize == .zero {
      scale = new
      fit()
    } else {
      let p = doc.view.doc(oldSize / 2)
      doc.view.zoom *= scale / new
      scale = new
      doc.view.pan += center - doc.view.screen(p)
      doc.view.snap(scale)
    }
    oldSize = center * 2
    display.pending = true
  }
  func fit() {
    let dim = P(Double(doc.width), Double(doc.height))
    let z = min((bounds.width - 32) / dim.x, (bounds.height - 32) / dim.y)
    doc.view = ViewMap(z, 0, false, center - dim * z / 2)
    display.pending = true
  }
  weak var bench: Bench?
  var incoming = 0, cancels = 0
  func send(_ phase: Core.Phase, _ sample: Sample) {
    incoming += 1
    samples.append((phase, sample))
  }
  @objc func tick() {
    let begin = CACurrentMediaTime()
    drain()
    if painting && doc.tick(begin) { display.pending = true }
    if editingMode && display.pending { host.editUI.draw() }
    if vectorMode && display.pending { host.inkUI.draw() }
    if selections && display.pending { host.regionUI.draw() }
    if brushes && display.pending { drawGuides() }
    if bounds.width > 0 { display.render(doc, scale) }
    bench?.frame(begin, CACurrentMediaTime() - begin)
  }
  func drain() {
    guard !samples.isEmpty else { return }
    var finished = false
    spreadBursts(&samples, previousTime: &previousTime)
    for (phase, s) in samples {
      switch phase {
      case .down:
        if vectorMode && doc.vectorTarget && host.model.brush.wet && !s.isEraser
          && !host.model.eraseWithBrush
        {
          host.shell.message("Smudge and Blender require a pixel layer.")
        } else if depth, let block = doc.paintBlock {
          host.shell.layerWarning(block)
        } else if doc.layers[doc.selected].locked {
          host.shell.layerWarning("Unlock the selected layer before painting.")
        } else if !doc.layers[doc.selected].visible {
          host.shell.layerWarning("Show the selected layer before painting.")
        } else {
          host.used = true
          host.model.begin(s)
        }
      case .move: doc.append(s)
      case .up:
        doc.commit()
        if doc.zeroTwistSize {
          host.shell.message(
            "Twist gave zero width. Size DYN → Pressure."
          )
        }
        finished = true
      case .cancel:
        doc.cancel()
        finished = true
      case .hover: break
      }
    }
    samples.removeAll(keepingCapacity: true)
    display.pending = true
    if finished { host.shell.refresh() }
  }
  @objc func cancel() {
    if editingMode && host != nil { host.editUI.interrupt() }
    if selections && host != nil { host.regionUI.interrupt() }
    cancels += 1
    samples.removeAll()
    doc.cancel()
    owner = nil
    movingAxis = false
    picking = false
    drag = nil
    display.pending = true
  }
  override func cancelOperation(_ sender: Any?) { cancel() }
  func proximity(_ e: NSEvent) {
    let id = Int(e.deviceID)
    proximity(id, e.isEnteringProximity ? e.pointingDeviceType == .eraser : nil)
  }
  var eraserNearby: Bool { tools.values.contains(true) }
  func proximity(_ id: Int, _ eraser: Bool?) {
    let was = eraserNearby
    tools[id] = eraser
    if eraser == nil && owner == id { cancel() }
    guard was != eraserNearby else { return }
    if eraserNearby {
      picking = false
      movingAxis = false
      if selections && host.regionUI.down {
        if editingMode && host.editUI.down { host.editUI.interrupt() }
        host.regionUI.interrupt()
      }
    }
    host.shell.refresh()
  }
  override func tabletProximity(with e: NSEvent) { proximity(e) }
  func input(_ e: NSEvent) {
    if e.type != .tabletPoint && e.subtype == .tabletProximity {
      proximity(e)
      return
    }
    let q = convert(e.locationInWindow, from: nil)
    let p = P(q.x, q.y)
    let tablet = e.type == .tabletPoint || e.subtype == .tabletPoint
    let id = tablet ? Int(e.deviceID) : -1
    let lift = e.type == .leftMouseUp
    let pressure = tablet ? Double(e.pressure) : 0
    let contact =
      tablet
      ? (!lift && (pressure > 0 || e.buttonMask.rawValue & 1 != 0))
      : e.type == .leftMouseDown || e.type == .leftMouseDragged
    let eraser = tools[id] == true
    let s = Sample(
      p, e.timestamp, tablet ? pressure : nil, tablet ? P(e.tilt.x, -e.tilt.y) * 90 : nil,
      tablet ? (360 - Double(e.rotation)).truncatingRemainder(dividingBy: 360) : nil,
      eraser ? 32 : 1, eraser ? "eraser" : tablet ? "pen" : "mouse", id)
    route(
      s, contact: contact, flags: e.modifierFlags, mouseDown: e.type == .leftMouseDown,
      twice: e.type == .leftMouseDown && e.clickCount > 1)
  }
  func route(
    _ s: Sample, contact: Bool, flags: NSEvent.ModifierFlags = [], mouseDown: Bool = false,
    twice: Bool = false
  ) {
    let p = s.p
    let id = s.id
    let tablet = s.kind != "mouse"
    let eraser = s.isEraser
    if eraser && doc.floating != nil {
      if contact { host.shell.message("Apply or cancel the transform before erasing.") }
      return
    }
    if !eraser && selections && owner == nil && !pan && drag == nil && !host.regionUI.tool.isEmpty {
      if editingMode && host.editUI.active {
        host.editUI.input(p, contact, flags, twice)
        return
      }
      host.regionUI.input(p, contact, flags, twice)
      return
    }
    if !eraser && brushes && doc.guides.symmetry != 0 && owner == nil && !pan {
      let v = p - doc.view.screen(origin)
      if movingAxis || (contact && hypot(v.x, v.y) < 11) {
        movingAxis = contact
        if contact {
          doc.guides.center = doc.view.doc(p)
          drawGuides()
        }
        return
      }
    }
    if let start = drag {
      if contact {
        doc.view.pan += p - start
        doc.view.snap(scale)
        drag = p
        display.pending = true
        host.shell.refresh()
      } else {
        drag = nil
      }
      return
    }
    if !eraser && painting
      && (picking
        || (owner == nil && contact && (host.dropper || flags.contains(.option))))
    {
      picking = contact
      let point = doc.view.doc(p)
      if picking && point.x >= 0 && point.y >= 0 && point.x < Double(doc.width)
        && point.y < Double(doc.height)
      {
        if host.layerOnly {
          if let p = doc.sampleLayer(Int(point.x), Int(point.y)) { host.model.color = p }
        } else {
          host.model.color = doc.pixel(Int(point.x), Int(point.y))
        }
        host.shell.refresh()
      }
      return
    }
    if owner == nil {
      guard contact, bounds.contains(NSPoint(x: p.x, y: p.y)), tablet || mouseDown else { return }
      window?.makeFirstResponder(self)
      if pan {
        drag = p
        return
      }
    } else if owner != id {
      return
    }
    send(contact ? (owner == nil ? .down : .move) : .up, s)
    owner = contact ? id : nil
  }
  override func mouseDown(with e: NSEvent) { input(e) }
  override func mouseDragged(with e: NSEvent) { input(e) }
  override func mouseUp(with e: NSEvent) { input(e) }
  override func tabletPoint(with e: NSEvent) { input(e) }
  override func rightMouseDown(with e: NSEvent) { if e.subtype == .tabletPoint { input(e) } }
  override func rightMouseDragged(with e: NSEvent) { if e.subtype == .tabletPoint { input(e) } }
  override func rightMouseUp(with e: NSEvent) { if e.subtype == .tabletPoint { input(e) } }
  override func scrollWheel(with e: NSEvent) {
    guard owner == nil else { return }
    let q = convert(e.locationInWindow, from: nil)
    doc.view.adjust(
      about: P(q.x, q.y), scale: scale,
      zoom: doc.view.zoom * scale
        * exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.004 : 0.1)))
    display.pending = true
    host.shell.refresh()
  }
  override func resetCursorRects() { addCursorRect(bounds, cursor: pan ? .openHand : .crosshair) }
}
