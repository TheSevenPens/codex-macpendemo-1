import Artwork
import Foundation
import Testing

@testable import Core

// Keep document coordinates and pressure fixed while changing the viewport.
// A view-dependent brush would change the layer, thumbnail or exported PNG.
@Test func paintingAtSixDisplayScales() throws {
  var reference = [String: Data]()
  for scale in [1.0, 1.25, 1.5, 2, 2.25, 3] {
    for tip in PaintBrush.Tip.allCases where tip != .blender && tip != .smudge {
      let a = Painter()
      let d = PaintDocument(192, 128)
      a.add(d)
      let tint = Pixel(123, 72, 225, 255)
      if tip == .eraser {
        d.loadPixels(
          Array(repeating: tint, count: d.width * d.height), width: d.width, height: d.height)
      }
      d.view = ViewMap(1 / scale, .pi / 2, true, P(350, 250))
      a.choose(tip.rawValue)
      a.brush.size = 32
      a.brush.smoothing = 0
      a.brush.pressureMode = 0
      a.color = tint
      let rev = d.revision
      // Snap to fractions well away from integer pixel boundaries.
      let hit = P(81.25, 63.25)
      let screen = d.view.screen(hit)
      a.begin(Sample(screen, 0, 1, P(54, 0)))
      let live = d.pixel(81, 63)
      d.flush { _, _, _, _, _ in }
      d.commit()
      #expect(d.revision == rev + 1)
      #expect(d.pixel(81, 63) == live)
      if tip == .round { #expect(live == tint) }
      if tip == .eraser { #expect(live == Pixel(repeating: 255)) }
      let original = d.flattened(transparent: true)
      let thumb = d.thumbnail(1)
      d.duplicate()
      d.move(to: 0)
      d.lock(alpha: false)
      let locked = d.revision
      a.begin(Sample(d.view.screen(P(20, 35)), 1, 1))
      d.commit()
      #expect(d.revision == locked)
      d.undo()
      d.undo()
      d.undo()
      #expect(d.selected == 1 && d.thumbnail(1) == thumb)
      let image = try Artwork.png(d, transparent: true)
      let key = tip.rawValue
      if let first = reference[key] {
        #expect(image == first)
      } else {
        reference[key] = image
      }
      let restored = PaintDocument(d.width, d.height)
      try Artwork.insert(image, into: restored, name: "Round trip")
      let decoded = restored.flattened(transparent: true)
      // Unpremultiplying to PNG and multiplying back can round by one.
      let matches = zip(original, decoded).allSatisfy { p, q in
        p.w == q.w && (0..<3).allSatisfy { abs(Int(p[$0]) - Int(q[$0])) <= 1 }
      }
      #expect(matches)
    }
  }
}
