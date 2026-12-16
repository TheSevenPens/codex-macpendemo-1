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

@Test func preferencesAreIndependentAcrossLaunches() throws {
  let name = "painting.tests." + UUID().uuidString
  defer { UserDefaults.standard.removePersistentDomain(forName: name) }
  let store = UserDefaults(suiteName: name)!
  var round = PaintBrush(size: 32, low: 0.1, high: 0.8)
  let pencil = PaintBrush(tip: .pencil, grain: 0.37, size: 8)
  BrushPreferences.save(round, to: store)
  BrushPreferences.save(pencil, to: store)
  let reopened = UserDefaults(suiteName: name)!
  #expect(BrushPreferences.load(.round, from: reopened) == round)
  #expect(BrushPreferences.load(.pencil, from: reopened) == pencil)
  round.antialias = 999
  BrushPreferences.save(round, to: store)
  #expect(BrushPreferences.load(.round, from: reopened) == nil)
  #expect(BrushPreferences.load(.pencil, from: reopened) == pencil)
}

@Test func historyRestoresEveryLayerAndThumbnail() {
  let a = Painter()
  let d = PaintDocument(128, 96)
  a.add(d)
  func snapshot() -> ([PaintDocument.Layer], Int, [[Pixel]]) {
    (d.layers, d.selected, d.layers.indices.map { d.thumbnail($0) })
  }
  var history = [snapshot()]
  a.begin(Sample(P(45, 45), 0, 1))
  d.commit()
  history.append(snapshot())
  d.duplicate()
  history.append(snapshot())
  d.move(to: 0)
  history.append(snapshot())
  a.choose("Eraser")
  a.begin(Sample(P(45, 45), 0, 1))
  d.commit()
  history.append(snapshot())
  #expect(d.layers[2] == history[1].0[1])
  for expected in history.dropLast().reversed() {
    d.undo()
    let actual = snapshot()
    #expect(actual == expected)
  }
  for expected in history.dropFirst() {
    d.redo()
    let actual = snapshot()
    #expect(actual == expected)
  }
}

@Test func centeredImportAndPaperExport() throws {
  let src = PaintDocument(16, 8)
  let blue = Pixel(0, 40, 199, 255)
  src.importLayer([Pixel](repeating: blue, count: 128), named: "Blue")
  let data = try Artwork.png(src, transparent: true)
  for width in [8, 32] {
    let dest = PaintDocument(width, width)
    let scaled = try Artwork.insert(data, into: dest, name: "Imported")
    #expect(scaled == (width == 8))
    let pixels = dest.flattened(transparent: true)
    let w = min(16, width)
    #expect(pixels.filter { $0 == blue }.count == w * w / 2)
    #expect(pixels[(width / 2 - w / 4) * width + (width - w) / 2] == blue)
    #expect(pixels[(width / 2 - w / 4 - 1) * width + width / 2] == .zero)
    let yellow = Pixel(255, 225, 80, 255)
    dest.setPaper(yellow, visible: false)
    let exported = PaintDocument(width, width)
    try Artwork.insert(Artwork.png(dest, transparent: false), into: exported, name: "Opaque")
    #expect(exported.pixel(0, 0) == yellow)
    #expect(dest.flattened(transparent: true)[0] == .zero)
    let revision = dest.revision
    #expect(throws: (any Error).self) {
      try Artwork.insert(Data([0, 1, 2]), into: dest, name: "Broken")
    }
    #expect(dest.revision == revision)
  }
}
