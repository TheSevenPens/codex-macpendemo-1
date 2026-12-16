import Documents
import Foundation
import Testing

@testable import Core

@Test func sparseCircleReconstruction() throws {
  let center = P(130, 130)
  let radius = 100.0
  let points = (0...16).map { i -> P in
    let angle = Double(i) * .pi / 8
    return center + radius * P(cos(angle), sin(angle))
  }
  let raster = PaintDocument(260, 260)
  let vector = PaintDocument(260, 260)
  vector.addVector()
  for page in [raster, vector] { line(page, points, 3) }
  let path = try #require(vector.visibleInk?.first)
  let error = path.marks.map { abs(length($0.p - center) - radius) }
  let straight = radius * (1 - cos(Double.pi / 16))
  let peak = try #require(error.max())
  print("16-segment circle, peak radial error in px. Chords \(straight), reconstructed \(peak)")
  #expect(peak < straight * 0.65)
  #expect(path.nodes.last?.p == points.last)
  let pixels = raster.planeAt(raster.selected)
  let same = pixels == vector.planeAt(vector.selected)
  #expect(same)
  for page in [raster, vector] {
    let (copy, _) = try ORAReader.read(ORAWriter().encode(page))
    let preserved = copy.planeAt(page.selected) == pixels && copy.layers == page.layers
    #expect(preserved)
  }
  let replay = vector.repaint([path]) == vector.layers[vector.selected].tiles
  #expect(replay)
}

@Test func curveLimitsAndPrecision() {
  let a = P(10, 30)
  let b = P(28, 60)
  let curve = StrokeCurve(.zero, a, b, P(32, 50), zoom: 1)
  let detail = StrokeCurve(.zero, a, b, P(32, 50), zoom: 8)
  #expect(detail.steps > curve.steps)
  for i in 0...100 {
    let p = detail.point(Double(i) / 100)
    #expect(p.x >= a.x && p.x <= b.x && p.y >= a.y && p.y <= b.y)
  }
  #expect(StrokeCurve(.zero, P(1, 0), P(90, 50), P(91, 51), zoom: 2).steps == 1)
  #expect(StrokeCurve(nil, a, a, nil, zoom: 8).steps == 1)
  #expect(StrokeCurve(nil, a, b, nil, zoom: 8).steps == 1)
}

@Test func curvePauseLiftAndCancel() throws {
  for vector in [false, true] {
    let d = PaintDocument(128, 128)
    if vector { d.addVector() }
    let original = d.layers
    func start() {
      d.begin(PaintBrush(size: 10), color: Pixel(0, 0, 0, 255), erase: false)
      d.append(Sample(P(10, 10), 1, 0.4))
      d.append(Sample(P(70, 40), 1.01, 0.8))
    }
    start()
    #expect(d.pixel(10, 10).x < 255)
    #expect(!d.tick(1.02))
    #expect(d.tick(1.06))
    #expect(d.pixel(70, 40).x < 255)
    d.cancel()
    #expect(d.layers == original)
    start()
    d.append(Sample(P(80, 90), 1.02, 1))
    d.commit()
    #expect(d.endpoint == P(80, 90))
    #expect(d.pixel(80, 90).x < 255)
    if vector {
      let path = try #require(d.visibleInk?.first)
      #expect(path.nodes.first?.pressure == 0.4 && path.nodes.last?.pressure == 1)
    }
    d.undo()
    #expect(d.layers == original)
  }
}
