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
