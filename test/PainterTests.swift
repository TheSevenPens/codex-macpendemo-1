import Testing

@testable import Core

private let white = Pixel(repeating: 255)
private let black = Pixel(0, 0, 0, 255)
private func tap(_ app: Painter, _ p: P, _ pressure: Double = 1, _ kind: String = "pen") {
  app.begin(Sample(app.current.view.screen(p), 0, pressure, nil, nil, 1, kind))
  app.current.commit()
}
@Test func pressurePixels() {
  let app = Painter()
  app.round = PaintBrush(size: 32, low: 0.1, high: 0.8, minimum: 3)
  app.eraser.bend = 1
  for (i, pressure) in [0.05, 0.45, 0.8].enumerated() {
    let y = 50 + i * 50
    tap(app, P(100, Double(y)), pressure)
    let width = (70..<130).filter { app.current.pixel($0, y) != white }.count
    #expect(width == [0, 16, 32][i])
  }
  for bend in [-1.0, 0, 1] {
    let b = PaintBrush(size: 1, bend: bend)
    let values = (0...100).map { b.diameter(Double($0) / 100) }
    #expect(values == values.sorted())
    #expect(values[50] == [0.0625, 0.5, 0.8408964152537145][Int(bend) + 1])
  }
}
@Test func paintMaskAndHistory() {
  let a = Painter()
  let p = P(64, 64)
  a.round.opacity = 0.2
  let d = a.current
  a.begin(Sample(p, 0, 1))
  for x in [100, 32, 64] { d.append(Sample(P(Double(x), 64), 1, 1)) }
  #expect(d.pixel(64, 64).x == 204)
  d.commit()
  #expect(d.pixel(64, 64).x == 204)
  tap(a, p)
  #expect(d.pixel(64, 64).x == 163)
  let bytes = d.historyBytes
  d.undo()
  #expect(d.pixel(64, 64).x == 204 && d.historyBytes == bytes)
  d.redo()
  #expect(d.pixel(64, 64).x == 163)
  d.undo()
  tap(a, P(120, 80))
  d.redo()
  #expect(d.pixel(64, 64).x == 204)
}
@Test func transformedEraser() {
  let a = Painter()
  let p = P(128, 180)
  let d = a.current
  let red = Pixel(255, 0, 0, 255)
  a.color = red
  tap(a, p)
  d.select(2)
  a.color = black
  tap(a, p)
  d.view = ViewMap(2, .pi / 2, true, P(600, 600))
  a.begin(Sample(P(240, 344), 0, 1, nil, nil, 32, "eraser"))
  #expect(d.pixel(128, 180) == red)
  d.cancel()
  #expect(d.pixel(128, 180) == black)
  tap(a, p, 1, "eraser")
  #expect(d.pixel(128, 180) == red && !a.erasing)
  d.undo()
  #expect(d.pixel(128, 180) == black)
  d.redo()
  #expect(d.pixel(128, 180) == red)
  tap(a, p)
  #expect(d.pixel(128, 180) == black)
}
@Test func replayAndDocumentIsolation() {
  let a = Painter()
  let d = a.current
  let samples = recording("fast", [0], P(4000, 3000))[0]
  a.begin(samples[0])
  for s in samples.dropFirst() { d.append(s) }
  let peak = samples.max { $0.pressure! < $1.pressure! }!.p
  let x = Int(peak.x)
  let y = Int(peak.y)
  let live = d.pixel(x, y)
  #expect(live != white)
  d.commit()
  #expect(d.pixel(x, y) == live)
  d.undo()
  #expect(d.pixel(x, y) == white)
  d.redo()
  #expect(d.pixel(x, y) == live)
  let odd = PaintDocument(1001, 777, budget: 64 * 64 * 4)
  a.add(odd)
  tap(a, P(20, 20), 1, "touch")
  #expect(odd.historyBytes == 0)
  tap(a, P(20, 20), 0, "mouse")
  tap(a, P(1000, 776))
  #expect(odd.pixel(1000, 776) == black)
  odd.undo()
  odd.undo()
  #expect(odd.pixel(1000, 776) == white && odd.pixel(20, 20) == black)
  a.focus(0)
  #expect(a.current === d && d.pixel(x, y) == live)
}

@Test func layerEditsFollowFocus() {
  let a = Painter()
  let first = a.current
  let add = { a.current.addLayer() }
  a.add(PaintDocument(1001, 777))
  let d = a.current
  add()
  #expect(d.selected == 2 && d.layers.count == 4)
  tap(a, P(100, 100))
  d.setOpacity(0.5)
  let faint = d.pixel(100, 100)
  #expect(faint.x == 128)
  d.toggleVisibility()
  #expect(d.pixel(100, 100) == white)
  d.undo()
  let bytes = d.historyBytes
  d.deleteLayer()
  #expect(d.historyBytes >= bytes + 16384 && d.pixel(100, 100) == white)
  d.undo()
  #expect(d.pixel(100, 100) == faint && d.selected == 2)
  d.undo()
  #expect(d.pixel(100, 100) == black)
  d.undo()
  d.undo()
  #expect(d.layers.count == 3 && d.selected == 1)
  for _ in 0..<4 { d.redo() }
  #expect(d.layers.count == 3 && d.pixel(100, 100) == white)
  a.focus(0)
  #expect(first.layers.count == 3 && first.historyBytes == 0)
  add()
  #expect(first.layers.count == 4 && d.layers.count == 3)
}

@Test func fiftyStrokeUndo() {
  let a = Painter()
  let d = a.current
  for i in 0..<60 { tap(a, P(Double(20 + 64 * i), 1500)) }
  let bytes = d.historyBytes
  for i in (10..<60).reversed() {
    d.undo()
    #expect(d.pixel(20 + 64 * i, 1500) == white && d.pixel(20 + 64 * (i - 1), 1500) == black)
  }
  for i in 10..<60 {
    d.redo()
    #expect(d.pixel(20 + 64 * i, 1500) == black)
  }
  #expect(d.historyBytes == bytes && bytes == 60 * 64 * 64 * 4)
}

@Test func viewNavigation() {
  for scale in [1.0, 1.25, 1.5, 2, 2.25, 3] {
    var v = ViewMap(0.59 / scale)
    let p = P(130, 210)
    v.step(true, center: p, scale: scale)
    #expect(abs(v.zoom * scale - 2 / 3) < 1e-10)
    v.step(true, center: p, scale: scale)
    #expect(abs(v.zoom * scale - 1) < 1e-10)
    #expect(abs(v.pan.x * scale - (v.pan.x * scale).rounded()) < 1e-9)
    let anchor = v.doc(p)
    v.adjust(about: p, scale: scale, zoom: 2.5, degrees: 30, flipX: true, flipY: true)
    let q = v.screen(anchor)
    #expect(abs(q.x - p.x) + abs(q.y - p.y) < 1e-8)
    v.adjust(about: p, scale: scale, degrees: 90, flipX: true)
    let axis = v.documentVector(P(1, 0))
    #expect(abs(axis.x) < 1e-10 && abs(axis.y - 1) < 1e-10)
  }
}
@Test func smoothingAndCatchUp() {
  let a = Painter()
  let d = a.current
  func jitter(_ amount: Double) -> (Double, Double) {
    a.round.smoothing = 1
    a.round.pressureMode = 1
    a.round.amount = amount
    a.round.pressureAmount = amount
    var dy = 0.0
    var dp = 0.0
    for i in 0..<100 {
      let s = Sample(
        P(10 + Double(i), i % 2 == 0 ? 95 : 105), Double(i) * 0.004, i % 2 == 0 ? 0.1 : 0.3)
      let prev = d.smoothed
      if i == 0 { a.begin(s) } else { d.append(s) }
      if let prev, let now = d.smoothed {
        dy += abs(now.0.y - prev.0.y)
        dp += abs(now.1 - prev.1)
      }
    }
    d.cancel()
    return (dy, dp)
  }
  let full = jitter(0)
  let smooth = jitter(50)
  #expect(full.0 == 990 && abs(full.1 - 19.8) < 1e-6)
  #expect(smooth.0 < full.0 / 2 && smooth.1 < full.1 / 2)
  a.round.smoothing = 2
  a.round.amount = 100
  a.begin(Sample(P(30, 30), 0, 1))
  d.append(Sample(P(140, 30), 0.02, 1))
  #expect(d.pixel(140, 30) == white)
  d.append(Sample(P(250, 30), 0.03, 0))
  d.commit()
  #expect(d.pixel(140, 30) == black && d.pixel(180, 30) == white)
}
@Test func taperJoins() {
  let a = Painter()
  let d = a.current
  a.round.size = 200
  a.round.taper = 150
  a.round.endTaper = true
  a.begin(Sample(P(20.5, 150.5), 0, 1))
  d.append(Sample(P(720.5, 150.5), 1, 1))
  #expect(d.pixel(22, 170) == white && d.pixel(400, 170) == black)
  d.commit()
  #expect(d.pixel(718, 170) == white)
  #expect((20...720).allSatisfy { d.pixel($0, 150) != white })
}
