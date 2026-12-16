import Foundation
import Testing

@testable import Core

@Test func airbrushClock() {
  for spray in [false, true] {
    let a = Painter()
    let d = a.current
    a.choose("Airbrush")
    a.brush.spray = spray
    a.begin(Sample(P(80.5, 80.5), 0, 1))
    var early = 0
    for i in 0...36 {
      _ = d.tick(Double(i) / 60)
      if i == 6 { early = 255 - Int(d.pixel(80, 80).x) }
    }
    let final = 255 - Int(d.pixel(80, 80).x)
    #expect(spray ? final > early * 2 : final == early)
    d.commit()
    #expect(!d.tick(100) && d.revision == 1)
  }
}
@Test func pencilThroughView() {
  for rotated in [false, true] {
    let a = Painter()
    let d = a.current
    a.choose("Pencil")
    a.brush.size = 20
    a.brush.grain = 0.4
    d.view = ViewMap(2, rotated ? .pi / 2 : 0, true, P(500, 500))
    a.begin(Sample(d.view.screen(P(100, 100)), 0, 1, P(60, 0)))
    d.commit()
    let w = (50...150).filter { d.pixel($0, 100).x < 255 }.count
    let h = (50...150).filter { d.pixel(100, $0).x < 255 }.count
    #expect(rotated ? Double(h) > 1.6 * Double(w) : Double(w) > 1.6 * Double(h))
    let saved = d.layers
    d.undo()
    d.view.pan += P(25, 37)
    a.begin(Sample(d.view.screen(P(100, 100)), 0, 1, P(60, 0)))
    d.commit()
    #expect(saved == d.layers)
    a.choose("Round")
    a.brush.size = 32
    a.choose("Pencil")
    a.eraseWithBrush = true
    a.begin(Sample(d.view.screen(P(100, 100)), 1, 1, P(60, 0)))
    d.commit()
    #expect(d.layers != saved)
    a.choose("Eraser")
    a.choose("Pencil")
    #expect(a.brush.size == 20 && a.brush.grain == 0.4)
  }
}
@Test func hardSinglePixel() {
  let a = Painter()
  let d = PaintDocument(40, 40)
  a.add(d)
  a.round.antialias = 0
  a.round.size = 1
  a.begin(Sample(P(10, 10), 0, 1))
  d.commit()
  #expect(d.flattened(transparent: true).filter { $0.w > 0 }.count == 1)
}

@Test func pencilLiveColorsMatchCommittedPixels() {
  let a = Painter()
  let d = PaintDocument(128, 128)
  a.add(d)
  a.choose("Pencil")
  a.brush.size = 36
  a.brush.opacity = 0.73
  d.setOpacity(0.64)
  a.color = Pixel(32, 166, 97, 255)
  a.begin(Sample(P(64, 64), 0, 1, P(43, 50)))
  var live = [Pixel](repeating: .zero, count: 128 * 128)
  d.flush { x, y, w, h, pixels in
    for j in 0..<h {
      for i in 0..<w { live[(y + j) * 128 + x + i] = pixels[j * 64 + i] }
    }
  }
  let reference = live.indices.map { d.pixel($0 % 128, $0 / 128) }
  #expect(live == reference)
  d.commit()
  let committed = live.indices.map { d.pixel($0 % 128, $0 / 128) }
  #expect(committed == reference)
}

@Test func pressureWidthsAndEraserEnd() {
  let a = Painter()
  let d = PaintDocument(128, 96)
  a.add(d)
  a.round = PaintBrush(size: 32, low: 0.1, high: 0.8)
  a.choose("Pencil")
  a.brush.size = 32
  let pencil = a.brush
  a.choose("Round")
  for (x, force, expected) in [(24, 0.05, 0), (64, 0.45, 16), (104, 0.8, 32)] {
    a.begin(Sample(P(Double(x), 40), 0, force))
    d.commit()
    let width = (x - 18...x + 18).filter { d.pixel($0, 40).x < 255 }.count
    #expect(width == expected)
  }
  a.choose("Pencil")
  a.begin(Sample(P(24, 40), 1, 0.05))
  d.commit()
  #expect(d.pixel(24, 40).x < 255)
  a.begin(Sample(P(24, 40), 2, 1, nil, nil, 32, "eraser", 1))
  d.commit()
  #expect(d.pixel(24, 40).x == 255 && a.brush == pencil && !a.erasing)
}

@Test func pencilInkAndEraseWorkflow() {
  let a = Painter()
  let d = PaintDocument(128, 96)
  a.add(d)
  a.choose("Pencil")
  a.brush.low = 0.12
  a.brush.high = 0.75
  a.brush.size = 26
  let pencil = a.brush
  let p = P(50, 50)
  a.begin(Sample(p, 0, 1))
  d.commit()
  let sketch = d.layers[d.selected]
  d.addLayer()
  for (name, erase) in [("Round", false), ("Pencil", true), ("Eraser", false), ("Pencil", false)] {
    a.choose(name)
    a.eraseWithBrush = erase
    let rev = d.revision
    a.begin(Sample(p, 0, 1))
    d.commit()
    #expect(d.layers[1] == sketch && d.revision == rev + 1)
    if name == "Pencil" { #expect(a.brush == pencil) }
  }
}

@Test func liveTileReuseAcrossEdits() {
  // An unpresented stroke is an independent reference for the cached path.
  func replay(_ present: Bool) -> [[Pixel]] {
    let a = Painter()
    let d = PaintDocument(256, 192)
    a.add(d)
    var states = [[Pixel]]()
    func save() { states.append(d.flattened(transparent: true)) }
    for (i, name) in ["Round", "Airbrush", "Pencil", "Eraser", "Round"].enumerated() {
      a.choose(name)
      if i == 4 { d.lock(alpha: true) }
      a.color = Pixel(UInt8(i * 50), 172, 25, 255)
      a.brush.size = 64
      a.brush.opacity = 0.7
      a.brush.endTaper = i == 2
      a.brush.taper = i == 2 ? 85 : 0
      for j in 0..<36 {
        let t = Double(j) / 35
        let s = Sample(P(20 + 215 * t, 96 + 30 * sin(9 * t)), t, 0.7 + t * 0.2, P(33, 31))
        if j == 0 { a.begin(s) } else { d.append(s) }
        if present && j % 3 == 0 { d.flush { _, _, _, _, _ in } }
      }
      d.commit()
      save()
      d.undo()
      save()
      d.redo()
      save()
    }
    return states
  }
  let expected = replay(false)
  let result = replay(true)
  #expect(result == expected)
}
