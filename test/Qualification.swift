import Foundation
import Testing

@testable import Core

private func length(_ p: P) -> Double { hypot(p.x, p.y) }
private func filtered(
  _ samples: [Sample], _ mode: Int, _ amount: Double, _ scale: Double = 1, _ pressure: Double = 0
) -> [(P, Double)] {
  let a = Painter()
  a.round.smoothing = mode
  a.round.amount = amount
  a.round.size = 1
  a.round.pressureMode = 1
  a.round.pressureAmount = pressure
  let d = a.current
  d.view.zoom = scale
  var out = [(P, Double)]()
  for (i, s) in samples.enumerated() {
    if i == 0 { a.begin(s) } else { d.append(s) }
    if let (q, p) = d.smoothed { out.append((q * scale, p)) }
  }
  return out
}
@Test func smoothingQualification() {
  let real = recording("loops", [0], P(500, 300))[0].filter { ($0.pressure ?? 0) > 0 }
  for mode in 0...2 {
    let out = filtered(real, mode, 0)
    #expect(out.map { $0.0 } == real.map { $0.p }, "SF1")
  }
  let wave = (0...400).map { i -> Sample in
    let t = Double(i) / 200
    let v = 3 * sin(24 * Double.pi * t)
    return Sample(P(80 * t + v, 80 * t - v) / sqrt(2), t, i % 2 == 0 ? 0.2 : 0.8)
  }
  var rms = Double.infinity
  for amount in [0.0, 20, 50, 80, 100] {
    let wobble = filtered(wave, 1, amount).dropFirst(100).map { abs($0.0.x - $0.0.y) / sqrt(2) }
    let sum = wobble.reduce(0) { $0 + $1 * $1 }
    #expect(sum < rms, "SF2")
    rms = sum
    if amount == 50 { #expect(wobble.max()! <= 1) }
  }
  for speed in [100.0, 400, 1200] {
    let samples = (0...400).map { i in Sample(P(speed * Double(i) / 200, 20), Double(i) / 200, 1) }
    for amount in [20.0, 50, 80] {
      let q = filtered(samples, 1, amount)[200].0.x
      let lag = speed * 1.0025 - q
      #expect(abs(lag / (speed * 0.16 * pow(amount / 100, 1.6)) - 1) < 0.05, "SF3")
      let x = filtered(samples, 2, amount, 2)[200].0.x
      #expect(abs(speed - x - amount * 0.5) < 0.5, "SF3 string")
    }
  }
  let p = filtered(wave, 0, 0, 1, 80)
  #expect(p.map { $0.0 } == wave.map { $0.p })
  let variation = zip(p, p.dropFirst()).reduce(0.0) { $0 + abs($1.0.1 - $1.1.1) }
  #expect(variation < 0.7 * 400 * 0.6, "SF5")
  let a = Painter()
  a.round.smoothing = 1
  a.round.pressureMode = 1
  a.round.amount = 15
  a.round.pressureAmount = 24
  a.erasing = true
  a.brush.smoothing = 2
  a.brush.amount = 75
  a.brush.pressureMode = 0
  a.brush.pressureAmount = 95
  a.erasing = false
  #expect(
    a.brush.smoothing == 1 && a.brush.pressureMode == 1 && a.brush.amount == 15
      && a.brush.pressureAmount == 24, "SF6")
  for k in 0...2 {
    let d = PaintDocument()
    a.round.amount = 80
    d.begin(a.round, color: a.color, erase: false)
    for i in 0...100 { d.append(Sample(P(Double(i * 5 + 10), 30), Double(i) / 200, 1)) }
    if k > 0 { d.append(Sample(P(750, 30), 0.51, 0, nil, nil, k == 1 ? 1 : 0)) }
    d.commit()
    #expect(d.endpoint == P(510, 30))
    #expect(d.pixel(510, 30).x == 0 && d.pixel(550, 30).x == 255, "SF7")
  }
  let peak = P(60, 10)
  let points = (0...80).map { i in
    Sample(peak + P(Double(i - 40) / 2, Double(abs(i - 40)) * 1.5), Double(i) / 500, 1)
  }
  let nearest = filtered(points, 1, 15).map { length($0.0 - peak) }.min()!
  #expect(nearest <= 6, "SF8")
}
@Test func figureEightRates() {
  func path(_ hz: Int, _ burst: Bool = false) -> [P] {
    let stroke = (0...hz).map { i -> Sample in
      let t = Double(i) / Double(hz)
      return Sample(P(200 + 180 * sin(2 * Double.pi * t), 150 + 100 * sin(4 * Double.pi * t)), t, 1)
    }
    let a = Painter()
    let d = a.current
    a.round.smoothing = 1
    a.round.size = 1
    var queue = stroke.enumerated().map { ($0.offset == 0 ? Phase.down : .move, $0.element) }
    if burst {
      for i in queue.indices { queue[i].1.time = Double((i + 7) / 8 * 8) / Double(hz) }
      var last: Double?
      spreadBursts(&queue, previousTime: &last)
    }
    var result = [P]()
    for (phase, s) in queue {
      if phase == .down { a.begin(s) } else { d.append(s) }
      result.append(d.smoothed!.0)
    }
    d.commit()
    result.append(d.endpoint!)
    return result
  }
  let a = path(100)
  let b = path(200)
  let burst = path(200, true)
  #expect(zip(b, burst).allSatisfy { length($0 - $1) < 1.0 }, "SF4 burst")
  func deviation(_ point: P, _ poly: [P]) -> Double {
    var best = Double.infinity
    for (x, y) in zip(poly, poly.dropFirst()) {
      let v = y - x
      let delta = point - x
      let t = min(1, max(0, (v.x * delta.x + v.y * delta.y) / (v.x * v.x + v.y * v.y)))
      best = min(best, length(delta - v * t))
    }
    return best
  }
  #expect(a.map { deviation($0, b) }.max()! <= 1, "SF4")
  #expect(b.map { deviation($0, a) }.max()! <= 1, "SF4 reverse")
}
@Test func crossingTail() {
  func draw(_ all: Bool) -> PaintDocument {
    let a = Painter()
    let d = a.current
    a.round.endTaper = true
    a.round.taper = 150
    a.round.size = 200
    a.begin(Sample(P(10, 300), 0, 1))
    for p in [P(3500, 300), P(3500, 800), P(2000, 800), P(2000, 240)] { d.append(Sample(p, 1, 1)) }
    d.commit(fullRedraw: all)
    return d
  }
  let suffix = draw(false)
  let full = draw(true)
  #expect(suffix.layers == full.layers)
  #expect(suffix.redrawnTiles > 0 && suffix.redrawnTiles < suffix.strokeTiles / 3)
}
@Test func mixedEdits() {
  let a = Painter()
  let d = a.current
  let q = P(128, 128)
  d.view = ViewMap(2, Double.pi / 6, true, P(500, 20))
  func dab() {
    a.begin(Sample(d.view.screen(q), 0, 1))
    d.commit()
  }
  a.round.opacity = 0.2
  d.setOpacity(0.5)
  a.begin(Sample(d.view.screen(q), 0, 1))
  for x in [160.0, 90, 128] { d.append(Sample(d.view.screen(P(x, 128)), 1, 1)) }
  d.commit()
  #expect(d.pixel(128, 128).x == 230)
  dab()
  #expect(d.pixel(128, 128).x == 209)
  var steps = [d.layers]
  d.addLayer()
  steps.append(d.layers)
  dab()
  steps.append(d.layers)
  d.setOpacity(0.4)
  steps.append(d.layers)
  d.select(1)
  d.toggleVisibility()
  steps.append(d.layers)
  d.select(2)
  d.deleteLayer()
  steps.append(d.layers)
  for s in steps.dropLast().reversed() {
    d.undo()
    #expect(d.layers == s)
  }
  for s in steps.dropFirst() {
    d.redo()
    #expect(d.layers == s)
  }
  let e = PaintDocument(2048, 2048, budget: 300000)
  for i in 0..<40 {
    e.begin(a.round, color: a.color, erase: false)
    e.append(Sample(P(Double(20 + i * 40), 400), 0, 1))
    e.commit()
  }
  #expect(e.historyCount < 40 && e.historyBytes <= 300000)
  let final = e.layers
  while e.canUndo { e.undo() }
  #expect(e.pixel(20, 400).x < 255 && e.pixel(1580, 400).x == 255)
  while e.canRedo { e.redo() }
  #expect(e.layers == final)
}
@Test func projectedTiltAndTwist() {
  let pen = Sample(P(42, 72), 0, 1, P(45, 0), 0)
  for mirrored in [true, false] {
    let map = ViewMap(2.5, .pi / 2, mirrored, P(87, 95))
    let sample = map.documentSample(pen)
    let stamp = Stamp(sample, .direction)
    #expect(abs(cos(stamp.angle)) < 1e-8 && stamp.radii.x > stamp.radii.y)
    #expect(abs(sample.twist! - 270) < 1e-8)
    #expect(length(map.screen(stamp.p) - pen.p) < 1e-8)
  }
}

@Test func liftReusesPresentedTiles() {
  let a = Painter()
  let d = a.current
  a.round.size = 300
  let p = P(2050, 1560)
  a.begin(Sample(p, 0, 1))
  d.append(Sample(P(3050, 1560), 0.5, 1))
  var live = [Int: [Pixel]]()
  d.flush { x, y, _, _, pixels in live[y * 4000 + x] = pixels }
  #expect(!live.isEmpty)
  d.commit()
  var uploads = 0
  d.flush { _, _, _, _, _ in uploads += 1 }
  #expect(uploads == 0)
  var after = [Int: [Pixel]]()
  d.invalidateAll()
  d.flush { x, y, _, _, pixels in after[y * 4000 + x] = pixels }
  #expect(after.allSatisfy { live[$0.key] == $0.value })
  d.undo()
  d.flush { _, _, _, _, _ in uploads += 1 }
  #expect(uploads > 0)
}
