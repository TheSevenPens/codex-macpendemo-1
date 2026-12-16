import Documents
import Foundation
import Testing

@testable import Core

func line(_ d: PaintDocument, _ points: [P], _ size: Double = 8, erase: Bool = false) {
  let b = PaintBrush(tip: erase ? .eraser : .round, size: size)
  d.begin(b, color: Pixel(25, 40, 50, 255), erase: erase)
  for (i, p) in points.enumerated() { d.append(Sample(d.view.screen(p), Double(i) / 100, 1)) }
  d.commit()
}
@Test func fittedBrushes() throws {
  for tip in [PaintBrush.Tip.round, .pencil, .airbrush] {
    let d = PaintDocument(220, 100)
    let plain = PaintDocument(220, 100)
    d.addVector()
    var b = PaintBrush(tip: tip, size: 56)
    b.taper = 30
    b.endTaper = true
    b.motion = Motion()
    b.motion!.drivers[0] = Driver(1)
    b.motion!.scatter = 2
    b.motion!.texture = 0.5
    for page in [d, plain] {
      page.begin(b, color: Pixel(42, 85, 211, 255), erase: false)
      for i in 0...180 {
        page.append(
          Sample(
            P(20 + Double(i), 30 + abs(Double(i) - 90) / 2), Double(i) / 150, 0.1 + Double(i) / 300,
            P(30, 15)))
      }
      page.commit()
    }
    let paths = try #require(d.visibleInk)
    #expect(paths.count == 1 && paths[0].nodes.count == 3)
    let same = d.planeAt(d.selected) == plain.planeAt(plain.selected)
    #expect(same)
    let exact = d.repaint(paths) == d.layers[d.selected].tiles
    #expect(exact)
    let bytes = try ORAWriter().encode(d)
    let (copy, _) = try ORAReader.read(bytes)
    let match = copy.layers == d.layers
    #expect(match)
    #expect(try ORAWriter().encode(copy) == bytes)
  }
}
@Test func eraseSwipes() {
  for mode in 0...2 {
    let d = PaintDocument(200, 120)
    d.addVector()
    line(d, [P(10, 60), P(190, 60)])
    line(d, [P(50, 20), P(50, 90)])
    line(d, [P(140, 20), P(140, 90)])
    let before = d.layers
    d.eraseMode = mode
    d.view = ViewMap(0.75, 0.47, true, P(170, 40))
    line(d, [P(90, 15), P(90, 105)], 20, erase: true)
    let paths = d.visibleInk!
    #expect(paths.count == (mode == 0 ? 2 : 4))
    if mode != 0 && paths.count == 4 {
      #expect(abs(paths[0].nodes.last!.p.x - (mode == 1 ? 50 : 80)) < 0.0001)
      #expect(abs(paths[1].nodes[0].p.x - (mode == 1 ? 140 : 100)) < 0.0001)
    }
    let after = d.layers
    let match = d.repaint(paths) == after[d.selected].tiles
    #expect(match)
    d.undo()
    #expect(d.layers == before)
    d.redo()
    #expect(d.layers == after)
  }
}
@Test func referenceAndHistory() throws {
  let d = PaintDocument(200, 120)
  d.addVector()
  d.markReference()
  line(d, [P(80, 5), P(80, 100)])
  d.addVector()
  line(d, [P(10, 60), P(190, 60)], 30)
  line(d, [P(40, 60)], 10, erase: true)
  #expect(d.visibleInk?.isEmpty == true)
  d.undo()
  d.eraseScope = 1
  line(d, [P(40, 60), P(45, 60), P(41, 60)], 10, erase: true)
  #expect(d.lastSwipeRedraws == 1)
  #expect(d.visibleInk?.first?.nodes.first?.p.x == 80)
  #expect(d.planeAt(d.selected)[60 * 200 + 75].w == 0)
  let bytes = try ORAWriter().encode(d)
  let (copy, _) = try ORAReader.read(bytes)
  #expect(copy.layers == d.layers)
  d.mergeDown()
  #expect(d.visibleInk?.count == 2)
  d.rasterize()
  #expect(d.visibleInk == nil)
  d.undo()
  #expect(d.visibleInk?.count == 2)
}
@Test func wholeStrokeTransform() {
  let d = PaintDocument(200, 120)
  d.addVector()
  line(d, [P(20, 30), P(180, 30)])
  line(d, [P(20, 90), P(180, 90)])
  d.chooseRegion(Regions.shape([P(0, 0), P(70, 60)], 0, 200, 120, false))
  #expect(!d.startTransform())
  d.chooseRegion(Regions.shape([P(0, 0), P(200, 60)], 0, 200, 120, false))
  let old = d.layers
  #expect(d.startTransform())
  d.floating?.offset = P(5, 10)
  d.renderTransform(apply: false)
  #expect(d.layers == old)
  d.renderTransform(apply: true)
  #expect(d.visibleInk?[0].nodes[0].p == P(25, 40))
  #expect(d.visibleInk?[1].nodes[0].p == P(20, 90))
  d.undo()
  #expect(d.layers == old)
}
