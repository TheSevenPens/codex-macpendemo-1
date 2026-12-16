import Foundation
import Testing

@testable import Core

private func stroke(
  _ length: Double, _ strength: Double, blend: Bool = false, all: Bool? = nil, clear: Bool = false
) -> [Pixel] {
  let a = Painter()
  let d = PaintDocument(96, 32)
  a.add(d)
  let p = (0..<96 * 32).map { i in
    i % 96 < 48 ? Pixel(255, 0, 0, 255) : clear ? .zero : Pixel(0, 0, 255, 255)
  }
  d.loadPixels(p, width: 96, height: 32)
  if all != nil { d.addLayer() }
  a.choose(blend ? "Blender" : "Smudge")
  a.color = Pixel(0, 255, 0, 255)
  a.brush.size = 12
  a.brush.motion!.length = length
  a.brush.motion!.strength = strength
  a.brush.motion!.visible = all ?? false
  a.begin(Sample(P(18, 16), 0, 1))
  for i in 19...82 { d.append(Sample(P(Double(i), 16), Double(i) / 100, 1)) }
  let before = d.pixel(51, 16)
  d.commit()
  #expect(d.pixel(51, 16) == before)
  let end = d.layers
  if d.canUndo && strength > 0 {
    d.undo()
    d.redo()
    #expect(d.layers == end)
  }
  if all != nil {
    d.select(1)
    d.toggleVisibility()
  }
  return Array(d.flattened(transparent: true)[16 * 96..<17 * 96])
}
@Test func movingPaint() {
  let off = stroke(0.9, 0)
  #expect(off[48] == Pixel(0, 0, 255, 255))
  let short = stroke(0, 1)
  let long = stroke(0.95, 1)
  #expect(short[64].x == 0 && long[64].x > 0)
  #expect(long.allSatisfy { $0.y == 0 && $0.w == 255 })
  #expect(stroke(0.9, 1, blend: true)[68].y > 0)
  let fade = stroke(0.85, 0.6, clear: true)
  #expect(fade.allSatisfy { $0.x == $0.w && $0.y == 0 && $0.z == 0 })
  #expect(fade[51].w > 0 && fade[51].w < 255)
}
@Test func samplingScope() {
  #expect(stroke(0.9, 1, all: false).allSatisfy { $0 == .zero })
  #expect(stroke(0.9, 1, all: true)[51].x > 0)
}
@Test func dynamicsAndSpeed() {
  var x = Signals()
  let view = ViewMap(3, .pi / 2, true)
  x.update(Sample(P(100, 100), 0, 1, P(60, 0)), view, 0)
  x.update(Sample(P(110, 100), 0.01, 1, P(60, 0)), view, 0.01)
  #expect(abs(x.speed - 1000) < 0.001)
  #expect(abs(x.output(Driver(2), 1, 0) - 2.0 / 3) < 1e-8)
  var d = Driver(1)
  d.low = 0.1
  d.high = 0.8
  #expect(abs(x.output(d, 0.45, 0) * 32 - 16) < 1e-8)
  #expect(x.output(Driver(5), 1, 0) * 0.5 == 0.25)
}
@Test func mirroredTipsAndPulledString() {
  let a = Painter()
  let d = PaintDocument(128, 128)
  a.add(d)
  a.brush.motion = Motion()
  a.brush.motion!.shape = 1
  a.brush.motion!.angle = 32
  a.brush.size = 40
  d.guides.symmetry = 1
  a.begin(Sample(P(30, 30), 0, 1))
  d.commit()
  let pixels = d.flattened(transparent: true)
  let same = pixels.indices.allSatisfy { pixels[$0] == pixels[$0 / 128 * 128 + 127 - $0 % 128] }
  #expect(same && pixels.contains { $0.w > 0 })
  d.guides.symmetry = 0
  a.brush.amount = 40
  for mode in [2, 0] {
    a.brush.smoothing = mode
    a.begin(Sample(P(10, 90), 1, 1))
    for x in 11...100 { d.append(Sample(P(Double(x), 90), 1 + Double(x) / 120, 1)) }
    #expect(d.smoothed?.0.x == (mode == 2 ? 80 : 100))
    d.commit()
    #expect(d.endpoint?.x == 100)
  }
}

@Test func repeatedBrushSequenceAndRandom() {
  func draw() -> [Pixel] {
    let a = Painter()
    let d = PaintDocument(160, 96)
    a.add(d)
    d.loadPixels(
      (0..<160 * 96).map { $0 % 160 < 80 ? Pixel(230, 46, 89, 255) : Pixel(45, 95, 171, 255) },
      width: 160, height: 96)
    for tip in ["Smudge", "Blender", "Airbrush"] {
      a.choose(tip)
      a.brush.size = 32
      a.brush.motion = Motion()
      a.brush.motion!.drivers[4] = Driver(6)
      a.brush.motion!.scatter = 8
      a.begin(Sample(P(20, 40), 0, 1))
      for i in 1...120 { d.append(Sample(P(Double(i + 20), 40), Double(i) / 120, 1)) }
      d.commit()
    }
    #expect(d.revision == 3)
    return d.flattened(transparent: true)
  }
  let first = draw()
  let second = draw()
  #expect(first == second)
}
@Test func quarterTurnAndTilt() {
  let a = Painter()
  let d = PaintDocument(128, 128)
  a.add(d)
  a.brush.motion = Motion()
  a.brush.motion!.shape = 1
  a.brush.motion!.angleMode = 2
  a.brush.size = 24
  d.guides.symmetry = 4
  d.guides.copies = 4
  d.view = ViewMap(2, .pi / 2, true)
  a.begin(Sample(d.view.screen(P(32, 32)), 0, 1, P(55, 0)))
  d.commit()
  let pixels = d.flattened(transparent: true)
  let ok = pixels.indices.allSatisfy { pixels[$0] == pixels[($0 % 128) * 128 + 127 - $0 / 128] }
  #expect(ok)
  let w = (15...49).filter { d.pixel($0, 32).x < 255 }.count
  let h = (15...49).filter { d.pixel(32, $0).x < 255 }.count
  #expect(h > 2 * w)
}
