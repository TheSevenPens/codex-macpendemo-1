import Cocoa
import Core

let purple = NSColor(srgbRed: 0.39, green: 0.24, blue: 0.87, alpha: 1)
let dark = NSColor(srgbRed: 0.093, green: 0.075, blue: 0.17, alpha: 1)
let accent = NSColor(srgbRed: 0.39, green: 0.93, blue: 0.81, alpha: 1)
let muted = NSColor(srgbRed: 0.74, green: 0.72, blue: 0.84, alpha: 1)
func text(
  _ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: NSColor,
  _ weight: NSFont.Weight = .regular, right: Bool = false, mono: Bool = false
) {
  let font =
    mono
    ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    : NSFont.systemFont(ofSize: size, weight: weight)
  let a = NSAttributedString(string: value, attributes: [.foregroundColor: color, .font: font])
  a.draw(at: NSPoint(x: right ? x - a.size().width : x, y: y))
}
func fill(_ r: NSRect, _ color: NSColor, _ radius: CGFloat = 0) {
  color.setFill()
  NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
}
class Flipped: NSView { override var isFlipped: Bool { true } }
final class Panel: Flipped {
  let model: Tester
  init(_ t: Tester) {
    model = t
    super.init(frame: .zero)
  }
  required init?(coder: NSCoder) { fatalError() }
  func items() -> [(String, String)] {
    let s = model.last
    func pair(_ v: P?, _ degrees: Bool = false) -> String {
      guard let v else { return "—" }
      return String(format: degrees ? "%.1f°   %.1f°" : "%.2f   %.2f", v.x, v.y)
    }
    let b = s?.buttons ?? 0
    var bits = [String]()
    if b & 1 != 0 { bits.append(s?.kind == "mouse" ? "left" : "tip") }
    if b & 2 != 0 { bits.append(s?.kind == "mouse" ? "right" : "barrel") }
    if b & 4 != 0 { bits.append(s?.kind == "mouse" ? "middle" : "barrel 2") }
    if b & 32 != 0 { bits.append("eraser") }
    if bits.count > 2 { bits = [s?.isEraser == true ? "eraser + barrels" : "tip + barrels"] }
    let twist =
      s?.twist.map { String(format: "%.1f°", $0) + (model.hasTwist ? " · seen" : " · zero only") }
      ?? "—"
    return [
      ("Pointer", s.map { $0.isEraser ? "Pen" : $0.kind.capitalized } ?? "—"),
      ("X / Y", pair(s?.p)),
      ("Pressure", s?.pressure.map { String(format: "%.4f", $0) } ?? "—"),
      ("Tilt X / Y", pair(s?.tilt, true)),
      ("Azimuth / altitude", pair(s?.orientation, true)),
      ("Twist", twist),
      ("Buttons", s == nil ? "—" : "\(b)  " + bits.joined(separator: " + ")),
      ("Eraser", s.map { $0.isEraser ? "Yes" : "No" } ?? "—"),
      ("Samples / s", s == nil ? "—" : String(model.rate(CACurrentMediaTime()))),
    ]
  }
  override func draw(_ dirtyRect: NSRect) {
    fill(bounds, dark)
    let w = bounds.width
    let h = bounds.height
    let row = min(45, (h - 250) / 9)
    text("LIVE INPUT", 22, 20, 12, accent, .bold)
    text("AppKit", w - 22, 20, 12, muted, .medium, right: true)
    for (i, item) in items().enumerated() {
      let y = 50 + CGFloat(i) * row
      fill(NSRect(x: 22, y: y, width: w - 44, height: 1), NSColor.white.withAlphaComponent(0.09))
      text(item.0, 22, y + (row - 18) / 2, 14, muted)
      text(
        item.1, w - 22, y + (row - 19) / 2, 15, i == 2 ? accent : .white, .semibold, right: true,
        mono: true)
    }
    let top = 50 + 9 * row + 18
    text("RECENT PRESSURE", 22, top, 12, accent, .bold)
    text("240 samples", w - 22, top, 12, muted, .medium, right: true)
    let r = NSRect(x: 22, y: top + 30, width: w - 44, height: h - top - 94)
    fill(r, .black.withAlphaComponent(0.23), 9)
    for i in 0...2 {
      let y = r.maxY - 10 - (r.height - 20) * CGFloat(i) / 2
      text(["0", "½", "1"][i], r.minX + 9, y - 7, 11, muted)
      fill(
        NSRect(x: r.minX + 26, y: y, width: r.width - 36, height: 1),
        NSColor.white.withAlphaComponent(0.14))
    }
    let path = NSBezierPath()
    path.lineWidth = 2
    path.lineJoinStyle = .round
    var begins = true
    for (i, p) in model.pressures.enumerated() {
      guard let p else {
        begins = true
        continue
      }
      let x = r.maxX - 10 - CGFloat(model.pressures.count - 1 - i) * (r.width - 36) / 239
      let pt = NSPoint(x: x, y: r.maxY - 10 - CGFloat(p) * (r.height - 20))
      if begins {
        path.move(to: pt)
        begins = false
      } else {
        path.line(to: pt)
      }
    }
    accent.setStroke()
    path.stroke()
    text("Position in points  ·  Rate received by this app", 22, h - 49, 12, muted)
    text("No save or undo  ·  Eraser draws red", 22, h - 30, 12, muted)
  }
}
// Convert tablet axes once, before readouts, preview and ink share the y-down sample.
enum TabletAxes {
  static func tilt(_ raw: NSPoint) -> P { P(raw.x, raw.y == 0 ? 0 : -raw.y) * 90 }
  static func twist(_ raw: Double) -> Double {
    let turn = (-raw).truncatingRemainder(dividingBy: 360)
    if turn == 0 { return 0 }
    return turn < 0 ? turn + 360 : turn
  }
}

final class Canvas: Flipped {
  let model: Tester, ink = Ink()
  let outline = CAShapeLayer()
  let hint = NSTextField(labelWithString: "Draw here to test your pen")
  var tracking: NSTrackingArea?
  var tools = [Int: Bool]()
  var dirty = true, work = 0.0, scheduled = false
  var arrivals = [Double](), delays = [Double]()
  func submit() {
    guard !ink.pending.isEmpty else { return }
    let t = CACurrentMediaTime()
    ink.render()
    let end = CACurrentMediaTime()
    work += end - t
    if testing {
      delays += arrivals.map { (end - $0) * 1000 }
      arrivals.removeAll(keepingCapacity: true)
    }
  }
  init(_ t: Tester) {
    model = t
    super.init(frame: .zero)
    wantsLayer = true
    layer = ink.layer
    ink.layer.masksToBounds = true
    outline.fillColor = nil
    outline.strokeColor = purple.cgColor
    outline.lineWidth = 2
    outline.shadowColor = NSColor.white.cgColor
    outline.shadowOpacity = 1
    outline.shadowRadius = 1
    outline.shadowOffset = .zero
    ink.layer.addSublayer(outline)
    hint.font = .systemFont(ofSize: 22, weight: .medium)
    hint.textColor = NSColor(white: 0.52, alpha: 1)
    hint.sizeToFit()
    addSubview(hint)
    allowedTouchTypes = [.direct, .indirect]
    t.emit = { [weak self] op in
      guard let self else { return }
      self.ink.enqueue(op)
      if case .dab = op, !self.hint.isHidden { self.hint.isHidden = true }
      if case .clear = op { self.hint.isHidden = false }
    }
  }
  required init?(coder: NSCoder) { fatalError() }
  override var acceptsFirstResponder: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
  override func layout() {
    super.layout()
    hint.setFrameOrigin(.init(x: bounds.midX - hint.frame.width / 2, y: bounds.midY - 15))
    resizeSurface()
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    resizeSurface()
  }
  func resizeSurface() {
    guard let window, bounds.width > 0 else { return }
    ink.resize(bounds.size, window.backingScaleFactor)
    dirty = true
  }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(
      rect: .zero,
      options: [
        .activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved,
        .enabledDuringMouseDrag,
      ], owner: self)
    addTrackingArea(area)
    tracking = area
  }
  override func mouseExited(with event: NSEvent) {
    model.leave()
    dirty = true
  }
  override func touchesBegan(with event: NSEvent) {
    send(Sample(.zero, event.timestamp, nil, nil, nil, 0, "touch", -2))
  }
  override func cancelOperation(_ sender: Any?) {
    model.cancel()
    dirty = true
  }
  override func menu(for event: NSEvent) -> NSMenu? { nil }
  func send(_ s: Sample) {
    let now = CACurrentMediaTime()
    model.receive(s, at: now)
    dirty = true
    if !ink.pending.isEmpty {
      if testing { arrivals.append(now) }
      if !scheduled {
        scheduled = true
        DispatchQueue.main.async { [weak self] in
          self?.scheduled = false
          self?.submit()
        }
      }
    }
    work += CACurrentMediaTime() - now
  }
  func proximity(_ e: NSEvent) {
    let id = Int(e.deviceID)
    if e.isEnteringProximity {
      tools[id] = e.pointingDeviceType == .eraser
    } else {
      tools[id] = nil
      if model.owner == id || model.owner == nil {
        model.cancel()
        dirty = true
      }
    }
  }
  func live(_ e: NSEvent) {
    if e.type != .tabletPoint && e.subtype == .tabletProximity {
      proximity(e)
      return
    }
    let p = convert(e.locationInWindow, from: nil)
    let tablet = e.type == .tabletPoint || e.subtype == .tabletPoint
    let id = tablet ? Int(e.deviceID) : -1
    let eraser = tools[id] == true
    var buttons = tablet ? Int(e.buttonMask.rawValue) : Int(NSEvent.pressedMouseButtons)
    if !tablet && (e.type == .leftMouseDown || e.type == .leftMouseDragged) { buttons |= 1 }
    if e.type == .leftMouseUp || e.type == .mouseMoved { buttons &= ~1 }
    if eraser
      && (buttons & 1 != 0 || (e.type != .mouseMoved && e.type != .leftMouseUp && e.pressure > 0))
    {
      buttons = (buttons & ~1) | 32
    }
    let pressure: Double? =
      tablet ? (e.type == .mouseMoved || e.type == .leftMouseUp ? 0 : Double(e.pressure)) : nil
    let tilt = tablet ? TabletAxes.tilt(e.tilt) : nil
    let twist = tablet ? TabletAxes.twist(Double(e.rotation)) : nil
    send(
      Sample(
        P(p.x, p.y), e.timestamp, pressure, tilt, twist, buttons,
        eraser ? "eraser" : tablet ? "pen" : "mouse", id))
    if !bounds.contains(p) { model.leave() }
  }
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self)
    live(e)
  }
  override func mouseDragged(with e: NSEvent) { live(e) }
  override func mouseUp(with e: NSEvent) { live(e) }
  override func rightMouseDown(with e: NSEvent) { live(e) }
  override func rightMouseDragged(with e: NSEvent) { live(e) }
  override func rightMouseUp(with e: NSEvent) { live(e) }
  override func otherMouseDown(with e: NSEvent) { live(e) }
  override func otherMouseDragged(with e: NSEvent) { live(e) }
  override func otherMouseUp(with e: NSEvent) { live(e) }
  override func mouseMoved(with e: NSEvent) { live(e) }
  override func tabletPoint(with e: NSEvent) { live(e) }
  func preview() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    guard model.preview, model.brush.elliptical, let s = model.last, s.kind != "mouse" else {
      outline.path = nil
      return
    }
    let d = Stamp(s, model.brush)
    let rx = d.radii.x * 1.7
    let ry = d.radii.y * 1.7
    let path = CGPath(
      ellipseIn: CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry), transform: nil)
    outline.path = path
    outline.position = CGPoint(x: s.p.x, y: s.p.y)
    outline.setAffineTransform(CGAffineTransform(rotationAngle: d.angle))
  }
}
final class Header: Flipped {
  var status = "No input yet", rotationMissing = false
  override func draw(_ dirtyRect: NSRect) {
    fill(bounds, .white)
    fill(
      .init(x: 0, y: bounds.height - 1, width: bounds.width, height: 1),
      NSColor(white: 0.87, alpha: 1))
    fill(.init(x: 20, y: 17, width: 34, height: 34), purple, 10)
    let trace = NSBezierPath()
    trace.lineWidth = 2.7
    trace.lineCapStyle = .round
    trace.move(to: .init(x: 27, y: 38))
    trace.curve(
      to: .init(x: 47, y: 29), controlPoint1: .init(x: 38, y: 12),
      controlPoint2: .init(x: 34, y: 56))
    NSColor.white.setStroke()
    trace.stroke()
    text("Pen tester", 65, 20, 21, dark, .bold)
    text("Brush", 215, 25, 14, dark, .medium)
    let active = status == "Pen detected"
    let c = active ? NSColor(srgbRed: 0.03, green: 0.44, blue: 0.32, alpha: 1) : purple
    text(status, bounds.width - 24, 23, 15, c, .semibold, right: true)
    if rotationMissing {
      text("No rotation detected", bounds.width - 220, 24, 14, dark, .medium, right: true)
    }
  }
}
final class TesterView: Flipped {
  let guide = Acceptance()
  let model = Tester(), head = Header(), picker = NSPopUpButton(), clearButton = NSButton()
  let panel: Panel, canvas: Canvas
  override init(frame: NSRect) {
    panel = Panel(model)
    canvas = Canvas(model)
    super.init(frame: frame)
    appearance = NSAppearance(named: .aqua)
    guide.host = self
    guide.isHidden = !CommandLine.arguments.contains("--guided")
    addSubview(guide)
    for v in [canvas, panel, head] as [NSView] { addSubview(v) }
    picker.addItems(withTitles: Brush.allCases.map { $0.rawValue })
    picker.controlSize = .large
    picker.frame = NSRect(x: 261, y: 16, width: 177, height: 36)
    picker.target = self
    picker.action = #selector(selectBrush)
    picker.setAccessibilityLabel("Brush")
    clearButton.title = "Clear"
    clearButton.controlSize = .large
    clearButton.bezelStyle = .rounded
    clearButton.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
    clearButton.imagePosition = .imageLeading
    clearButton.frame = NSRect(x: 449, y: 16, width: 98, height: 36)
    clearButton.target = self
    clearButton.action = #selector(clearCanvas)
    head.addSubview(picker)
    head.addSubview(clearButton)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layout() {
    super.layout()
    let width = bounds.width - 338
    let inset: CGFloat = guide.isHidden ? 0 : 78
    guide.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 78)
    head.frame = NSRect(x: 0, y: inset, width: bounds.width, height: 68)
    panel.frame = NSRect(x: width, y: 68 + inset, width: 338, height: bounds.height - 68 - inset)
    canvas.frame = NSRect(x: 0, y: 68 + inset, width: width, height: bounds.height - 68 - inset)
  }
  @objc func selectBrush() {
    model.brush = Brush.allCases[picker.indexOfSelectedItem]
    canvas.dirty = true
    window?.makeFirstResponder(canvas)
  }
  @objc func clearCanvas() {
    model.clear()
    canvas.dirty = true
    window?.makeFirstResponder(canvas)
  }
  var previousRate = 0
  func refresh(_ t: Double) {
    let rate = model.rate(t)
    let status = model.status(t)
    if canvas.dirty || rate != previousRate || status != head.status {
      previousRate = rate
      head.status = status
      head.rotationMissing = model.brush == .rotation && !model.hasTwist
      head.needsDisplay = true
      panel.needsDisplay = true
      canvas.preview()
      canvas.dirty = false
    }
    canvas.ink.present()
  }
}
