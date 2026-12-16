import Artwork
import Core
import Documents
import Foundation
import Testing

@Test func savedPositions() {
  let d = PaintDocument(4, 4)
  d.addLayer()
  let saved = d.position
  d.savedPosition = saved
  d.addLayer()
  #expect(d.dirty)
  d.undo()
  #expect(!d.dirty)
  d.undo()
  #expect(d.dirty)
  d.redo()
  #expect(!d.dirty)
  d.undo()
  d.addLayer()
  #expect(d.position != saved && d.dirty)
}
@Test func tabsAndBudgets() throws {
  let p = Painter()
  let first = p.current
  let d = PaintDocument(10, 10)
  let ref = PaintDocument(12, 12)
  first.addLayer()
  first.view.zoom = 2
  #expect(p.openTab(ref))
  p.focus(0)
  #expect(p.openTab(d))
  #expect(p.front == 1 && p.documents[2] === ref)
  d.addLayer()
  d.undo()
  #expect(!d.dirty && first.dirty)
  #expect(p.closeTab(1) && p.current === ref)
  #expect(p.closeTab(1) && p.current === first && first.view.zoom == 2)
  p.trimHistory(0)
  #expect(!first.canUndo && first.dirty)
  #expect(throws: DocumentError.self) { try Images.validate(16384, 16384, p.available) }
  #expect(throws: DocumentError.self) { try Images.validate(0, 1, p.available) }
  try Images.validate(2480, 3508, p.available)
}
@Test func pasteLargerSource() {
  let d = PaintDocument(3, 2)
  var source = [Pixel](repeating: .zero, count: 40)
  let red = Pixel(255, 0, 0, 255)
  source[36] = red
  #expect(d.pasteFloating(source, width: 10))
  #expect(d.floating!.losses().0 == 1)
  d.floating!.offset = P(-5, -2)
  d.renderTransform(apply: true)
  #expect(d.planeAt(d.selected)[4] == red)
}
