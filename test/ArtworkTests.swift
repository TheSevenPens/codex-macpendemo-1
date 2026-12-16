import Artwork
import Foundation
import Testing

@testable import Core

@Test func sketchToInk() throws {
  let a = Painter()
  let d = PaintDocument(128, 96)
  a.add(d)
  let blank = Pixel.zero
  var sketch = Array(repeating: blank, count: 128 * 96)
  sketch[210] = Pixel(64, 32, 10, 128)
  d.importLayer(sketch, named: "Sketch")
  let png = try Artwork.png(d, transparent: true)
  d.undo()
  try Artwork.insert(png, into: d, name: "Imported")
  #expect(d.flattened(transparent: true) == sketch)
  d.setOpacity(0.25)
  d.lock(alpha: false)
  let rev = d.revision
  a.begin(Sample(P(50, 50), 0, 1))
  d.commit()
  d.clear()
  #expect(rev == d.revision)
  d.addLayer()
  a.color = Pixel(repeating: 255)
  a.begin(Sample(P(50, 50), 0, 1))
  d.commit()
  d.select(2)
  d.toggleVisibility()
  let copy = PaintDocument(128, 96)
  try Artwork.insert(Artwork.png(d, transparent: true), into: copy, name: "Export")
  let pixels = copy.flattened(transparent: true)
  #expect(pixels[210] == blank && pixels[50 * 128 + 50] == Pixel(repeating: 255))
  #expect(pixels.contains { $0.w > 0 && $0.w < 255 })
  #expect(copy.flattened(transparent: false).allSatisfy { $0.w == 255 })
}
@Test func layerIdentity() {
  let a = Painter()
  let d = PaintDocument(80, 60)
  a.add(d)
  a.begin(Sample(P(30, 30), 0, 1))
  d.commit()
  let original = d.layers[d.selected]
  d.duplicate()
  d.rename("Copy")
  d.move(to: 0)
  let id = d.layers[0].id
  #expect(id != original.id)
  a.erasing = true
  a.begin(Sample(P(30, 30), 0, 1))
  d.commit()
  #expect(d.layers[2] == original && d.layers[0].id == id)
  let final = d.layers
  for _ in 0..<4 { d.undo() }
  #expect(d.layers[1] == original && d.layers.count == 3)
  for _ in 0..<4 { d.redo() }
  #expect(d.layers == final && d.layers[0].id == id)
  d.undo()
  d.lock(alpha: true)
  a.erasing = false
  a.color = Pixel(255, 0, 0, 255)
  let old = d.thumbnail(0)
  a.round.size = 60
  a.begin(Sample(P(30, 30), 0, 1))
  d.commit()
  let now = d.thumbnail(0)
  #expect(now.map { $0.w } == old.map { $0.w } && now != old)
  d.clear()
  d.undo()
  #expect(d.thumbnail(0) == now)
}
