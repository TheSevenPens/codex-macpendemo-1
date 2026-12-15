import Cocoa
import Core

private func verify(_ condition: Bool, _ name: String) {
  if !condition {
    NSLog("FAILED %@", name)
    exit(1)
  }
}
private func pen(_ x: Double, _ y: Double, _ f: Double, _ bits: Int = 0) -> Sample {
  Sample(P(x, y), 0, f, P(20, 45), 60, bits)
}
// Raw tablet vectors are specified independently of the y-down sample format.
private func checkAngles() {
  let canvas = Canvas(Tester())
  let model = canvas.model
  let ink = canvas.ink
  ink.resize(NSSize(width: 81, height: 81), 1)
  func checkAxis(_ brush: Brush, _ tilt: NSPoint, _ rotation: Double, _ degrees: Double) {
    model.clear()
    model.brush = brush
    var s = Sample(P(40.5, 40.5), 0, 0, TabletAxes.tilt(tilt), TabletAxes.twist(rotation), 0)
    let angle = degrees * Double.pi / 180
    if brush == .rotation {
      verify(s.twist == degrees, "normalized barrel angle")
    } else {
      verify(abs(s.orientation!.x - degrees) < 1e-6, "azimuth expected \(degrees) for \(tilt)")
    }
    let dx = Int((12 * cos(angle)).rounded())
    let dy = Int((12 * sin(angle)).rounded())
    model.receive(s, at: 0)
    canvas.preview()
    let matrix = canvas.outline.affineTransform()
    verify(
      abs(matrix.a - cos(angle)) < 1e-6 && abs(matrix.b - sin(angle)) < 1e-6,
      "hover axis \(brush) \(degrees)")
    s.pressure = 0.7
    model.receive(s, at: 1)
    canvas.preview()
    verify(canvas.outline.affineTransform() == matrix, "contact matches hover")
    ink.render(test: true)
    let pixels = ink.pixels()
    verify(
      pixels[(40 + dy) * 81 + 40 + dx] != .max && pixels[(40 + dx) * 81 + 40 - dy] == .max,
      "Metal long and short axes \(brush) \(degrees)")
    s.pressure = 0
    model.receive(s, at: 2)
    ink.render(test: true)
    verify(ink.pixels() == pixels, "lift preserves orientation")
  }
  for brush in [Brush.direction, .amount] {
    for (x, y, degrees) in [
      (-1, 1, 225), (1, 1, 315), (-1, -1, 135), (1, -1, 45), (0, 1, 270), (1, 0, 0), (0, -1, 90),
      (-1, 0, 180),
    ] {
      checkAxis(brush, NSPoint(x: Double(x) / 2, y: Double(y) / 2), 30, Double(degrees))
    }
  }
  for (raw, expected) in [(315, 45), (45, 315), (360, 0), (0, 0), (1, 359), (359, 1), (-45, 45)] {
    checkAxis(.rotation, NSPoint(x: -0.5, y: 0.5), Double(raw), Double(expected))
  }
  print("Passed tablet orientation checks for readouts, preview and Metal ink")
}
func pixelChecks() {
  checkAngles()
  for scale in [1.0, 1.25, 1.5, 2, 2.25, 3] {
    let ink = Ink()
    let t = Tester()
    t.emit = ink.enqueue
    ink.resize(NSSize(width: 200, height: 160), scale)
    func frame() -> [UInt32] {
      ink.render(test: true)
      return ink.pixels()
    }
    func at(_ bytes: [UInt32], _ x: Double, _ y: Double) -> UInt32 {
      bytes[Int(y * scale) * ink.w + Int(x * scale)]
    }
    let blank = frame()
    verify(
      blank.count == Int(200 * scale) * Int(160 * scale) && blank.allSatisfy { $0 == UInt32.max },
      "D1 paper")
    t.receive(pen(20.25, 30.5, 0.5), at: 0)
    let tap = frame()
    verify(at(tap, 20, 30) != .max, "tap")
    t.receive(pen(180, 30, 0), at: 1)
    verify(tap == frame(), "I9 no release tail")
    t.receive(pen(100, 100, 1), at: 2)
    verify(frame() != tap, "cancel setup")
    t.cancel()
    verify(frame() == tap, "I6 rollback")
    t.receive(pen(44, 55, 1), at: 3)
    t.clear()
    t.receive(pen(100, 100, 1), at: 4)
    t.receive(pen(120, 120, 0), at: 5)
    verify(frame() == blank, "I10 clear")
    t.brush = .opacity
    for p in [(20, 70), (170, 70), (95, 70), (95, 30), (95, 140)] {
      t.receive(pen(Double(p.0), Double(p.1), 0.2), at: 6)
    }
    let active = frame()
    let pixel = at(active, 95, 70)
    verify(
      pixel == at(active, 50, 70) && (207...211).contains(Int((pixel >> 16) & 255)),
      "B9 even crossing")
    t.receive(pen(95, 140, 0), at: 7)
    verify(frame() == active, "opacity commit")
    t.receive(pen(95, 70, 0.2), at: 8)
    t.receive(pen(95, 70, 0), at: 9)
    verify(at(frame(), 95, 70) < pixel, "B9 independent strokes")
    t.clear()
    t.brush = .width
    t.receive(pen(50, 60, 1, 32), at: 10)
    t.receive(pen(50, 60, 0), at: 11)
    let red = at(frame(), 50, 60)
    verify(((red >> 16) & 255) > 210 && red & 255 < 90, "I13 red")
    ink.resize(NSSize(width: 340, height: 180), scale)
    t.receive(pen(280, 80, 1), at: 12)
    t.receive(pen(280, 80, 0), at: 13)
    let grown = frame()
    verify(at(grown, 50, 60) == red && at(grown, 280, 80) != .max, "D5 grow")
    for brush in Brush.allCases {
      let samples = recording("fast", [0], P(340, 180))[0]
      func replay(_ incremental: Bool) -> [UInt32] {
        t.clear()
        t.brush = brush
        for (i, s) in samples.enumerated() {
          t.receive(s, at: s.time)
          if incremental && i % 12 == 0 { ink.render(test: true) }
        }
        var lift = samples.last!
        lift.pressure = 0
        lift.buttons = 0
        t.receive(lift, at: 0.6)
        return frame()
      }
      let live = replay(true)
      let batch = replay(false)
      verify(
        live == batch && live.contains { $0 != .max }, "I2 incremental vs batch " + brush.rawValue)
    }
    print("Passed Metal pixel checks at", scale)
  }
}
private func percentile(_ a: [Double], _ p: Double) -> Double {
  a.sorted()[Int(ceil(p * Double(a.count))) - 1]
}
@MainActor func checks(_ c: Controller) async {
  let v = c.view
  let canvas = v.canvas
  let t = v.model
  func delay(_ dt: Double) async { if dt > 0 { try? await Task.sleep(for: .seconds(dt)) } }
  await delay(0.2)
  verify(c.window.isKeyWindow && c.frames.count > 2, "window startup")
  let mouse = NSEvent.mouseEvent(
    with: .leftMouseDown, location: canvas.convert(.init(x: 60.25, y: 55.75), to: nil),
    modifierFlags: [], timestamp: 1, windowNumber: c.window.windowNumber, context: nil,
    eventNumber: 1, clickCount: 1, pressure: 0.5)!
  canvas.mouseDown(with: mouse)
  verify(t.owner == -1 && t.last!.p == P(60.25, 55.75) && t.last!.pressure == nil, "mouse mapping")
  c.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
  verify(t.owner == nil, "focus loss")
  v.clearButton.performClick(nil)
  for (i, b) in Brush.allCases.enumerated() {
    v.picker.selectItem(at: i)
    _ = v.picker.sendAction(v.picker.action!, to: v.picker.target)
    verify(t.brush == b, "brush selection")
    canvas.send(pen(10, 20, 0))
    canvas.preview()
    verify((canvas.outline.path != nil) == b.elliptical, "outline")
    t.leave()
    canvas.preview()
    verify(canvas.outline.path == nil, "I11")
  }
  let before = t.received
  for i in 0..<110 {
    let s = pen(100.125 + Double(i), 25.25, 0.25)
    canvas.send(s)
    verify(t.last!.p == s.p, "I1")
  }
  verify(t.received - before == 110 && v.panel.items()[2].1 == "0.2500", "Z2 pressure")
  v.clearCanvas()
  canvas.send(pen(12, 22, 0))
  pixelChecks()
  await delay(0.25)
  let initial = c.window.frame
  var log = layerChecks()
  let guided = Acceptance(frame: NSRect(x: 0, y: 0, width: 1060, height: 78))
  verify(guided.go.attributedTitle.string == "Start", "start label")
  guided.act(guided.go)
  for step in guided.steps {
    let expected = NSAttributedString(
      string: step.expected, attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .medium)])
    verify(expected.size().width < 740, "guide text width")
    verify(guided.skip.isHidden != step.optional, "skip visibility")
    guided.act(step.optional ? guided.skip : guided.go)
  }
  verify(
    guided.results.count == (Acceptance.angles ? 3 : 12)
      && guided.results.filter { $0 == "Skip" }.count == (Acceptance.angles ? 1 : 5), "acceptance")

  for scale in [2.0, 3.0] {
    guard let screen = NSScreen.screens.first(where: { $0.backingScaleFactor == 2 }) else {
      fatalError("2x display required for benchmark")
    }
    c.window.setFrameOrigin(
      .init(
        x: screen.visibleFrame.midX - initial.width / 2,
        y: screen.visibleFrame.midY - initial.height / 2))
    await delay(0.35)
    canvas.ink.resize(canvas.bounds.size, scale)
    v.clearCanvas()
    await delay(0.15)
    verify(canvas.ink.scale == scale, "bench size")
    let idle = c.frames.count
    while c.frames.count < idle + 91 { await delay(0.01) }
    let period = percentile(
      (idle + 1...idle + 90).map { (c.frames[$0].0 - c.frames[$0 - 1].0) * 1000 }, 0.5)
    log.append(
      String(
        format: "%.0fx • %d × %d backing pixels • %.3f ms idle period", scale, canvas.ink.w,
        canvas.ink.h, period))
    if scale == 3 {
      v.picker.selectItem(withTitle: Brush.rotation.rawValue)
      v.selectBrush()
      let start = c.frames.count
      let oldRevision = t.revision
      var costs = [Double]()
      for j in 0..<200 {
        let stamp = CACurrentMediaTime()
        var hover = pen(100 + Double(j) * 3, 180, 0)
        hover.twist = Double(j)
        canvas.send(hover)
        canvas.preview()
        costs.append(1000 * (CACurrentMediaTime() - stamp))
        await delay(1 / 120)
      }
      verify(
        oldRevision == t.revision && canvas.ink.history.count == 1 && canvas.outline.path != nil,
        "PF4 hover without ink")
      let dropped = (start..<c.frames.count).filter {
        (c.frames[$0].0 - c.frames[$0 - 1].0) * 1000 > period * 1.5
      }.count
      log.append(
        String(format: "PF4 hover mean %.4f ms, %d late", costs.reduce(0, +) / 200, dropped))
    }
    let samples = recording("fast", [0], P(canvas.bounds.width, canvas.bounds.height))[0]
    func replay() async {
      let begin = CACurrentMediaTime()
      for s in samples {
        await delay(begin + s.time - CACurrentMediaTime())
        canvas.send(s)
      }
      var up = samples.last!
      up.buttons = 0
      up.pressure = 0
      canvas.send(up)
      await delay(0.06)
    }
    for (i, brush) in Brush.allCases.enumerated() {
      v.picker.selectItem(at: i)
      v.selectBrush()
      v.clearCanvas()
      await replay()
      canvas.delays.removeAll()
      let first = c.frames.count
      let rev = t.revision
      await replay()
      verify(
        t.revision == rev + 1 && canvas.delays.count == 91 && c.window.isKeyWindow
          && canvas.ink.scale == scale, "PF5 proof " + brush.rawValue)
      let work = percentile(c.frames[first...].map { $0.1 }, 0.95)
      let latency = percentile(canvas.delays, 0.95)
      let late = (first..<c.frames.count).filter {
        (c.frames[$0].0 - c.frames[$0 - 1].0) * 1000 > period * 1.5
      }.count
      log.append(
        String(
          format: "%@ | %.3f | %.3f | %d | %@", brush.rawValue, work, latency, late,
          (work < 5 && latency < 8 && (brush.elliptical || late == 0)) ? "pass" : "fail"))
    }
  }
  for s in log { print(s) }
  try! (log.joined(separator: "\n") + "\n").write(
    toFile: ".cache/tester-speed.txt", atomically: true, encoding: .utf8)
}
private func layerChecks() -> [String] {
  var report = [String]()
  let ink = Ink()
  ink.resize(.init(width: 2048, height: 1536), 1)
  ink.render(test: true)
  for radius in [P(25, 25), P(35, 10)] {
    let start = CACurrentMediaTime()
    ink.enqueue(.begin(false))
    for i in 0..<100 {
      var d = Stamp(pen(Double(i % 10) * 100 + 100, Double(i / 10) * 100 + 100, 1), .width)
      d.radii = radius
      d.angle = Double(i)
      ink.enqueue(.dab(d))
    }
    ink.render(test: true)
    report.append(
      String(
        format: "PF1 %.0f × %.0f mean %.4f ms/dab", radius.x * 2, radius.y * 2,
        (CACurrentMediaTime() - start) * 10))
    ink.enqueue(.clear)
    ink.render(test: true)
  }
  let t = Tester()
  t.emit = ink.enqueue
  for i in 0...1 {
    t.receive(pen(10, 10, 1), at: 0)
    t.receive(pen(2030, 1520, 1), at: 1)
    ink.render(test: true)
    ink.needsPresent = false
    let start = CACurrentMediaTime()
    t.receive(pen(2030, 1520, 0), at: 2)
    ink.render(test: true)
    let cost = (CACurrentMediaTime() - start) * 1000
    verify(!ink.needsPresent && !ink.active, "PF2 no extra present")
    if i == 1 { report.append(String(format: "PF2 lift %.4f ms", cost)) }
  }
  for scale in [1.0, 3.0] {
    ink.resize(.init(width: 942, height: 668), scale)
    ink.enqueue(.clear)
    ink.enqueue(.begin(false))
    ink.render(test: true)
    var times = [Double]()
    for j in 0...50 {
      var d = Stamp(pen(100 + Double(j) * 3, 100, 1), .width)
      d.radii = P(repeating: 32 / scale)
      let start = CACurrentMediaTime()
      ink.enqueue(.dab(d))
      ink.render()
      times.append(1000 * (CACurrentMediaTime() - start))
      let fence = queue.makeCommandBuffer()!
      fence.commit()
      fence.waitUntilCompleted()
    }
    report.append(
      String(
        format: "PF3 %.0fx 64px update median CPU submission %.4f ms", scale,
        percentile(Array(times.dropFirst()), 0.5)))
  }
  return report
}
