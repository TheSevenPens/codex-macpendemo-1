import Foundation
import Testing

@testable import Core

private let red = Pixel(255, 0, 0, 255)
private let blue = Pixel(0, 0, 255, 255)
private func square(_ w: Int, _ h: Int, _ a: P, _ b: P) -> [UInt8] {
  Regions.shape([a, b], 0, w, h, false)
}
@Test func geometryAndModes() {
  let d = PaintDocument(8, 8)
  let a = square(8, 8, P(1, 1), P(5, 5))
  let b = square(8, 8, P(3, 3), P(7, 7))
  let loop = [P(1, 1), P(1, 5), P(5, 5), P(5, 1)]
  #expect(Regions.shape(loop + loop, 2, 8, 8, false) == a)
  let oval = Regions.shape([P(1, 1), P(5, 5)], 1, 8, 8, true)
  #expect(oval[9] > 0 && oval[9] < 255 && oval[18] == 255)
  for (mode, total) in [(0, 16), (1, 28), (2, 12), (3, 4)] {
    d.chooseRegion(a)
    d.chooseRegion(b, mode: mode)
    #expect(d.selection!.dense(8, 8).filter { $0 > 0 }.count == total)
  }
  d.selectionCommand("select.none")
  d.selectionCommand("select.reselect")
  #expect(d.selection!.dense(8, 8)[27] == 255)
  d.selectionCommand("select.grow")
  #expect(d.selection!.dense(8, 8).filter { $0 > 0 }.count == 16)
  d.selectionCommand("select.shrink")
  d.selectionCommand("select.invert")
  #expect(d.selection!.dense(8, 8)[27] == 0)
  d.selectionCommand("select.feather")
  #expect(d.selection!.dense(8, 8)[27] > 0)
}
@Test func islandsGapAndReference() {
  let w = 31
  let h = 25
  let d = PaintDocument(w, h)
  var data = [Pixel](repeating: .zero, count: w * h)
  for i in 0..<h where !(10...12).contains(i) { data[i * w + 15] = red }
  let seed = 11 * w + 5
  #expect(Regions.flood(data, w, seed, 0, gap: 4, aa: true)[0] == 255)
  #expect(Regions.flood(data, w, seed, 0)[seed + 20] == 255)
  #expect(Regions.flood(data, w, seed, 0, gap: 4)[seed + 20] == 0)
  for i in 10...12 { data[i * w + 15] = red }
  d.loadPixels(data, width: w, height: h)
  d.addLayer()
  #expect(d.region(P(5, 11), all: false, tolerance: 0)![seed + 20] == 255)
  #expect(d.region(P(5, 11), all: true, tolerance: 0)![seed + 20] == 0)
  #expect(d.region(P(5, 11), all: true, tolerance: 0, connected: false)![seed + 20] == 255)
  #expect(d.region(P(5, 11), all: true, tolerance: 0, expand: 1)![seed + 10] == 255)
  d.chooseRegion(square(w, h, P(4, 10), P(7, 13)))
  d.chooseRegion(square(w, h, P(24, 10), P(27, 13)), mode: 1)
  d.fill(d.region(P(5, 11), all: false, tolerance: 0)!, color: blue)
  d.selectionCommand("select.none")
  let out = d.copyPixels()!
  #expect(out[seed] == blue && out[seed + 20] == blue && out[seed + 10] == .zero)
}
@Test func softMaskAndClear() {
  let d = PaintDocument(3, 1)
  d.loadPixels([red, red, red], width: 3, height: 1)
  d.chooseRegion([0, 128, 255])
  d.clear()
  #expect(d.plane(d.layers[d.selected]) == [red, Pixel(127, 0, 0, 127), .zero])
  d.undo()
  d.addMask()
  d.fill([255, 255, 255], color: Pixel(0, 0, 0, 255))
  #expect(Array(d.layers[d.selected].mask!.tiles[0]!.prefix(3)) == [255, 127, 0])
  d.undo()
  #expect(d.layers[d.selected].mask!.tiles.isEmpty)
}
@Test func brushBoundaries() {
  for name in ["Round", "Eraser", "Airbrush", "Pencil", "Smudge", "Blender"] {
    let a = Painter()
    let d = PaintDocument(96, 32)
    let data = (0..<3072).map { $0 % 96 < 48 ? red : blue }
    d.loadPixels(data, width: 96, height: 32)
    a.add(d)
    a.choose(name)
    a.brush.size = 16
    let mask = square(96, 32, P(30, 12), P(69, 20))
    d.chooseRegion(mask)
    a.begin(Sample(P(10, 16), 0, 1))
    for i in 11...86 { d.append(Sample(P(Double(i), 16), Double(i) / 100, 1)) }
    d.commit()
    let out = d.plane(d.layers[d.selected])
    let changed = out.indices.filter { out[$0] != data[$0] }
    #expect(!changed.isEmpty, "No mark from \(name)")
    #expect(changed.allSatisfy { mask[$0] > 0 }, "Outside selection with \(name)")
  }
}
@Test func floatingApplyAndCancel() {
  let d = PaintDocument(12, 10)
  let mask = square(12, 10, P(2, 2), P(10, 8))
  d.chooseRegion(mask)
  d.fill(mask, color: red)
  let original = d.layers
  let selection = d.selection
  #expect(d.startTransform())
  let f = d.floating!
  f.offset = P(6, 0)
  #expect(f.losses().0 == 24 && f.losses().1 == 48)
  d.previewUnderlay()
  d.renderTransform(apply: false)
  f.offset = .zero
  #expect(f.render().0 == d.plane(d.layers[d.selected]))
  f.angle = 30
  d.renderTransform(apply: false)
  d.cancelTransform()
  #expect(d.layers == original && d.selection == selection)
  d.startTransform()
  d.floating!.offset = P(6, 0)
  d.renderTransform(apply: true)
  #expect(d.copyPixels()!.filter { $0 == red }.count == 24)
  let after = d.layers
  d.undo()
  #expect(d.layers == original && d.selection == selection)
  d.redo()
  #expect(d.layers == after)
}
@Test func transformsPreservePixels() {
  for w in [70, 71] {
    let d = PaintDocument(w, w)
    let data = (0..<w * w).map { Pixel(UInt8($0 % w), UInt8($0 / w), 0, 255) }
    d.loadPixels(data, width: w, height: w)
    d.startTransform()
    let f = d.floating!
    f.flipX = true
    f.flipY = true
    #expect(f.map(f.low) == f.high)
    #expect(f.inverse(f.map(P(1, 2))) == P(1, 2))
    #expect(f.render().0 == Array(data.reversed()))
    f.flipX = false
    f.flipY = false
    f.angle = 30
    f.scale = P(repeating: 0.8)
    #expect(f.method == 2)
    let expected = f.render().0
    f.angle = 60
    f.filter = 3
    d.renderTransform(apply: false)
    f.angle = 30
    f.filter = 2
    d.renderTransform(apply: true)
    #expect(d.copyPixels() == expected)
    d.undo()
    #expect(d.copyPixels() == data)
  }
  let d = PaintDocument(17, 17)
  let mask = square(17, 17, P(3, 4), P(12, 13))
  d.chooseRegion(mask)
  d.fill(mask, color: blue)
  let old = d.copyPixels()
  for _ in 0..<4 {
    d.startTransform()
    d.floating!.angle = 90
    d.renderTransform(apply: true)
  }
  #expect(d.copyPixels() == old)
}
